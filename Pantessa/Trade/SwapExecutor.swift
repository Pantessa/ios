import Foundation
import Observation

// Lane trade (squad app-transact, 2026-11-30): runs a built swap's steps in order,
// one in flight at a time, each behind the guard and device authentication.
//
//   ready(0) ─confirm→ checking (nonce) → authorizing → sending → waiting ─receipt ok→ (approve) refreshing ─→ ready(1)
//                                                                     │ pending ×4, 2.5 s apart
//                                                                     └ worse minimum → reconfirm ─accept→ ready(1)
//   ready(last) ─confirm→ checking (nonce) → authorizing → sending → waiting ─receipt ok→ done
//   any refusal / failure → failed(what happened to the money)   expired before any send → expired (re-quote)
//
// 2026-12-01: an outcome the app never saw (the signer threw after it was called, or the
// receipt could not be confirmed) leaves the same marker Send leaves (`Wallet/Guard/SendHold.swift`),
// so a new sheet cannot send another transaction while this one may still land.
//
// 2026-12-01, lane fix (security.md H1, M2, L3): the marker is written BEFORE the signer is
// asked and removed only on a seen outcome; the number in it is the number the transaction
// carries; with no number nothing is sent; an unseen receipt is terminal like a lost answer.

/// The site's swap routes, behind a protocol so tests stub them.
protocol SwapAPI: Sendable {
    func build(sell: String, buy: String, amountHuman: String, from: String) async throws -> SwapBuildResponse
    func refresh(_ recipe: SwapRefreshRecipe, from: String) async throws -> SwapRefreshResponse
}

/// Where receipts come from (Base RPC in the app, a fake in tests).
protocol ReceiptSource: Sendable {
    func receipt(for hash: String, timeout: Duration) async throws -> EvmReceipt
}

extension EvmRPC: ReceiptSource {
    func receipt(for hash: String, timeout: Duration) async throws -> EvmReceipt {
        try await waitForReceipt(hash, timeout: timeout)
    }
}

/// One read of a receipt, nil while not mined. `EvmRPC` is one.
protocol ReceiptReading: Sendable {
    func receipt(_ hash: String) async throws -> EvmReceipt?
}

extension EvmRPC: ReceiptReading {}

/// fix-ios #9: the money sentences rest on two independent reads. The first source
/// waits for the receipt; a second, independent Base RPC must then say the same
/// (mined, same status). If it disagrees or cannot be reached, the receipt is
/// "unconfirmed" and the app says so instead of "nothing was sent" or offering a retry.
struct TwoSourceReceipts: ReceiptSource {
    /// The second source: the public Base RPC the website itself uses
    /// (website lib/chains.ts:122 `rpcUrl: 'https://base-rpc.publicnode.com'`).
    static let secondEndpoint = URL(string: "https://base-rpc.publicnode.com")!

    enum Check: Error, Equatable { case unconfirmed }

    var primary: ReceiptSource = EvmRPC()
    var second: ReceiptReading = EvmRPC(endpoint: TwoSourceReceipts.secondEndpoint)
    /// The second node may be a block behind: a few reads, 2 s apart.
    var attempts = 5
    var sleep: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }

    func receipt(for hash: String, timeout: Duration) async throws -> EvmReceipt {
        let first = try await primary.receipt(for: hash, timeout: timeout)
        for attempt in 0..<attempts {
            if let other = try? await second.receipt(hash) {
                guard other.succeeded == first.succeeded,
                      other.transactionHash.lowercased() == first.transactionHash.lowercased() else { throw Check.unconfirmed }
                return first
            }
            if attempt < attempts - 1 { try? await sleep(.seconds(2)) }
        }
        throw Check.unconfirmed
    }
}

/// One plain sentence for what went wrong, and one for where the money is.
struct TradeFailure: Equatable, Sendable {
    let what: String
    let money: String
    /// The approval is on-chain and only the re-quote failed: "Try again" asks for a new swap.
    var canRetryRefresh = false
    var hash: String?
    /// fix2 (1d): the wallet address when the app cannot tell whether a send went out
    /// (no hash to show). The sheet links `basescan.org/address/<wallet>`.
    var wallet: String?

    var walletLink: URL? { wallet.flatMap { URL(string: "https://basescan.org/address/\($0)") } }
    /// nil when there is no hash or it does not read as one (security.md L11).
    var hashLink: URL? { hash.flatMap { EvmRPC.basescan(tx: $0) } }
}

@MainActor @Observable
final class SwapExecutor {
    enum Work: Equatable { case checking, authorizing, sending, waiting(String), refreshing }

    enum Phase: Equatable {
        /// Waiting for the person to confirm step `index`.
        case ready(Int)
        case working(Int, Work)
        /// The re-quoted swap gives less than shown: show it and ask again.
        case reconfirm(StepReading)
        /// The quote ran out before anything was sent: the sheet asks for a new build.
        case expired
        case done([String])
        case failed(TradeFailure)
    }

    /// Website cadence (components/SendTxChain.tsx:161): a `pending` refresh is retried 4 more times, 2.5 s apart.
    static let pendingRetries = 4
    static let pendingDelay: Duration = .milliseconds(2500)
    static let receiptTimeout: Duration = .seconds(120)

    private(set) var phase: Phase
    private(set) var build: SwapBuild
    private(set) var readings: [StepReading] = []
    private(set) var hashes: [String] = []
    private(set) var intent: TradeIntent

    private let signer: WalletSigner
    private let api: SwapAPI
    private let receipts: ReceiptSource
    private let authenticator: DeviceAuthenticator
    /// The hold after an unseen outcome: where the wallet's transaction number is read,
    /// and where the marker is left. No defaults: every caller says which, so no test
    /// reaches a Base node or `UserDefaults.standard` by leaving them out.
    private let nonces: NonceSource
    private let hold: SendHoldStore
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void
    private var cancelled = false
    /// Counted in `WalletTraffic` for as long as it is true (security.md N2).
    private var inFlight = false {
        didSet {
            guard inFlight != oldValue else { return }
            if inFlight { WalletTraffic.begin() } else { WalletTraffic.end() }
        }
    }
    /// fix-ios #1: set the moment a swap is handed to the signer. From then on this
    /// executor can never ask for another confirmation or send anything again,
    /// whatever the build or a re-quote says. A swap is the end of a trade.
    private(set) var swapSent = false
    /// fix2 (1d): a send threw after the signer was called. It may have been broadcast,
    /// so the trade is over: nothing more is sent, retried or re-quoted from this executor.
    private(set) var outcomeUnknown = false
    /// fix2 (1e): one re-quote in flight at a time.
    private var refreshing = false
    /// The number the last transaction this executor saw confirm carried. The next one
    /// carries a larger number even when a node's count is a block behind (M2, sequence 3).
    private var lastNonce: Int?

    /// security.md M1: true while leaving the sheet would abandon something in flight
    /// (a count being read, Face ID, a send, a receipt, a re-quote). The sheet's Close
    /// and swipe are off while this is true.
    var isBusy: Bool {
        if inFlight || refreshing { return true }
        if case .working = phase { return true }
        return false
    }

    /// The Confirm button's first, synchronous half (as `SendExecutor.claim`): from this
    /// instant the executor is busy, so Close pressed in the same moment cannot leave a
    /// swap running behind a screen that is gone. False: nothing to run.
    func claim() -> Bool {
        guard !swapSent, !outcomeUnknown, case .ready(let index) = phase, !inFlight, build.steps.indices.contains(index) else { return false }
        inFlight = true
        phase = .working(index, .checking)
        return true
    }

    /// fix2 (1e): once true, no late answer may write `phase` again.
    private var isTerminal: Bool {
        if swapSent || outcomeUnknown { return true }
        if case .done = phase { return true }
        return false
    }

    static let unknownWhat = "We could not confirm whether your swap was sent."
    static let unknownMoney = "Check your wallet's activity before trying again."

    init(build: SwapBuild, intent: TradeIntent, signer: WalletSigner, api: SwapAPI,
         receipts: ReceiptSource, authenticator: DeviceAuthenticator,
         nonces: NonceSource, hold: SendHoldStore,
         now: @escaping @Sendable () -> Date = { Date() },
         sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.build = build
        self.intent = intent
        self.signer = signer
        self.api = api
        self.receipts = receipts
        self.authenticator = authenticator
        self.nonces = nonces
        self.hold = hold
        self.now = now
        self.sleep = sleep
        self.phase = .ready(0)
        do {
            readings = try build.steps.map { try verifier.verify(step: $0, in: build) }
            if let swap = readings.last(where: { $0.kind == .swap }), self.intent.shownMinimum == nil {
                self.intent.shownMinimum = swap.minimumAtoms
            }
        } catch let refusal as GuardRefusal {
            phase = refusal == .expired ? .expired : .failed(TradeFailure(what: refusal.sentence, money: "Nothing was sent."))
        } catch {
            phase = .failed(TradeFailure(what: "The app could not check this trade.", money: "Nothing was sent."))
        }
        if build.steps.isEmpty { phase = .failed(TradeFailure(what: "There is nothing to sign.", money: "Nothing was sent.")) }
    }

    private var verifier: TradeGuard {
        TradeGuard(intent: intent, wallet: signer.address ?? "", now: { [now] in now() })
    }

    private var sellSymbol: String { PinnedBase.label(intent.sell) }
    private var approvalDone: Bool {
        build.steps.indices.contains { build.steps[$0].kind == .approve && $0 < hashes.count }
    }

    private var moneyNow: String {
        approvalDone
            ? "The approval went through; the swap did not. Your \(sellSymbol) is still in your wallet."
            : "Nothing was sent."
    }

    // MARK: The person's actions

    /// Confirms the current step: guard, Face ID, send, wait, then re-quote or finish.
    func confirm() async {
        guard claim() else { return }
        await run()
    }

    /// The second half, after `claim()` said yes.
    func run() async {
        guard inFlight, !swapSent, !outcomeUnknown, case .working(let index, .checking) = phase,
              build.steps.indices.contains(index) else { return }
        defer { inFlight = false }
        let step = build.steps[index]

        // security.md M2: ONE number. Read here from two nodes (the larger), before the
        // guard and Face ID so nothing stands between the permit and the send; written in
        // the marker; handed to the signer, so the transaction carries exactly it.
        let wallet = signer.address
        var counts: NonceCounts?
        if let wallet { counts = try? await nonces.counts(wallet) }
        if cancelled { stop(); return }
        if swapSent || outcomeUnknown { return }
        guard let address = wallet, let counts else {
            // No number: nothing is sent.
            phase = .failed(TradeFailure(what: SendHold.noNumberSentence, money: moneyNow))
            return
        }
        // An earlier transaction was dropped as "never went out": this one must take its
        // number. If Base's count has moved on, the earlier one went out after all.
        if let held = SendHold.stopAtConfirm(for: address, counts: counts, store: hold, now: now()) {
            phase = .failed(TradeFailure(what: held, money: approvalDone ? moneyNow : SendHold.notNow))
            return
        }
        let nonce = max(counts.pending, lastNonce.map { $0 + 1 } ?? 0)

        phase = .working(index, .authorizing)
        let permit: SendPermit
        do {
            permit = try await SendGuard.issue(for: step, in: build, verifier: verifier, authenticator: authenticator).permit
        } catch SendGuardError.refused(.expired) {
            if approvalDone, build.refresh != nil { await refreshSwap(); return }
            phase = .expired
            return
        } catch SendGuardError.refused(.minimumLower) {
            await refreshSwap()
            return
        } catch SendGuardError.refused(let refusal) {
            phase = .failed(TradeFailure(what: refusal.sentence, money: moneyNow))
            return
        } catch SendGuardError.notAuthenticated(let problem) {
            if problem == .cancelled { phase = .ready(index); return }
            phase = .failed(TradeFailure(what: problem.sentence, money: moneyNow))
            return
        } catch {
            phase = .failed(TradeFailure(what: "The app could not check this step.", money: moneyNow))
            return
        }
        if cancelled { stop(); return }
        if swapSent { return }
        phase = .working(index, .sending)
        if step.kind == .swap { swapSent = true }
        // security.md H1: the marker is written BEFORE the wallet is asked, so an app that
        // is ended before the answer still holds the next Review. It is removed only when
        // an outcome is seen (`SendHold.seen`).
        let mine = SendHoldMarker(address: address, nonce: nonce, at: now())
        hold.marker = mine
        let hash: String
        do {
            hash = try await signer.send(permit.tx, permit: permit, nonce: nonce)
            // security.md L11: what came back must be a hash before it is asked about or
            // linked. Anything else is an outcome the app cannot read.
            guard EvmRPC.isHash(hash) else { throw EvmRPCError.badResponse }
        } catch let refusal as SendRefusal {
            // Refused by `SendFloor` before anything reached the wallet's backend.
            _ = refusal
            SendHold.seen(mine, mined: false, store: hold)
            phase = .failed(TradeFailure(what: "Your wallet did not send the \(step.kind == .approve ? "approval" : "swap").", money: moneyNow))
            return
        } catch {
            // fix2 (1d): the signer was called and then threw (a timeout on the answer,
            // a dropped connection). The transaction may be on Base. Terminal, no retry,
            // never "nothing was sent". An approval is treated the same way: without a
            // two-source nonce check the app cannot tell, and a second exact approval is
            // harmless but the swap after it is not.
            outcomeUnknown = true
            swapSent = true
            // The marker stays.
            let what = step.kind == .approve
                ? "We could not confirm whether your approval was sent."
                : Self.unknownWhat
            phase = .failed(TradeFailure(what: what, money: Self.unknownMoney, wallet: signer.address))
            return
        }

        phase = .working(index, .waiting(hash))
        let receipt: EvmReceipt
        do {
            receipt = try await receipts.receipt(for: hash, timeout: Self.receiptTimeout)
        } catch TwoSourceReceipts.Check.unconfirmed {
            // Not seen: the marker stays, and (security.md L3) the trade is over. An
            // approval nobody saw confirm is not "stopped" by Close.
            outcomeUnknown = true
            phase = .failed(TradeFailure(
                what: "We could not confirm what happened.",
                money: "Your money may have moved. Check this transaction before trying again.", hash: hash))
            return
        } catch {
            outcomeUnknown = true
            let what = step.kind == .approve ? "approval" : "swap"
            phase = .failed(TradeFailure(
                what: "The \(what) was sent but the app could not see it confirm.",
                money: "Check it on basescan before trying again.", hash: hash))
            return
        }
        // Two nodes agree on a receipt (confirmed or rejected): seen.
        SendHold.seen(mine, mined: true, store: hold)
        lastNonce = nonce
        guard receipt.succeeded else {
            let what = step.kind == .approve ? "approval" : "swap"
            phase = .failed(TradeFailure(
                what: "The network rejected the \(what).",
                money: "Your \(sellSymbol) is still in your wallet; only the network fee was spent.", hash: hash))
            return
        }
        hashes.append(hash)

        // fix-ios #1: a confirmed swap always ends the trade, wherever it sits in the list.
        if step.kind == .swap || index == build.steps.count - 1 {
            phase = .done(hashes)
            return
        }
        if cancelled { stop(); return }
        if build.steps[index + 1].kind == .swap, build.refresh != nil {
            await refreshSwap()
        } else {
            phase = .ready(index + 1)
        }
    }

    /// True when `new` is below `old` (same symbol), read exactly in the token's atoms.
    nonisolated static func lower(_ new: SwapAmount, than old: SwapAmount) -> Bool {
        guard let token = PinnedBase.tradeToken(old.symbol), new.symbol.uppercased() == token.symbol,
              let a = Atoms.fromHuman(new.amount, decimals: token.decimals),
              let b = Atoms.fromHuman(old.amount, decimals: token.decimals) else { return true }
        return a < b
    }

    /// The person accepted the worse numbers shown in `reconfirm`.
    func acceptNewMinimum() {
        guard !swapSent, !outcomeUnknown, case .reconfirm(let reading) = phase, let index = build.steps.firstIndex(where: { $0.kind == .swap }) else { return }
        intent.shownMinimum = reading.minimumAtoms
        phase = .ready(index)
    }

    /// Stop at the next boundary. Nothing in flight is abandoned half way.
    func cancel() {
        // fix2 (1e): a finished, sent or unknown trade is not "stopped".
        if swapSent || outcomeUnknown { return }
        if case .done = phase { return }
        cancelled = true
        if !inFlight { stop() }
    }

    private func stop() {
        phase = .failed(TradeFailure(what: "You stopped the trade.", money: moneyNow))
    }

    /// Re-quote the swap with the build's recipe (after the approval confirms, or past its deadline).
    func refreshSwap() async {
        guard !refreshing, !isTerminal, let recipe = build.refresh, let from = signer.address,
              let index = build.steps.firstIndex(where: { $0.kind == .swap }) else { return }
        refreshing = true
        defer { refreshing = false }
        phase = .working(index, .refreshing)
        var attempt = 0
        while true {
            if cancelled { stop(); return }
            let response: SwapRefreshResponse
            let answer: Result<SwapRefreshResponse, Error>
            do { answer = .success(try await api.refresh(recipe, from: from)) } catch { answer = .failure(error) }
            // fix2 (1e): a late answer never overwrites a finished or sent trade.
            if swapSent || outcomeUnknown { return }
            if case .done = phase { return }
            do {
                response = try answer.get()
            } catch APIError.rateLimited {
                phase = .failed(TradeFailure(what: "Too many price requests. Wait a minute, then try again.", money: moneyNow, canRetryRefresh: true))
                return
            } catch {
                phase = .failed(TradeFailure(what: "Pantessa could not get a new price for the swap.", money: moneyNow, canRetryRefresh: true))
                return
            }
            // fix-ios #10: a cancel while the re-quote was in flight wins over its answer.
            if cancelled { stop(); return }
            switch response {
            case .pending:
                guard attempt < Self.pendingRetries else {
                    phase = .failed(TradeFailure(what: "The approval has not shown up on Base yet.", money: moneyNow, canRetryRefresh: true))
                    return
                }
                attempt += 1
                try? await sleep(Self.pendingDelay)
                if swapSent || outcomeUnknown { return }
                if case .done = phase { return }
            case .blocked(let blocked):
                phase = .failed(TradeFailure(what: blocked.reasons.first ?? "Pantessa stopped the swap.", money: moneyNow))
                return
            case .swap(let step, let quote, let fee):
                // security-web.md #4: a structured fee that differs is refused; a structured
                // minimum below the one reviewed stops for a fresh confirmation. Absent fields
                // are not trusted: the minimum is decoded from the calldata below either way.
                if let fee, fee.bps != build.fee.bps || fee.creator != build.fee.creator {
                    phase = .failed(TradeFailure(what: GuardRefusal.feeBps.sentence, money: moneyNow))
                    return
                }
                let serverDropped = quote.map { Self.lower($0.buyMin, than: build.quote.buyMin) } ?? false
                let candidate = build.replacingSwap(with: step, quote: quote)
                var looseIntent = intent
                looseIntent.shownMinimum = nil
                let loose = TradeGuard(intent: looseIntent,
                                       wallet: signer.address ?? "", now: { [now] in now() })
                // fix-ios #1: a re-quote only ever replaces the single swap step, and
                // never once a swap has gone out.
                // (checkBuild refuses any list that is not one swap, last.)
                if swapSent { return }
                do {
                    let reading = try loose.verify(step: step, in: candidate)
                    build = candidate
                    readings = build.steps.map { s in s.kind == .swap ? reading : (readings.first { $0.kind == s.kind } ?? reading) }
                    if serverDropped || reading.minimumAtoms == nil {
                        phase = .reconfirm(reading)
                    } else if let shown = intent.shownMinimum, let fresh = reading.minimumAtoms, fresh < shown {
                        phase = .reconfirm(reading)
                    } else {
                        phase = .ready(index)
                    }
                } catch let refusal as GuardRefusal {
                    phase = .failed(TradeFailure(what: refusal.sentence, money: moneyNow))
                } catch {
                    phase = .failed(TradeFailure(what: "The app could not check the new swap.", money: moneyNow))
                }
                return
            }
        }
    }
}
