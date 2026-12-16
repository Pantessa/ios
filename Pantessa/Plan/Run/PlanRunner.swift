import Foundation
import Observation

// Squad ios-plan (2026-12-15), lane run.
//
// One plan, run once: ONE confirmation, then every step in order, each behind the door,
// each waited for. Modelled on `Trade/SwapExecutor.swift`, the state machine the app
// already trusts with money, and using the same pieces as they are: the hold marker
// (`Wallet/Guard/SendHold.swift`), the transaction number read from two nodes
// (`TwoNodeNonces`), the receipt two nodes agree on (`TwoSourceReceipts`), the busy
// counter (`WalletTraffic`).
//
//   ready ─sign()→ (an earlier send still on its way? → failed, nothing sent)
//         → confirming ── Face ID closed ──────────────────────────→ ready
//                      ── refused / not you ───────────────────────→ failed, nothing sent
//         → for each step, in order:
//             working(i, checking)  the transaction number from two nodes; has the app left
//                                   the screen since the hold? (→ failed, no new step);
//                                   the hold marker is written; the door reads the step
//                                   back (SendGuard.issue)
//             working(i, sending)   the wallet is asked, once, with that number
//             working(i, waiting)   the receipt, from two nodes
//               ├ included and ok        → the marker is cleared → the next step
//               ├ included and rejected  → the marker is cleared → failed (what did and did not happen)
//               ├ the wallet's answer was lost → failed, TERMINAL, the marker stays
//               └ the receipt was not seen     → failed, TERMINAL, the marker stays
//         → done(receipt), kept in `PlanLedger`
//
// What cannot happen here, by construction:
// - a second confirmation, or a step out of order: the door hands out each step of one
//   confirmation once (`SendGuard.issue(forStep:of:confirmation:)`);
// - a send without a number, or with a number other than the marker's: the number is read
//   here, written in the marker, and handed to the signer;
// - a retry of a send by the app itself: nothing in this file sends twice. After a step
//   has gone through, or an outcome was not seen, `sign()` does nothing ever again;
// - "nothing was sent" about a step whose outcome the app did not see;
// - a step signed with nobody there: once the app has gone to the background after the
//   hold, no new step is asked for (`PlanPresence`, security.md M1). A step already with
//   the wallet still finishes and is waited for.

/// Everything a run needs besides the plan. Made in two places: `live` (the app), and the
/// Debug stand-in's script (`PlanRunDemo`). Tests give each part themselves.
struct PlanRunParts {
    var signer: WalletSigner?
    var door: PlanDoor = SendGuardDoor()
    var authenticator: DeviceAuthenticator
    var nonces: NonceSource
    var receipts: ReceiptSource
    var hold: SendHoldStore
    /// Has the app left the screen since the button was held? Made per runner.
    var presence: PlanPresence
    /// A finished plan's receipt is handed here once. The app keeps it in `PlanLedger`.
    var record: (PlanReceipt) -> Void
    /// Monotonic seconds, for the confirmation's lifetime (`PlanConfirmation.lifetime`).
    var uptime: @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    var now: @Sendable () -> Date = { Date() }
    /// True only for the Debug stand-in's script: nothing is sent.
    var isDemo = false

    /// The app's own: Face ID or the passcode, two Base nodes, the phone's one hold marker.
    @MainActor
    static func live(_ signer: WalletSigner?) -> PlanRunParts {
        PlanRunParts(signer: signer, authenticator: LocalDeviceAuthenticator(), nonces: TwoNodeNonces(),
                     receipts: TwoSourceReceipts(), hold: DefaultsSendHoldStore(), presence: AppPresence(),
                     record: { PlanLedger.add($0) })
    }
}

@MainActor @Observable
final class PlanRunner {
    let plan: Plan
    /// Written by the runner. (The card's own demo, in a Debug build, writes it too. A
    /// phase written from outside never makes this runner send: see `mayStart`.)
    var phase: PlanPhase

    static let receiptTimeout: Duration = .seconds(120)

    /// The hashes of the steps that went through, in order.
    private(set) var hashes: [String] = []
    /// The transaction the run stopped on, when one was sent: rejected by the network, or
    /// not seen to confirm. For a link beside the failure; never part of a sentence.
    private(set) var stoppedHash: String?
    /// The wallet was asked and the app did not see what became of it. The run is over.
    private(set) var outcomeUnknown = false
    /// True only in the Debug stand-in's scripted run: nothing is sent. For a demo band.
    let isDemo: Bool

    @ObservationIgnored private let signer: WalletSigner?
    @ObservationIgnored private let door: PlanDoor
    @ObservationIgnored private let authenticator: DeviceAuthenticator
    @ObservationIgnored private let nonces: NonceSource
    @ObservationIgnored private let receipts: ReceiptSource
    @ObservationIgnored private let hold: SendHoldStore
    @ObservationIgnored private let presence: PlanPresence
    @ObservationIgnored private let record: (PlanReceipt) -> Void
    @ObservationIgnored private let uptime: @Sendable () -> TimeInterval
    @ObservationIgnored private let now: @Sendable () -> Date

    /// Counted in `WalletTraffic` for as long as it is true, as a swap and a send are.
    private var inFlight = false {
        didSet {
            guard inFlight != oldValue else { return }
            if inFlight { WalletTraffic.begin() } else { WalletTraffic.end() }
        }
    }
    /// One `run()` per `claim()`.
    @ObservationIgnored private var running = false
    /// The run ended in a way that is not offered again (done, rejected, refused).
    @ObservationIgnored private var spent = false
    /// The number the last step this runner saw confirm carried. The next one carries a
    /// larger number even when a node's count is a block behind.
    @ObservationIgnored private var lastNonce: Int?

    // MARK: Making one

    /// What the card calls. The app's own parts; in a Debug build on a stand-in wallet
    /// (`Features.walletStandIn`), the scripted run of `PlanRunDemo`, which sends nothing.
    convenience init(plan: Plan, signer: WalletSigner?, phase: PlanPhase = .ready) {
        #if DEBUG
        if let script = PlanRunDemo.launchScript {
            self.init(plan: plan, phase: phase, parts: PlanRunDemo.parts(script, for: plan))
            return
        }
        #endif
        self.init(plan: plan, phase: phase, parts: .live(signer))
    }

    /// Every dependency named. The ones that reach outside the runner (Face ID, the nodes,
    /// the marker, whether the app is on screen, the ledger) have no default, so no test
    /// reaches a Base node, `UserDefaults.standard` or the app's own state by leaving one out.
    convenience init(plan: Plan, signer: WalletSigner?, phase: PlanPhase = .ready,
                     authenticator: DeviceAuthenticator, nonces: NonceSource, receipts: ReceiptSource,
                     hold: SendHoldStore, presence: PlanPresence, record: @escaping (PlanReceipt) -> Void,
                     door: PlanDoor = SendGuardDoor(),
                     uptime: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
                     now: @escaping @Sendable () -> Date = { Date() }) {
        self.init(plan: plan, phase: phase, parts: PlanRunParts(
            signer: signer, door: door, authenticator: authenticator, nonces: nonces, receipts: receipts,
            hold: hold, presence: presence, record: record, uptime: uptime, now: now))
    }

    init(plan: Plan, phase: PlanPhase = .ready, parts: PlanRunParts) {
        self.plan = plan
        self.phase = phase
        self.signer = parts.signer
        self.door = parts.door
        self.authenticator = parts.authenticator
        self.nonces = parts.nonces
        self.receipts = parts.receipts
        self.hold = parts.hold
        self.presence = parts.presence
        self.record = parts.record
        self.uptime = parts.uptime
        self.now = parts.now
        self.isDemo = parts.isDemo
    }

    // MARK: What a screen asks

    /// True from the instant the button is held until the run has an outcome: leaving the
    /// sheet now would abandon a confirmation, a send or a receipt. The sheet's Close and
    /// swipe are off while this is true (as the trade sheet's are for a swap in flight).
    var isBusy: Bool {
        if inFlight { return true }
        switch phase {
        case .confirming, .working: return true
        case .ready, .done, .failed: return false
        }
    }

    /// A step of this plan went through and the run then stopped where trying again is
    /// allowed (`PlanFailure.canRetry`). THIS runner sends nothing more: a step that went
    /// through is never sent twice. Make the plan again (`PlanMaker.make`) and a new
    /// runner. A recipe leaves an approval out when the chain already allows it, so the
    /// new plan is the rest.
    var needsNewPlan: Bool {
        guard case .failed(let failure) = phase else { return false }
        return failure.canRetry && !hashes.isEmpty
    }

    /// May `sign()` start a run? Only from `ready`, or from a failure that said so, and
    /// never once this runner has had a step go through or lost sight of one.
    private var mayStart: Bool {
        guard !inFlight, !running, !spent, !outcomeUnknown, hashes.isEmpty else { return false }
        switch phase {
        case .ready: return true
        case .failed(let failure): return failure.canRetry
        case .confirming, .working, .done: return false
        }
    }

    // MARK: The person's one action

    /// The person held the button: confirm once, then send every step in order.
    /// A second call while one is running does nothing.
    func sign() async {
        guard claim() else { return }
        await run()
    }

    /// The first, synchronous half of `sign()` (as `SwapExecutor.claim`): from this instant
    /// the runner is busy, so Close pressed in the same moment cannot leave a run going
    /// behind a screen that is gone. False: nothing to run.
    func claim() -> Bool {
        guard mayStart else { return false }
        inFlight = true
        // Watched from the instant the button is held (security.md M1).
        presence.start()
        return true
    }

    /// The second half, after `claim()` said yes.
    func run() async {
        guard inFlight, !running else { return }
        running = true
        defer { presence.stop(); running = false; inFlight = false }

        guard !plan.steps.isEmpty else { return fail(0, PlanRunWords.nothingToSign, PlanRunWords.nothingSent) }
        guard let signer, let address = StrictASCII.address(signer.address) else {
            return fail(0, PlanRefusal.noWallet.sentence, PlanRunWords.nothingSent)
        }
        guard address == plan.wallet.lowercased() else {
            return fail(0, PlanRunWords.otherWallet, PlanRunWords.nothingSent)
        }

        // Before Face ID, what the swap and the send ask at Review: is an earlier
        // transaction from this wallet still unaccounted for? (Base is asked only when a
        // marker is there, so a clear way costs no wait.)
        if let stop = await SendHold.sentence(for: address, store: hold, nonces: nonces, now: now) {
            return fail(0, stop, SendHold.notNow, canRetry: true)
        }

        // ONE confirmation, for every byte of every step.
        phase = .confirming
        let pass: PlanPass
        do {
            pass = try await door.confirm(plan, authenticator: authenticator)
        } catch PlanGuardError.notAuthenticated(let problem) {
            // Closed by the person: back to where they were. Nothing failed, nothing was sent.
            if problem == .cancelled { phase = .ready; return }
            return fail(0, problem.sentence, PlanRunWords.nothingSent, canRetry: problem == .failed)
        } catch PlanGuardError.refused(let refusal) {
            // A swap priced too long ago: Try again makes the plan anew, at a fresh price.
            return fail(0, refusal.sentence, PlanRunWords.nothingSent, canRetry: Self.freshPriceHelps(refusal))
        } catch {
            return fail(0, PlanRunWords.notChecked, PlanRunWords.nothingSent)
        }

        // However the run ends from here, the door is told: nothing more on this confirmation.
        defer { door.end(pass) }

        for index in plan.steps.indices {
            guard await send(index, pass: pass, signer: signer, address: address) else { return }
        }

        let receipt = PlanReceipt(words: plan.wish.words, line: PlanWords.receiptLine(plan), app: plan.wish.app,
                                  wallet: address, hashes: hashes, date: now())
        spent = true
        record(receipt)
        phase = .done(receipt)
    }

    // MARK: One step

    /// Sends step `index` and waits for it. True: it went through, go on. False: the run
    /// stopped and `phase` says why.
    private func send(_ index: Int, pass: PlanPass, signer: WalletSigner, address: String) async -> Bool {
        let step = plan.steps[index]
        let kind = step.reading.kind
        phase = .working(step: index, .checking)

        // ONE number. Read here from two nodes (the larger), written in the marker, handed
        // to the signer, so the transaction carries exactly it. No number: nothing is sent.
        guard let counts = try? await nonces.counts(address) else {
            fail(index, SendHold.noNumberSentence, landed, canRetry: true)
            return false
        }
        // A marker that is not this run's (this run clears its own before the next step),
        // or an earlier transaction dropped as "never went out" whose number has moved on.
        if let stop = SendHold.stopAtConfirm(for: address, counts: counts, store: hold, now: now()) {
            fail(index, stop, hashes.isEmpty ? SendHold.notNow : landed, canRetry: true)
            return false
        }
        let nonce = max(counts.pending, lastNonce.map { $0 + 1 } ?? 0)

        // security.md M1: one confirmation covers every step, so somebody must still be
        // there for each. If the app has gone to the background since the hold (the phone
        // was locked, another app came to the front), no NEW step is asked for, however
        // much later the app comes back. Nothing stands between this and the wallet being
        // asked but the door itself: there is no wait from here to `signer.send`.
        if presence.away {
            fail(index, PlanRunWords.away(kind), landed, canRetry: true)
            return false
        }

        // The marker is written BEFORE the door and BEFORE the wallet is asked, so an app
        // that is ended before the answer still holds the next plan, swap or send. It is
        // removed only when an outcome is SEEN (`SendHold.seen`).
        let mine = SendHoldMarker(address: address, nonce: nonce, at: now())
        hold.marker = mine

        // The door: this plan, this confirmation, still fresh, this step and no other,
        // read back again as what the card shows.
        let permit: PlanStepPermit
        do {
            permit = try door.permit(forStep: index, of: plan, pass: pass, uptime: uptime())
            // What is sent is the step the card shows, byte for byte.
            guard permit.tx == step.tx else { throw PlanGuardError.refused(SendGuard.planChanged) }
        } catch {
            // Refused before the wallet was asked: nothing left the phone. That is seen.
            SendHold.seen(mine, mined: false, store: hold)
            if case PlanGuardError.refused(let refusal) = error {
                if refusal.code == SendGuard.planExpired.code {
                    fail(index, PlanRunWords.expired(kind), landed, canRetry: true)
                } else if refusal.code == SendGuard.planStale.code {
                    fail(index, refusal.sentence, landed, canRetry: true)
                } else {
                    fail(index, refusal.sentence, landed)
                }
            } else {
                fail(index, PlanRunWords.notChecked, landed)
            }
            return false
        }

        phase = .working(step: index, .sending)
        let hash: String
        do {
            hash = try await signer.send(permit.tx, permit: permit.permit, nonce: nonce)
            // What came back must be a hash before it is asked about or linked.
            guard EvmRPC.isHash(hash) else { throw EvmRPCError.badResponse }
        } catch is SendRefusal {
            // Refused by `SendFloor` before anything reached the wallet's backend.
            SendHold.seen(mine, mined: false, store: hold)
            fail(index, PlanRunWords.notSent(kind), landed)
            return false
        } catch {
            // The wallet was asked and then threw (a timeout on the answer, a dropped
            // connection). The transaction may be on Base. Terminal: no retry, never
            // "nothing was sent". The marker stays.
            outcomeUnknown = true
            fail(index, PlanRunWords.lost(kind), PlanRunWords.unseen(plan, landed: hashes.count, step: index, sent: false))
            return false
        }

        stoppedHash = hash
        phase = .working(step: index, .waiting)
        let receipt: EvmReceipt
        do {
            receipt = try await receipts.receipt(for: hash, timeout: Self.receiptTimeout)
            // A receipt for some other transaction says nothing about this one.
            guard receipt.transactionHash.lowercased() == hash.lowercased() else { throw TwoSourceReceipts.Check.unconfirmed }
        } catch {
            // Not seen: the marker stays, and the run is over.
            outcomeUnknown = true
            let what: String
            if case TwoSourceReceipts.Check.unconfirmed = error { what = PlanRunWords.unconfirmed(kind) } else { what = PlanRunWords.notSeen(kind) }
            fail(index, what, PlanRunWords.unseen(plan, landed: hashes.count, step: index, sent: true))
            return false
        }

        // Two nodes agree on a receipt (included, ok or rejected): seen. The number is used.
        SendHold.seen(mine, mined: true, store: hold)
        lastNonce = nonce
        guard receipt.succeeded else {
            fail(index, PlanRunWords.rejected(kind), PlanRunWords.rejected(plan, landed: hashes.count, step: index))
            return false
        }
        stoppedHash = nil
        hashes.append(hash)
        return true
    }

    // MARK: Stopping

    /// Where the money is when nothing but the steps in `hashes` left the phone.
    private var landed: String { PlanRunWords.stopped(plan, landed: hashes.count) }

    /// Refusals about a swap's price or its age: making the plan again gets a fresh one.
    nonisolated static func freshPriceHelps(_ refusal: PlanRefusal) -> Bool {
        [SendGuard.planStale.code, SendGuard.planPrice.code, SendGuard.planPriceOff.code].contains(refusal.code)
    }

    private func fail(_ step: Int, _ sentence: String, _ money: String, canRetry: Bool = false) {
        if !canRetry { spent = true }
        phase = .failed(PlanFailure(step: step, sentence: sentence, money: money, hashes: hashes, canRetry: canRetry))
    }
}
