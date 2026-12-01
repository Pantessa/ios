#if DEBUG
// Wallet tab: compiled into Debug builds only, like the trade sheet.
import Foundation
import Observation

// Wallet tab (2026-12-01): the send sheet's state. ETH and USDC on Base only.

@MainActor @Observable
final class SendModel {
    enum Stage: Equatable { case entry, review }

    /// The tokens the sheet offers, in this order.
    static let symbols = ["USDC", "ETH"]

    var symbol: String { didSet { if symbol != oldValue { amountText = ""; problem = nil } } }
    var amountText = "" { didSet { if amountText != oldValue { problem = nil } } }
    var recipientText = "" { didSet { if recipientText != oldValue { problem = nil; note = nil } } }
    private(set) var stage: Stage = .entry
    /// The refusal for what is typed now, shown once Review was pressed.
    private(set) var problem: String?
    /// One quiet line under the recipient after a pasted code that named no network
    /// (security.md L12). Gone as soon as the recipient is edited.
    private(set) var note: String?
    private(set) var checking = false
    /// Balances on Base in atoms, by symbol. Missing: not read yet.
    private(set) var held: [String: TransferBalances] = [:]
    private(set) var balanceFailed = false
    private(set) var executor: SendExecutor?

    let isDemo: Bool
    /// Dollars per token, for the quiet "About $8" under an ETH amount. Missing: no line.
    let usd: [String: Double]
    private let signerSource: @MainActor () -> WalletSigner?
    private let balances: TransferBalanceSource
    private let receipts: ReceiptSource
    private let authenticator: DeviceAuthenticator
    private let nonces: NonceSource
    private let hold: SendHoldStore
    private let now: () -> Date
    /// The decimal mark this iPhone's keyboard types ("," in much of Europe).
    private let decimalMark: String
    /// The address this iPhone's device token belongs to.
    var accountAddress: () -> String? = { UserDefaults.standard.string(forKey: "account.address") }

    init(symbol: String = "USDC", usd: [String: Double] = [:], isDemo: Bool = false,
         signer: @escaping @MainActor () -> WalletSigner?,
         balances: TransferBalanceSource = RPCTransferBalances(),
         receipts: ReceiptSource = TwoSourceReceipts(),
         authenticator: DeviceAuthenticator = LocalDeviceAuthenticator(),
         nonces: NonceSource = TwoNodeNonces(), hold: SendHoldStore = DefaultsSendHoldStore(),
         now: @escaping () -> Date = Date.init, decimalMark: String = Locale.current.decimalSeparator ?? ".") {
        self.nonces = nonces
        self.hold = hold
        self.now = now
        self.decimalMark = decimalMark
        self.symbol = Self.symbols.contains(symbol.uppercased()) ? symbol.uppercased() : "USDC"
        self.usd = usd
        self.isDemo = isDemo
        self.signerSource = signer
        self.balances = balances
        self.receipts = receipts
        self.authenticator = authenticator
    }

    /// The hash of the send this sheet saw confirm on Base, nil until then (and nil for a
    /// send that failed or whose outcome was not seen). The way a caller learns a send
    /// went through: read it when the sheet closes, or watch it.
    var sentHash: String? {
        if case .done(let hash) = executor?.phase { return hash }
        return nil
    }

    var signer: WalletSigner? { signerSource() }
    var token: PinnedBase.Token { PinnedBase.token(symbol)! }
    /// One account, one wallet: set when the signing wallet is not the connected account's.
    var walletMismatch: String? { WalletMatch.mismatch(account: accountAddress(), wallet: signer?.address) }
    var walletReady: Bool { signer?.address != nil && walletMismatch == nil }

    // MARK: What is typed

    /// The amount as the guard reads it. Only where this iPhone's own decimal mark is a
    /// comma is one comma read as the point; anywhere else "1,234" is refused, not guessed.
    var amountHuman: String {
        let trimmed = amountText.trimmingCharacters(in: .whitespaces)
        return decimalMark == "," && trimmed.filter({ $0 == "," }).count == 1 && !trimmed.contains(".")
            ? trimmed.replacingOccurrences(of: ",", with: ".") : trimmed
    }

    var balanceText: String? {
        guard let held = held[symbol] else { return nil }
        var text = Atoms.human(held.token, decimals: token.decimals, places: token.isNative ? 6 : 2)
        // A dollar token reads as money: "12.50", not "12.5".
        if !token.isNative, let point = text.firstIndex(of: "."), text.distance(from: point, to: text.endIndex) == 2 { text += "0" }
        return text + " " + symbol
    }

    /// "Max" exists for tokens only. For ETH some must stay behind to pay the network fee.
    var canMax: Bool { !token.isNative && (held[symbol]?.token ?? 0) > 0 }

    func useMax() {
        guard canMax, let held = held[symbol] else { return }
        // Exact: written from the balance's own digits when they read as digits.
        if let digits = StrictASCII.digits("\(held.token)") {
            amountText = TransferGuard.human(fromAtomDigits: digits, decimals: token.decimals)
        } else {
            amountText = Atoms.human(held.token, decimals: token.decimals, places: token.decimals)
        }
    }

    /// "About $8.21" for an ETH amount, when the app has a price.
    var aboutUsd: String? {
        guard token.isNative, let price = usd[symbol], price > 0,
              let digits = try? TransferGuard.atomDigits(amountHuman, token: token),
              let atoms = Atoms.parse(digits), atoms > 0 else { return nil }
        let value = NSDecimalNumber(decimal: atoms / pow(Decimal(10), token.decimals)).doubleValue * price
        return "About " + Format.usd(value)
    }

    var canReview: Bool { walletReady && !amountText.isEmpty && !recipientText.isEmpty && !checking }

    /// Puts a pasted or scanned code's address in the field, or says why not.
    func takeRecipient(_ payload: String) {
        do {
            recipientText = try TransferGuard.recipient(fromScan: payload)
            // security.md L12: `ethereum:0x…` with no `@8453` means Ethereum to other
            // wallets. The address is taken; the form says where this app sends.
            note = TransferGuard.scanNamesNoNetwork(payload) ? TransferGuard.noNetworkNote : nil
        } catch let refusal as TransferRefusal {
            note = nil
            problem = refusal.sentence
        } catch {
            note = nil
            problem = TransferRefusal.recipientUnreadable.sentence
        }
    }

    // MARK: Balances

    func loadBalances() async {
        guard let address = signer?.address else { return }
        balanceFailed = false
        for symbol in Self.symbols {
            guard let token = PinnedBase.token(symbol) else { continue }
            if let read = try? await balances.balances(of: address, token: token) {
                held[symbol] = read
            } else {
                balanceFailed = true
            }
        }
    }

    // MARK: Review and confirm

    /// Reads the balance again, runs the guard, and moves to the review. Nothing is signed.
    func review() async {
        guard let signer, let address = signer.address, !checking else { return }
        if let walletMismatch { problem = walletMismatch; return }
        checking = true
        defer { checking = false }
        // What is reviewed is what was on the form when Review was pressed.
        let asked = symbol
        let askedToken = token
        let intent = TransferIntent(token: asked, amountHuman: amountHuman, to: recipientText, from: address)

        // An earlier send or swap whose outcome the app never saw: ask Base before another.
        if let held = await SendHold.sentence(for: address, store: hold, nonces: nonces, now: now) {
            problem = held
            return
        }

        let fresh: TransferBalances
        do {
            fresh = try await balances.balances(of: address, token: askedToken)
            held[asked] = fresh
        } catch {
            problem = "The app could not read your balance on Base. Check your connection, then try again."
            return
        }
        // The form changed while the balance was read: that review is dropped.
        guard symbol == asked, amountHuman == intent.amountHuman, recipientText == intent.to else { return }
        do {
            let reading = try TransferGuard(wallet: address).verify(intent, balances: fresh)
            executor = SendExecutor(intent: intent, reading: reading, signer: signer, balances: balances,
                                    receipts: receipts, authenticator: authenticator,
                                    nonces: nonces, hold: hold, now: now)
            problem = nil
            stage = .review
        } catch let refusal as TransferRefusal {
            problem = refusal.sentence
        } catch {
            problem = "The app could not check this send."
        }
    }

    /// Back to the form. Refused while a send is in flight or after one went out.
    func backToEntry() {
        guard let executor, !executor.isBusy, !executor.handedToSigner else { return }
        self.executor = nil
        stage = .entry
    }

    #if DEBUG
    /// Debug demo only: balances without the network.
    func demoSet(held: [String: TransferBalances]) { self.held = held }
    #endif
}
#endif
