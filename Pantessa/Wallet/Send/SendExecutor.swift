#if DEBUG
// Wallet tab: compiled into Debug builds only, like the trade sheet. Release has
// `Features.wallet` as the constant false and carries no send at all.
import Foundation
import Observation

// Wallet tab (2026-12-01): runs ONE send. One transaction, one Face ID, no retry
// once the wallet was asked to sign.
//
//   ready ─confirm→ checking (balances) → authorizing (guard + Face ID) → sending → waiting ─receipt ok→ done
//   refused / not confirmed / balance unread → failed("Nothing was sent.")
//   the signer threw after it was called → failed(unknown), terminal

/// Where the balances the guard checks come from (Base RPC in the app, a fake in tests).
protocol TransferBalanceSource: Sendable {
    func balances(of address: String, token: PinnedBase.Token) async throws -> TransferBalances
}

struct RPCTransferBalances: TransferBalanceSource {
    var rpc = EvmRPC()

    func balances(of address: String, token: PinnedBase.Token) async throws -> TransferBalances {
        async let ethHex = rpc.ethBalance(address)
        guard let eth = EvmRPC.decimal(try await ethHex).flatMap(Atoms.parse) else { throw EvmRPCError.badResponse }
        if token.isNative { return TransferBalances(token: eth, eth: eth) }
        let hex = try await rpc.erc20Balance(token: token.address, owner: address)
        guard let held = EvmRPC.decimal(hex).flatMap(Atoms.parse) else { throw EvmRPCError.badResponse }
        return TransferBalances(token: held, eth: eth)
    }
}

/// One plain sentence for what went wrong, and one for where the money is.
struct SendFailure: Equatable, Sendable {
    let what: String
    let money: String
    /// Nothing reached the wallet: the same send may be confirmed again.
    var canRetry = false
    var hash: String?
    /// The wallet address when the app cannot tell whether the send went out.
    var wallet: String?
    /// The wallet's own words, shown small.
    var detail: String?

    var hashLink: URL? { hash.flatMap { EvmRPC.basescan(tx: $0) } }
    var walletLink: URL? { wallet.flatMap { URL(string: "https://basescan.org/address/\($0)") } }
}

@MainActor @Observable
final class SendExecutor {
    enum Work: Equatable { case checking, authorizing, sending, waiting(String) }

    enum Phase: Equatable {
        case ready
        case working(Work)
        case done(String)
        case failed(SendFailure)
    }

    static let receiptTimeout: Duration = .seconds(120)
    static let nothingSent = "Nothing was sent."
    static let unknownWhat = "We could not confirm whether your send went out."
    static let unknownMoney = "Check your wallet's activity before trying again."

    private(set) var phase: Phase = .ready
    /// What was shown on the review screen; replaced by the guard's own read at confirm.
    private(set) var reading: TransferReading
    let intent: TransferIntent

    private let signer: WalletSigner
    private let balances: TransferBalanceSource
    private let receipts: ReceiptSource
    private let authenticator: DeviceAuthenticator
    private let nonces: NonceSource
    private let hold: SendHoldStore
    private let now: () -> Date
    /// Counted in `WalletTraffic` for as long as it is true (security.md N2).
    private var inFlight = false {
        didSet {
            guard inFlight != oldValue else { return }
            if inFlight { WalletTraffic.begin() } else { WalletTraffic.end() }
        }
    }
    /// Set the moment the transaction is handed to the signer. From then on this
    /// executor never sends again, whatever happens next.
    private(set) var handedToSigner = false

    init(intent: TransferIntent, reading: TransferReading, signer: WalletSigner,
         balances: TransferBalanceSource, receipts: ReceiptSource, authenticator: DeviceAuthenticator,
         nonces: NonceSource = TwoNodeNonces(), hold: SendHoldStore = DefaultsSendHoldStore(),
         now: @escaping () -> Date = Date.init) {
        self.nonces = nonces
        self.hold = hold
        self.now = now
        self.intent = intent
        self.reading = reading
        self.signer = signer
        self.balances = balances
        self.receipts = receipts
        self.authenticator = authenticator
    }

    /// True while leaving the sheet would abandon a send in flight.
    var isBusy: Bool {
        if case .working = phase { return true }
        return false
    }

    /// Back to "Confirm" after a failure where nothing reached the wallet.
    func tryAgain() {
        guard !handedToSigner, !inFlight, case .failed(let failure) = phase, failure.canRetry else { return }
        phase = .ready
    }

    /// The Confirm button's first, synchronous half: from this instant the executor is
    /// busy, so "Change it" and Close (pressed in the same moment) can no longer leave
    /// a send running behind a screen that does not show it. False: nothing to run.
    func claim() -> Bool {
        guard !handedToSigner, !inFlight, phase == .ready, let address = signer.address else { return false }
        // security.md L2: a marker left since this review was shown (the review itself
        // settled any older one). Nothing is asked of Base here; the send does not start.
        if let marker = hold.marker, SendHold.isFor(marker, wallet: address) {
            phase = .failed(SendFailure(what: SendHold.waitSentence, money: SendHold.notNow))
            return false
        }
        inFlight = true
        phase = .working(.checking)
        return true
    }

    /// Confirms the send: fresh balances, the guard, Face ID, send, wait for two nodes.
    func confirm() async {
        guard claim() else { return }
        await run()
    }

    /// The second half, after `claim()` said yes.
    func run() async {
        guard inFlight, !handedToSigner, phase == .working(.checking), let address = signer.address else { return }
        defer { inFlight = false }

        // security.md M2: ONE number. Read here from two nodes (the larger), written in the
        // marker, and handed to the signer, so the transaction carries exactly it. If it
        // cannot be read, nothing is sent.
        guard let counts = try? await nonces.counts(address) else {
            phase = .failed(SendFailure(what: SendHold.noNumberSentence, money: Self.nothingSent, canRetry: true))
            return
        }
        // An earlier transaction was dropped as "never went out": this one must take its
        // number. If Base's count has moved on, the earlier one went out after all.
        if let stop = SendHold.stopAtConfirm(for: address, counts: counts, store: hold, now: now()) {
            phase = .failed(SendFailure(what: stop, money: SendHold.notNow))
            return
        }
        let nonce = counts.pending
        let held: TransferBalances
        do {
            held = try await balances.balances(of: address, token: reading.token)
        } catch {
            phase = .failed(SendFailure(what: "The app could not read your balance on Base.", money: Self.nothingSent, canRetry: true))
            return
        }

        phase = .working(.authorizing)
        let permit: SendPermit
        do {
            let issued = try await SendGuard.issue(forTransfer: intent, verifier: TransferGuard(wallet: address),
                                                   balances: held, authenticator: authenticator)
            // What is signed is what the person reviewed: same recipient, same amount, same bytes.
            guard issued.reading == reading else {
                phase = .failed(SendFailure(what: TransferRefusal.selfCheck.sentence, money: Self.nothingSent))
                return
            }
            permit = issued.permit
        } catch TransferGuardError.refused(let refusal) {
            phase = .failed(SendFailure(what: refusal.sentence, money: Self.nothingSent))
            return
        } catch TransferGuardError.notAuthenticated(let problem) {
            if problem == .cancelled { phase = .ready; return }
            phase = .failed(SendFailure(what: problem.sentence, money: Self.nothingSent, canRetry: problem == .failed))
            return
        } catch {
            phase = .failed(SendFailure(what: "The app could not check this send.", money: Self.nothingSent))
            return
        }

        phase = .working(.sending)
        handedToSigner = true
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
        } catch is SendRefusal {
            // Refused by `SendFloor` before anything reached the wallet's backend.
            SendHold.seen(mine, mined: false, store: hold)
            phase = .failed(SendFailure(what: "Your wallet did not send it.", money: Self.nothingSent))
            return
        } catch {
            // The signer was called and then threw (a timeout on the answer, a dropped
            // connection, the SDK's own refusal). It may be on Base. Terminal, no retry,
            // never "nothing was sent". The marker stays.
            let detail = (error as? WalletProblem).map { $0.sentence }
            phase = .failed(SendFailure(what: Self.unknownWhat, money: Self.unknownMoney, wallet: address, detail: detail))
            return
        }

        phase = .working(.waiting(hash))
        let receipt: EvmReceipt
        do {
            receipt = try await receipts.receipt(for: hash, timeout: Self.receiptTimeout)
        } catch TwoSourceReceipts.Check.unconfirmed {
            // Not seen: the marker stays.
            phase = .failed(SendFailure(what: "We could not confirm what happened.",
                                        money: "Your money may have moved. Check this transaction before trying again.", hash: hash))
            return
        } catch {
            phase = .failed(SendFailure(what: "The send went out but the app could not see it confirm.",
                                        money: "Check it on basescan before trying again.", hash: hash))
            return
        }
        // Two nodes agree on a receipt (confirmed or rejected): seen.
        SendHold.seen(mine, mined: true, store: hold)
        guard receipt.succeeded else {
            phase = .failed(SendFailure(what: "The network rejected the send.",
                                        money: "Your \(reading.token.symbol) is still in your wallet; only the network fee was spent.", hash: hash))
            return
        }
        phase = .done(hash)
    }
}
#endif
