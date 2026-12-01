#if DEBUG
// Lane trade: the sheet is compiled into Debug builds only. Release has `Features.wallet`
// as the constant false (decision 2), and carries no trade sheet at all.
import Foundation
import Observation
import UIKit

// Lane trade (squad app-transact, 2026-11-30): the trade sheet's state.
// Spot swaps on Base through Uniswap only (decision 4): ETH and USDC.

enum TradeSupport {
    /// Markets whose chart offers the in-app sheet (when `Features.wallet` is on).
    static let symbols: Set<String> = ["ETH"]

    static func supports(_ symbol: String) -> Bool { symbols.contains(symbol.uppercased()) }
}

@MainActor @Observable
final class TradeModel {
    enum Side: String, CaseIterable { case buy = "Buy", sell = "Sell" }

    enum Stage: Equatable {
        case entry
        case quoting
        case review
        case blocked(SwapBlocked)
        case signing
        case problem(String)
    }

    let symbol: String
    var side: Side = .buy { didSet { if side != oldValue, !settingExact { exactSell = nil } } }
    /// Dollars, as typed (USDC terms).
    var usdText = "" { didSet { if usdText != oldValue, !settingExact { exactSell = nil } } }
    /// An exact amount of ETH to sell, set by `sellExactly` (a sentence such as "sell
    /// 0.001 ETH"). While it is set the build is asked for exactly this much, and the
    /// dollar field only shows what it is worth. Any edit of the field or the side puts
    /// the sheet back on dollars. Canonical text: ASCII digits, one point at most.
    private(set) var exactSell: String?
    @ObservationIgnored private var settingExact = false
    /// The most decimal places an ETH amount may have: what the dollar path sends too.
    static let ethPlaces = 6
    private(set) var stage: Stage = .entry
    /// The wallet's balance of the token being spent, as human text.
    private(set) var balance: String?
    private(set) var build: SwapBuild?
    private(set) var readings: [StepReading] = []
    private(set) var intent: TradeIntent?
    private(set) var executor: SwapExecutor?
    /// The market's last price in dollars, for turning dollars into ETH on a sell, and
    /// (fix-ios #4) the app's own reference the guard checks the build's price against.
    var price: Double? { didSet { priceAt = price == nil ? nil : now(); showExactWorth() } }
    private(set) var priceAt: Date?

    let isDemo: Bool
    private let api: SwapAPI
    private let receipts: ReceiptSource
    private let authenticator: DeviceAuthenticator
    /// The hold after an unseen outcome, shared with Send (`Wallet/Guard/SendHold.swift`).
    private let nonces: NonceSource
    private let hold: SendHoldStore
    private let now: @Sendable () -> Date
    private let signerSource: @MainActor () -> WalletSigner?
    private let balanceReader: (@Sendable (String, PinnedBase.Token) async -> Decimal?)?
    /// The decimal mark this iPhone's keyboard types ("," in much of Europe).
    private let decimalMark: String
    /// fix2 (verify 4c): the sheet's own read of the reference price, the same
    /// `/api/quotes` route the chart polls. nil in the demo.
    var priceSource: (@Sendable (String) async -> Double?)? = { symbol in
        try? await APIClient.shared.quote(for: symbol)?.last
    }

    init(symbol: String, price: Double?, isDemo: Bool = false, api: SwapAPI = APIClient.shared,
         receipts: ReceiptSource = TwoSourceReceipts(), authenticator: DeviceAuthenticator = LocalDeviceAuthenticator(),
         nonces: NonceSource = TwoNodeNonces(), hold: SendHoldStore = DefaultsSendHoldStore(),
         now: @escaping @Sendable () -> Date = { Date() },
         signer: @escaping @MainActor () -> WalletSigner? = { AppWallet.shared.signer },
         balanceReader: (@Sendable (String, PinnedBase.Token) async -> Decimal?)? = TradeModel.liveBalance,
         decimalMark: String = Locale.current.decimalSeparator ?? ".") {
        self.decimalMark = decimalMark
        self.symbol = symbol.uppercased()
        self.price = price
        self.priceAt = price == nil ? nil : now()
        self.isDemo = isDemo
        self.api = api
        self.receipts = receipts
        self.authenticator = authenticator
        self.nonces = nonces
        self.hold = hold
        self.now = now
        self.signerSource = signer
        self.balanceReader = balanceReader
        if isDemo { priceSource = nil }
    }

    var signer: WalletSigner? { signerSource() }
    /// fix-ios #8: the address this iPhone's device token belongs to.
    var accountAddress: () -> String? = { UserDefaults.standard.string(forKey: "account.address") }
    /// fix-ios #8: set when the signing wallet is not the connected account's. No trade then.
    var walletMismatch: String? { WalletMatch.mismatch(account: accountAddress(), wallet: signer?.address) }
    var walletReady: Bool { signer?.address != nil && walletMismatch == nil }

    var spend: PinnedBase.Token { PinnedBase.token(side == .buy ? "USDC" : symbol)! }
    var receive: PinnedBase.Token { PinnedBase.token(side == .buy ? symbol : "USDC")! }

    /// The dollars typed, read strictly (security.md L9): ASCII digits and at most one
    /// point, nothing else. `Decimal(string:)` alone read "1e3" as 1000, "5abc" as 5 and
    /// "2,50" as 2. Only where this iPhone's own decimal mark is a comma is one comma read
    /// as the point (the send form's rule); anywhere else "1,234" is refused, not guessed.
    var usd: Decimal? {
        var t = usdText.trimmingCharacters(in: .whitespaces)
        if decimalMark == ",", t.filter({ $0 == "," }).count == 1, !t.contains(".") {
            t = t.replacingOccurrences(of: ",", with: ".")
        }
        let scalars = t.unicodeScalars
        guard scalars.allSatisfy({ StrictASCII.isDigit($0) || $0 == "." }),
              scalars.filter({ $0 == "." }).count <= 1, scalars.contains(where: StrictASCII.isDigit),
              let d = Decimal(string: t, locale: Locale(identifier: "en_US_POSIX")), d > 0 else { return nil }
        return d
    }

    /// What is sent to the build: USDC as typed (2 places), or ETH worth that many dollars (6 places, rounded down).
    var amountHuman: String? {
        if let exactSell, side == .sell, spend.isNative { return exactSell }
        guard let usd else { return nil }
        if !spend.isNative { return Atoms.human(usd * 1_000_000, decimals: 6, places: 2) }
        guard let price, price > 0 else { return nil }
        let eth = usd / Decimal(price)
        let out = Atoms.human(eth * pow(Decimal(10), 18), decimals: 18, places: 6)
        return out == "0" ? nil : out
    }

    /// Opens the form on an exact amount of ETH to sell. False, and nothing changes, when
    /// the text is not a plain positive number of at most `ethPlaces` places, when this
    /// market's token is not ETH, or when the sheet has no price to show its worth with.
    /// What the guard checks does not change: the amount goes where the dollar-derived
    /// amount goes, into the intent the guard binds to the transaction's bytes.
    @discardableResult
    func sellExactly(_ eth: String) -> Bool {
        guard let token = PinnedBase.token(symbol), token.isNative, let price, price > 0, price.isFinite,
              let digits = try? TransferGuard.atomDigits(eth.trimmingCharacters(in: .whitespaces), token: token),
              let atoms = Atoms.parse(digits), atoms > 0 else { return false }
        let human = TransferGuard.human(fromAtomDigits: digits, decimals: token.decimals)
        if let point = human.firstIndex(of: "."), human.distance(from: point, to: human.endIndex) - 1 > Self.ethPlaces { return false }
        settingExact = true
        side = .sell
        exactSell = human
        settingExact = false
        showExactWorth()
        return true
    }

    /// The dollar field shows what the exact amount is worth at the app's price, rounded down.
    private func showExactWorth() {
        guard let exactSell, let price, price > 0, price.isFinite,
              let atoms = Atoms.fromHuman(exactSell, decimals: 18) else { return }
        let dollars = atoms / pow(Decimal(10), 18) * Decimal(price)
        settingExact = true
        usdText = Atoms.human(dollars, decimals: 0, places: 2)
        settingExact = false
    }

    var balanceDecimal: Decimal?

    /// One plain line, or nil when the amount is fine.
    var validation: String? {
        guard !usdText.isEmpty else { return nil }
        // An exact amount worth under a cent shows "0" in the field: the same floor applies.
        guard let usd else { return exactSell != nil ? "The smallest trade is $1." : "Enter an amount in dollars." }
        if usd < 1 { return "The smallest trade is $1." }
        guard let human = amountHuman, let atoms = Atoms.fromHuman(human, decimals: spend.decimals) else {
            return "There is no price for \(symbol) right now."
        }
        if let bal = balanceDecimal, atoms > bal { return "That is more than the \(spend.symbol) in your wallet." }
        return nil
    }

    var canReview: Bool { usd != nil && validation == nil && amountHuman != nil }

    /// "Max" exists for tokens only. For ETH some must stay behind to pay the network fee.
    var canMax: Bool { !spend.isNative && balanceDecimal != nil }

    func useMax() {
        guard canMax, let bal = balanceDecimal else { return }
        usdText = Atoms.human(bal, decimals: spend.decimals, places: 2)
    }

    func loadBalance() async {
        guard let address = signer?.address, let reader = balanceReader else { return }
        let token = spend
        let atoms = await reader(address, token)
        balanceDecimal = atoms
        balance = atoms.map { Atoms.human($0, decimals: token.decimals, places: token.isNative ? 6 : 2) + " " + token.symbol }
    }

    nonisolated static let liveBalance: @Sendable (String, PinnedBase.Token) async -> Decimal? = { address, token in
        let rpc = EvmRPC()
        let hex = token.isNative ? try? await rpc.ethBalance(address) : try? await rpc.erc20Balance(token: token.address, owner: address)
        return hex.flatMap { EvmRPC.decimal($0) }.flatMap { Atoms.parse($0) }
    }

    // MARK: Reference price (fix2, verify 4c)

    /// The chart's cadence (`ChartStore.run`): one quote read every 20 s.
    static let pricePoll: Duration = .seconds(20)

    /// One read of the reference price. A success replaces `price` and stamps `priceAt`
    /// with the time of this read; a failure leaves the old stamp to age.
    @discardableResult
    func refreshPrice() async -> Bool {
        guard let priceSource, let fresh = await priceSource(symbol), fresh > 0, fresh.isFinite else { return false }
        price = fresh
        return true
    }

    /// While the sheet is on screen (call from its `.task`; cancelled when it goes away),
    /// re-read the reference price on the chart's cadence whenever the app is active.
    func keepPriceFresh(sleep: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
                        isActive: @MainActor () -> Bool = { UIApplication.shared.applicationState == .active }) async {
        while !Task.isCancelled {
            if isActive() { await refreshPrice() }
            do { try await sleep(Self.pricePoll) } catch { return }
        }
    }

    /// True when the last review stopped for want of a fresh reference price.
    var needsFreshPrice: Bool {
        if case .problem(let sentence) = stage { return sentence.hasPrefix(GuardRefusal.noFreshPrice.sentence) }
        return false
    }

    /// "Get a fresh price": re-read the price, then quote again with the amount as typed.
    func getFreshPriceAndReview() async {
        await refreshPrice()
        await review()
    }

    // MARK: Quote

    func review() async {
        guard let address = signer?.address, let human = amountHuman else { return }
        if let walletMismatch { stage = .problem(walletMismatch); return }
        stage = .quoting
        // An earlier swap or send whose outcome the app never saw: ask Base before
        // pricing another. No "Nothing was sent." here: something may have been.
        if let held = await SendHold.sentence(for: address, store: hold, nonces: nonces, now: now) {
            stage = .problem(held)
            return
        }
        var intent = TradeIntent(sell: spend.symbol, buy: receive.symbol, amountHuman: human, from: address)
        intent.referencePrice = price.flatMap { $0 > 0 ? Decimal(string: String($0)) : nil }
        intent.referenceAt = priceAt
        do {
            switch try await api.build(sell: intent.sell, buy: intent.buy, amountHuman: human, from: address) {
            case .blocked(let blocked):
                stage = .blocked(blocked)
            case .built(let build):
                let verifier = TradeGuard(intent: intent, wallet: address, now: now)
                let readings = try build.steps.map { try verifier.verify(step: $0, in: build) }
                var bound = intent
                bound.shownMinimum = readings.last { $0.kind == .swap }?.minimumAtoms
                self.intent = bound
                self.build = build
                self.readings = readings
                stage = .review
            }
        } catch let refusal as GuardRefusal {
            stage = .problem(refusal.sentence + " Nothing was sent.")
        } catch let api as APIError {
            stage = .problem(api == .rateLimited
                ? "Too many price requests. Wait a minute, then try again."
                : "Pantessa could not get a price right now. Nothing was sent.")
        } catch {
            stage = .problem("Pantessa could not get a price right now. Nothing was sent.")
        }
    }

    /// Seconds until the swap's quote stops being signable, or nil.
    func secondsLeft(at date: Date) -> Int? {
        guard let until = readings.last(where: { $0.kind == .swap })?.validUntil else { return nil }
        return Int(TimeInterval(until) - TradeGuard.safetyMargin - date.timeIntervalSince1970)
    }

    var clock: Date { now() }

    // MARK: Sign

    func startSigning() {
        guard let build, var intent, let signer, walletMismatch == nil else { return }
        // A marker left since this review was shown (the review itself cleared any older
        // one): nothing is asked of Base here, the trade just does not start. Back and
        // Review again asks the two nodes what became of it.
        if let marker = hold.marker, let address = signer.address, SendHold.isFor(marker, wallet: address) {
            stage = .problem(SendHold.waitSentence)
            return
        }
        // fix2 (verify 4c): the guard checks against the newest reference read, not the
        // one stamped when the review was shown.
        if let price, price > 0, let at = priceAt {
            intent.referencePrice = Decimal(string: String(price))
            intent.referenceAt = at
        }
        executor = SwapExecutor(build: build, intent: intent, signer: signer, api: api, receipts: receipts,
                                authenticator: authenticator, nonces: nonces, hold: hold, now: now)
        stage = .signing
    }

    func backToEntry() {
        executor?.cancel()
        executor = nil
        exactSell = nil
        build = nil
        readings = []
        stage = .entry
    }

    #if DEBUG
    /// Debug demo only: put the sheet straight into a state.
    func demoSet(stage: Stage, build: SwapBuild? = nil, intent: TradeIntent? = nil, readings: [StepReading] = [], usd: String = "") {
        self.usdText = usd
        self.build = build
        self.intent = intent
        self.readings = readings
        self.stage = stage
    }

    func demoSetBalance(_ atoms: Decimal) {
        balanceDecimal = atoms
        balance = Atoms.human(atoms, decimals: spend.decimals, places: spend.isNative ? 6 : 2) + " " + spend.symbol
    }
    #endif
}

#endif
