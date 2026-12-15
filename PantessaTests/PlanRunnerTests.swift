import Foundation
import UIKit
import Testing
@testable import Pantessa

// Squad ios-plan (2026-12-15), lane run: `PlanRunner`, the state machine that sends a plan.
// No network, no real key, nothing signed, no `UserDefaults.standard`: a fake signer, a fake
// authenticator, fake nodes, a marker kept in memory.
//
// Two halves. The first runs the state machine against a door of the test's own
// (`RunDoor`), with plans made by hand, so every stop can be forced. The second runs it
// through the REAL door (`SendGuard.confirm`, `SendGuard.issue`) with plans the real
// recipes built, and `MockSigner`, which applies the real floor to every permit.

// MARK: - Fakes

private final class RunClock: @unchecked Sendable {
    var uptime: TimeInterval = 1_000
    var date = Date(timeIntervalSince1970: 1_797_000_000)
}

/// Counts how often Face ID was asked for, and what the sheet said.
private struct RunAuth: DeviceAuthenticator {
    final class Box: @unchecked Sendable {
        var reasons: [String] = []
        var problem: DeviceAuthProblem?
    }
    let box = Box()
    func authenticate(reason: String) async throws {
        box.reasons.append(reason)
        if let problem = box.problem { throw problem }
    }
}

/// The wallet's transaction counts without a node. `failAt`: the reads that no node answers.
private struct RunNonces: NonceSource {
    final class Box: @unchecked Sendable {
        var counts = NonceCounts(mined: 7, pending: 7)
        var reads = 0
        var failAt: Set<Int> = []
        var offline = false
    }
    let box = Box()
    func counts(_ address: String) async throws -> NonceCounts {
        let mine = box.reads
        box.reads += 1
        if box.offline || box.failAt.contains(mine) { throw EvmRPCError.offline }
        return box.counts
    }
}

private actor RunGate {
    private var open = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    func wait() async { if open { return }; await withCheckedContinuation { waiters.append($0) } }
    func release() { open = true; waiters.forEach { $0.resume() }; waiters = [] }
}

/// One answer per receipt asked for, in order; the last one repeats.
private struct RunReceipts: ReceiptSource {
    enum Answer { case ok, rejected, unconfirmed, timedOut, otherHash }
    final class Box: @unchecked Sendable {
        var answers: [Answer] = [.ok]
        var asked: [String] = []
        /// The marker as it was each time a receipt was asked for.
        var markers: [SendHoldMarker?] = []
        var hold: SendHoldStore?
        /// Seconds the monotonic clock jumps while receipt `n` is waited for.
        var slow: [Int: TimeInterval] = [:]
        var clock: RunClock?
        var gate: RunGate?
    }
    let box = Box()
    func receipt(for hash: String, timeout: Duration) async throws -> EvmReceipt {
        let mine = box.asked.count
        box.asked.append(hash)
        box.markers.append(box.hold?.marker)
        if let gate = box.gate { await gate.wait() }
        if let jump = box.slow[mine] { box.clock?.uptime += jump }
        switch box.answers[min(mine, box.answers.count - 1)] {
        case .ok: return EvmReceipt(transactionHash: hash, succeeded: true, blockNumber: 1)
        case .rejected: return EvmReceipt(transactionHash: hash, succeeded: false, blockNumber: 1)
        case .unconfirmed: throw TwoSourceReceipts.Check.unconfirmed
        case .timedOut: throw EvmRPCError.timedOut
        case .otherHash: return EvmReceipt(transactionHash: "0x" + String(repeating: "cd", count: 32), succeeded: true, blockNumber: 1)
        }
    }
}

/// A wallet that signs nothing. One answer per send, in order; the last one repeats.
private final class RunSigner: WalletSigner, @unchecked Sendable {
    enum Answer { case hash, lost, refused, notAHash }
    var address: String?
    var answers: [Answer] = [.hash]
    private(set) var asked: [EvmTx] = []
    private(set) var numbers: [Int?] = []
    /// The marker as it was at the instant each send was asked for.
    private(set) var markers: [SendHoldMarker?] = []
    var hold: SendHoldStore?
    var gate: RunGate?

    init(address: String? = Hand.wallet) { self.address = address }

    static func hash(_ n: Int) -> String { "0x" + String(repeating: "0", count: 62) + String(format: "%02x", n + 1) }

    func signMessage(_ text: String) async throws -> String { "0x" }

    func send(_ tx: EvmTx, permit: SendPermit?, nonce: Int?) async throws -> String {
        let mine = asked.count
        asked.append(tx)
        numbers.append(nonce)
        markers.append(hold?.marker)
        if let gate { await gate.wait() }
        switch answers[min(mine, answers.count - 1)] {
        case .hash: return Self.hash(mine)
        case .lost: throw URLError(.timedOut)
        case .refused: throw SendRefusal.permitExpired
        case .notAHash: return "0x12"
        }
    }
}

/// A door of the test's own. It asks the authenticator once, as the real one does, keeps
/// the confirmation's lifetime, and hands the steps out in order. It can make no permit:
/// only `RunSigner`, which checks none, will "send" behind it.
private struct RunDoor: PlanDoor {
    final class Box: @unchecked Sendable {
        var confirms = 0
        var issued: [Int] = []
        /// How often the runner said "this run is over".
        var ended = 0
        var confirmedAt: TimeInterval = 0
        var refuseConfirm: PlanRefusal?
        var refuseStep: [Int: PlanRefusal] = [:]
        /// A door that hands back some other transaction than the step's.
        var swapTx: EvmTx?
    }
    let box = Box()
    let clock: RunClock

    func confirm(_ plan: Plan, authenticator: DeviceAuthenticator) async throws -> PlanPass {
        if let refusal = box.refuseConfirm { throw PlanGuardError.refused(refusal) }
        do {
            try await authenticator.authenticate(reason: plan.line)
        } catch let problem as DeviceAuthProblem {
            throw PlanGuardError.notAuthenticated(problem)
        }
        box.confirms += 1
        box.confirmedAt = clock.uptime
        return PlanPass(confirmation: nil)
    }

    func permit(forStep index: Int, of plan: Plan, pass: PlanPass, uptime: TimeInterval) throws -> PlanStepPermit {
        guard uptime - box.confirmedAt <= PlanConfirmation.lifetime else { throw PlanGuardError.refused(SendGuard.planExpired) }
        if let refusal = box.refuseStep[index] { throw PlanGuardError.refused(refusal) }
        guard box.issued.count == index else { throw PlanGuardError.refused(SendGuard.planOrder) }
        box.issued.append(index)
        return PlanStepPermit(tx: box.swapTx ?? plan.steps[index].tx, permit: nil)
    }

    func end(_ pass: PlanPass) { box.ended += 1 }
}

/// Whether the app has left the screen, as the test says.
@MainActor
private final class RunPresence: PlanPresence {
    var away = false
    private(set) var starts = 0
    private(set) var stops = 0
    func start() { starts += 1 }
    func stop() { stops += 1 }
}

// MARK: - Plans made by hand

private enum Hand {
    static let wallet = "0x8f3a41c07d2be95a66f01c2d94e7b35a0c1d2e4f"
    static let usdc = "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913"
    static let morpho = "0xbbbbbbbbbb9cc5e90e3b3af64bdaf62c37eeffcb"
    static let weth = "0x4200000000000000000000000000000000000006"

    static let fifty = PlanMoney(symbol: "USDC", human: "50", atoms: "50000000")
    static let fiftyInMorpho = PlanMoney(symbol: "USDC", human: "50", atoms: "50000000", place: "in Morpho")

    static func approval(atoms: Decimal = 50_000_000, spender: String = morpho) -> PlanStep {
        PlanStep(id: 0, app: "morpho", title: "Let Morpho take 50 USDC",
                 tx: PlanApprove.build(token: usdc, spender: spender, atoms: atoms)!,
                 reading: PlanReading(kind: .approve, leaves: nil, arrives: nil, contract: usdc, contractName: "USDC on Base",
                                      checks: ["The approval is for exactly 50 USDC"]))
    }

    static func deposit(id: Int) -> PlanStep {
        PlanStep(id: id, app: "morpho", title: "Lend 50 USDC",
                 tx: EvmTx(to: morpho, data: "0xa99aad89" + String(repeating: "0", count: 64), value: "0", chainId: WalletChain.base),
                 reading: PlanReading(kind: .supply, leaves: fifty, arrives: fiftyInMorpho, contract: morpho, contractName: "Morpho",
                                      checks: ["Goes to Morpho on Base"]))
    }

    static let lendWish = PlanWish(verb: .supply, app: "morpho", token: "USDC", amount: .exact("50"), words: "lend 50 usdc on morpho")

    /// Two steps: an exact approval, then the deposit it is for.
    static var lend: Plan {
        Plan(wish: lendWish, wallet: wallet, steps: [approval(), deposit(id: 1)], line: "Lend 50 USDC on Morpho",
             leaves: fifty, arrives: fiftyInMorpho)
    }

    /// One step: the chain already allows it.
    static var lendOnly: Plan {
        Plan(wish: lendWish, wallet: wallet, steps: [deposit(id: 0)], line: "Lend 50 USDC on Morpho", leaves: fifty, arrives: fiftyInMorpho)
    }

    static var wrap: Plan {
        let eth = PlanMoney(symbol: "ETH", human: "0.01", atoms: "10000000000000000")
        let wrapped = PlanMoney(symbol: "WETH", human: "0.01", atoms: "10000000000000000")
        let step = PlanStep(id: 0, app: PlanWish.wrapped, title: "Wrap 0.01 ETH",
                            tx: EvmTx(to: weth, data: "0xd0e30db0", value: "10000000000000000", chainId: WalletChain.base),
                            reading: PlanReading(kind: .wrap, leaves: eth, arrives: wrapped, contract: weth,
                                                 contractName: "the WETH contract on Base", checks: []))
        return Plan(wish: PlanWish(verb: .wrap, app: PlanWish.wrapped, token: "ETH", amount: .exact("0.01"), words: "Wrap 0.01 ETH"),
                    wallet: wallet, steps: [step], line: "Wrap 0.01 ETH", leaves: eth, arrives: wrapped)
    }

    static var withdraw: Plan {
        let step = PlanStep(id: 0, app: "morpho", title: "Withdraw 50 USDC",
                            tx: EvmTx(to: morpho, data: "0x5c2bea49" + String(repeating: "0", count: 64), value: "0", chainId: WalletChain.base),
                            reading: PlanReading(kind: .withdraw, leaves: fiftyInMorpho, arrives: fifty, contract: morpho,
                                                 contractName: "Morpho", checks: []))
        return Plan(wish: PlanWish(verb: .withdraw, app: "morpho", token: "USDC", amount: .exact("50"), words: "Withdraw 50 USDC from Morpho"),
                    wallet: wallet, steps: [step], line: "Withdraw 50 USDC from Morpho", leaves: fiftyInMorpho, arrives: fifty)
    }
}

/// One runner and everything around it.
@MainActor
private final class Rig {
    let plan: Plan
    let clock = RunClock()
    let signer = RunSigner()
    let auth = RunAuth()
    let nonces = RunNonces()
    let receipts = RunReceipts()
    let hold = MemorySendHoldStore()
    let presence = RunPresence()
    let door: RunDoor
    var kept: [PlanReceipt] = []
    private(set) var runner: PlanRunner!

    init(_ plan: Plan = Hand.lend) {
        self.plan = plan
        door = RunDoor(clock: clock)
        signer.hold = hold
        receipts.box.hold = hold
        receipts.box.clock = clock
        let clock = clock
        runner = PlanRunner(plan: plan, signer: signer, authenticator: auth, nonces: nonces, receipts: receipts,
                            hold: hold, presence: presence, record: { [weak self] in self?.kept.append($0) }, door: door,
                            uptime: { clock.uptime }, now: { clock.date })
    }

    var failure: PlanFailure? {
        if case .failed(let failure) = runner.phase { return failure }
        return nil
    }

    var receipt: PlanReceipt? {
        if case .done(let receipt) = runner.phase { return receipt }
        return nil
    }

    /// Waits (bounded) until `condition` is true.
    func until(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<4_000 where !condition() { try? await Task.sleep(for: .milliseconds(1)) }
    }
}

private let approvalAllows = "It lets Morpho take 50 USDC and no more."

// MARK: - The state machine

@MainActor @Suite struct PlanRunnerTests {

    // MARK: The whole way

    @Test func oneConfirmationSendsEveryStepInOrder() async {
        let rig = Rig()
        await rig.runner.sign()

        // Face ID once, saying the plan's own line.
        #expect(rig.auth.box.reasons == ["Lend 50 USDC on Morpho"])
        #expect(rig.door.box.confirms == 1)
        #expect(rig.door.box.issued == [0, 1])
        // Both steps, in order, byte for byte, each with its own number.
        #expect(rig.signer.asked == rig.plan.steps.map(\.tx))
        #expect(rig.signer.numbers == [7, 8])
        // One hash per step on the receipt; the words that started it; kept once.
        let receipt = rig.receipt
        #expect(receipt?.hashes == [RunSigner.hash(0), RunSigner.hash(1)])
        #expect(receipt?.words == "lend 50 usdc on morpho")
        #expect(receipt?.line == "Lend 50 USDC on Morpho")
        #expect(receipt?.app == "morpho")
        #expect(receipt?.wallet == Hand.wallet)
        #expect(receipt?.date == rig.clock.date)
        #expect(rig.kept == receipt.map { [$0] })
        #expect(rig.runner.hashes == receipt?.hashes)
        #expect(rig.hold.marker == nil)
        #expect(!rig.runner.isBusy)
        #expect(!rig.runner.isDemo)
    }

    @Test func aOneStepPlanIsOneSend() async {
        let rig = Rig(Hand.wrap)
        await rig.runner.sign()
        #expect(rig.signer.asked == [Hand.wrap.steps[0].tx])
        #expect(rig.receipt?.hashes == [RunSigner.hash(0)])
        #expect(rig.auth.box.reasons == ["Wrap 0.01 ETH"])
    }

    @Test func thePhasesAreTheOnesTheCardDraws() async {
        let rig = Rig()
        let signerGate = RunGate(), receiptGate = RunGate()
        rig.signer.gate = signerGate
        rig.receipts.box.gate = receiptGate
        #expect(rig.runner.phase == .ready)
        let run = Task { await rig.runner.sign() }

        await rig.until { rig.signer.asked.count == 1 }
        #expect(rig.runner.phase == .working(step: 0, .sending))
        #expect(rig.runner.isBusy)
        await signerGate.release()
        await rig.until { rig.receipts.box.asked.count == 1 }
        #expect(rig.runner.phase == .working(step: 0, .waiting))
        #expect(rig.runner.isBusy)
        await receiptGate.release()
        await run.value
        #expect(rig.receipt != nil)
        #expect(!rig.runner.isBusy)
    }

    // MARK: Before anything is sent

    @Test func faceIDClosedGoesBackToReadyAndNothingIsSent() async {
        let rig = Rig()
        rig.auth.box.problem = .cancelled
        await rig.runner.sign()
        #expect(rig.runner.phase == .ready)
        #expect(rig.signer.asked.isEmpty)
        #expect(rig.nonces.box.reads == 0)
        #expect(rig.hold.marker == nil)
        #expect(rig.kept.isEmpty)
        #expect(!rig.runner.isBusy)

        // The same card can be signed after all.
        rig.auth.box.problem = nil
        await rig.runner.sign()
        #expect(rig.receipt?.hashes.count == 2)
    }

    @Test func faceIDNotMatchingFailsWithNothingSentAndMayBeTriedAgain() async {
        let rig = Rig()
        rig.auth.box.problem = .failed
        await rig.runner.sign()
        #expect(rig.failure == PlanFailure(step: 0, sentence: DeviceAuthProblem.failed.sentence, money: "Nothing was sent.", canRetry: true))
        #expect(rig.signer.asked.isEmpty)
        rig.auth.box.problem = nil
        await rig.runner.sign()
        #expect(rig.receipt != nil)
    }

    @Test func aPhoneThatCannotConfirmIsNotOfferedAgain() async {
        let rig = Rig()
        rig.auth.box.problem = .unavailable
        await rig.runner.sign()
        #expect(rig.failure == PlanFailure(step: 0, sentence: DeviceAuthProblem.unavailable.sentence, money: "Nothing was sent."))
        rig.auth.box.problem = nil
        await rig.runner.sign()
        #expect(rig.auth.box.reasons.count == 1)
        #expect(rig.signer.asked.isEmpty)
    }

    @Test func aPlanTheDoorRefusesIsNeverShownToFaceID() async {
        let rig = Rig()
        rig.door.box.refuseConfirm = SendGuard.planUnread
        await rig.runner.sign()
        #expect(rig.failure == PlanFailure(step: 0, sentence: SendGuard.planUnread.sentence, money: "Nothing was sent."))
        #expect(rig.auth.box.reasons.isEmpty)
        #expect(rig.signer.asked.isEmpty)
        #expect(rig.hold.marker == nil)
    }

    @Test func anEarlierSendStillOnItsWayStopsThePlanBeforeFaceID() async {
        let rig = Rig()
        rig.hold.marker = SendHoldMarker(address: Hand.wallet, nonce: 7, at: rig.clock.date)
        rig.nonces.box.counts = NonceCounts(mined: 7, pending: 8)
        await rig.runner.sign()
        #expect(rig.failure == PlanFailure(step: 0, sentence: SendHold.waitSentence, money: SendHold.notNow, canRetry: true))
        #expect(rig.auth.box.reasons.isEmpty)
        #expect(rig.signer.asked.isEmpty)
        // The earlier marker is not this run's to remove.
        #expect(rig.hold.marker?.nonce == 7)
    }

    @Test func anEarlierSendThatDidGoOutIsSaidOnceThenThePlanRuns() async {
        let rig = Rig()
        rig.hold.marker = SendHoldMarker(address: Hand.wallet, nonce: 7, at: rig.clock.date)
        rig.nonces.box.counts = NonceCounts(mined: 8, pending: 8)
        await rig.runner.sign()
        #expect(rig.failure == PlanFailure(step: 0, sentence: SendHold.wentOutSentence, money: SendHold.notNow, canRetry: true))
        #expect(rig.signer.asked.isEmpty)

        await rig.runner.sign()
        #expect(rig.receipt?.hashes.count == 2)
        #expect(rig.signer.numbers == [8, 9])
    }

    @Test func anotherWalletsMarkerHoldsNothing() async {
        let rig = Rig()
        rig.hold.marker = SendHoldMarker(address: "0x1111111111111111111111111111111111111111", nonce: 3, at: rig.clock.date)
        await rig.runner.sign()
        #expect(rig.receipt?.hashes.count == 2)
    }

    @Test func noSignerNoRun() async {
        let rig = Rig()
        let runner = PlanRunner(plan: rig.plan, signer: nil, authenticator: rig.auth, nonces: rig.nonces, receipts: rig.receipts,
                                hold: rig.hold, presence: rig.presence, record: { _ in }, door: rig.door)
        await runner.sign()
        #expect(runner.phase == .failed(PlanFailure(step: 0, sentence: PlanRefusal.noWallet.sentence, money: "Nothing was sent.")))
        #expect(rig.auth.box.reasons.isEmpty)
    }

    @Test func aPlanMadeForAnotherWalletIsNotSigned() async {
        let rig = Rig()
        rig.signer.address = "0x1111111111111111111111111111111111111111"
        await rig.runner.sign()
        #expect(rig.failure == PlanFailure(step: 0, sentence: PlanRunWords.otherWallet, money: "Nothing was sent."))
        #expect(rig.auth.box.reasons.isEmpty)
        #expect(rig.signer.asked.isEmpty)
    }

    @Test func aPlanWithNoStepsHasNothingToSign() async {
        let empty = Plan(wish: Hand.lendWish, wallet: Hand.wallet, steps: [], line: "Lend 50 USDC on Morpho", leaves: Hand.fifty, arrives: Hand.fiftyInMorpho)
        let rig = Rig(empty)
        await rig.runner.sign()
        #expect(rig.failure == PlanFailure(step: 0, sentence: PlanRunWords.nothingToSign, money: "Nothing was sent."))
        #expect(rig.auth.box.reasons.isEmpty)
    }

    // MARK: The number

    @Test func noNumberNoSendAndTheNextTryIsANewConfirmation() async {
        let rig = Rig()
        rig.nonces.box.offline = true
        await rig.runner.sign()
        #expect(rig.failure == PlanFailure(step: 0, sentence: SendHold.noNumberSentence, money: "Nothing was sent.", canRetry: true))
        #expect(rig.signer.asked.isEmpty)
        #expect(rig.hold.marker == nil)
        #expect(!rig.runner.needsNewPlan)

        rig.nonces.box.offline = false
        await rig.runner.sign()
        #expect(rig.receipt?.hashes.count == 2)
        #expect(rig.auth.box.reasons.count == 2)
    }

    @Test func noNumberForStepTwoStopsWithTheApprovalSaid() async {
        let rig = Rig()
        rig.nonces.box.failAt = [1]
        await rig.runner.sign()
        #expect(rig.failure == PlanFailure(
            step: 1, sentence: SendHold.noNumberSentence,
            money: "The approval went through and nothing else was sent. " + approvalAllows,
            hashes: [RunSigner.hash(0)], canRetry: true))
        #expect(rig.signer.asked.count == 1)
        #expect(rig.hold.marker == nil)
        #expect(rig.runner.needsNewPlan)
    }

    @Test func aNodeThatIsBehindNeverGivesStepTwoTheSameNumber() async {
        let rig = Rig()
        // Both reads say 7: the second node has not seen the approval yet.
        await rig.runner.sign()
        #expect(rig.signer.numbers == [7, 8])
        // A node that has moved further on wins.
        let other = Rig()
        other.nonces.box.counts = NonceCounts(mined: 11, pending: 12)
        await other.runner.sign()
        #expect(other.signer.numbers == [12, 13])
    }

    // MARK: The marker

    @Test func theMarkerIsWrittenBeforeTheWalletIsAskedAndClearedOnlyOnASeenOutcome() async {
        let rig = Rig()
        await rig.runner.sign()
        // At the instant each send was asked for, the marker was there, with the number
        // the transaction carries.
        #expect(rig.signer.markers == [
            SendHoldMarker(address: Hand.wallet, nonce: 7, at: rig.clock.date),
            SendHoldMarker(address: Hand.wallet, nonce: 8, at: rig.clock.date),
        ])
        #expect(rig.signer.markers.map { $0?.nonce } == rig.signer.numbers)
        // Still there while each receipt was waited for.
        #expect(rig.receipts.box.markers.map { $0?.nonce } == [7, 8])
        // Two nodes agreed on both: gone.
        #expect(rig.hold.marker == nil)
        #expect(rig.hold.released == nil)
    }

    @Test func aMarkerThatIsNotThisRunsStopsTheNextStep() async {
        let rig = Rig()
        let gate = RunGate()
        rig.receipts.box.gate = gate
        let run = Task { await rig.runner.sign() }
        await rig.until { rig.receipts.box.asked.count == 1 }
        // While the approval waits, the marker is replaced by one this run did not write.
        let other = SendHoldMarker(address: Hand.wallet, nonce: 20, at: rig.clock.date)
        rig.hold.marker = other
        await gate.release()
        await run.value
        #expect(rig.failure == PlanFailure(
            step: 1, sentence: SendHold.waitSentence,
            money: "The approval went through and nothing else was sent. " + approvalAllows,
            hashes: [RunSigner.hash(0)], canRetry: true))
        #expect(rig.signer.asked.count == 1)
        // Not this run's to remove.
        #expect(rig.hold.marker == other)
    }

    // MARK: The door, step by step

    @Test func aRefusalAtStepTwoStopsWithTheApprovalSaid() async {
        let rig = Rig()
        rig.door.box.refuseStep = [1: SendGuard.planChanged]
        await rig.runner.sign()
        #expect(rig.failure == PlanFailure(
            step: 1, sentence: SendGuard.planChanged.sentence,
            money: "The approval went through and nothing else was sent. " + approvalAllows,
            hashes: [RunSigner.hash(0)]))
        // The wallet was never asked for step two, and that is a seen outcome.
        #expect(rig.signer.asked == [rig.plan.steps[0].tx])
        #expect(rig.hold.marker == nil)
        #expect(rig.kept.isEmpty)
        #expect(!rig.runner.needsNewPlan)
        await rig.runner.sign()
        #expect(rig.signer.asked.count == 1)
    }

    @Test func aRefusalAtStepOneSendsNothing() async {
        let rig = Rig()
        rig.door.box.refuseStep = [0: SendGuard.planUnread]
        await rig.runner.sign()
        #expect(rig.failure == PlanFailure(step: 0, sentence: SendGuard.planUnread.sentence, money: "Nothing was sent."))
        #expect(rig.signer.asked.isEmpty)
        #expect(rig.hold.marker == nil)
    }

    @Test func aDoorThatHandsBackAnotherTransactionIsNotSent() async {
        let rig = Rig()
        rig.door.box.swapTx = EvmTx(to: Hand.weth, data: "0xd0e30db0", value: "1", chainId: WalletChain.base)
        await rig.runner.sign()
        #expect(rig.failure == PlanFailure(step: 0, sentence: SendGuard.planChanged.sentence, money: "Nothing was sent."))
        #expect(rig.signer.asked.isEmpty)
        #expect(rig.hold.marker == nil)
    }

    @Test func theConfirmationRunningOutBetweenStepsStopsAndSaysExactlyWhatWentThrough() async {
        let rig = Rig()
        // A slow first step: Base takes longer than one confirmation lasts.
        rig.receipts.box.slow = [0: PlanConfirmation.lifetime + 1]
        await rig.runner.sign()
        #expect(rig.failure == PlanFailure(
            step: 1, sentence: "Your confirmation ran out before the deposit could be sent.",
            money: "The approval went through and nothing else was sent. It lets Morpho take 50 USDC and no more.",
            hashes: [RunSigner.hash(0)], canRetry: true))
        #expect(rig.signer.asked == [rig.plan.steps[0].tx])
        #expect(rig.hold.marker == nil)
        #expect(rig.kept.isEmpty)
        #expect(!rig.runner.isBusy)

        // This runner never sends the approval a second time: the card makes the plan again.
        #expect(rig.runner.needsNewPlan)
        await rig.runner.sign()
        #expect(rig.signer.asked.count == 1)
        #expect(rig.auth.box.reasons.count == 1)

        // The plan made again is the one step that is left, and it runs.
        let again = Rig(Hand.lendOnly)
        await again.runner.sign()
        #expect(again.receipt?.hashes.count == 1)
    }

    @Test func theConfirmationLastsRightUpToItsLifetime() async {
        let rig = Rig()
        rig.receipts.box.slow = [0: PlanConfirmation.lifetime]
        await rig.runner.sign()
        #expect(rig.receipt?.hashes.count == 2)
    }

    @Test func theConfirmationRunningOutBeforeStepOneSendsNothing() async {
        let rig = Rig()
        rig.door.box.refuseStep = [0: SendGuard.planExpired]
        await rig.runner.sign()
        #expect(rig.failure == PlanFailure(step: 0, sentence: "Your confirmation ran out before the approval could be sent.",
                                           money: "Nothing was sent.", canRetry: true))
        #expect(rig.signer.asked.isEmpty)
        #expect(rig.hold.marker == nil)
        #expect(!rig.runner.needsNewPlan)
        // Nothing went through, so the same card may be signed again: a new confirmation.
        rig.door.box.refuseStep = [:]
        await rig.runner.sign()
        #expect(rig.receipt?.hashes.count == 2)
        #expect(rig.auth.box.reasons.count == 2)
    }

    // MARK: Somebody must be there for every step (security.md M1)

    @Test func theAppLeavingTheScreenBetweenStepsStopsBeforeStepTwo() async {
        let rig = Rig()
        let gate = RunGate()
        rig.receipts.box.gate = gate
        let run = Task { await rig.runner.sign() }
        await rig.until { rig.receipts.box.asked.count == 1 }
        // The phone is locked while the approval waits for Base. Much later the app is
        // back on screen and the receipt is in: the watch remembers.
        rig.presence.away = true
        await gate.release()
        await run.value

        // The step already with the wallet finished and was waited for.
        #expect(rig.runner.hashes == [RunSigner.hash(0)])
        // No new step was asked for: not of the door, not of the wallet.
        #expect(rig.door.box.issued == [0])
        #expect(rig.signer.asked == [rig.plan.steps[0].tx])
        #expect(rig.failure == PlanFailure(
            step: 1, sentence: "The app left the screen before the deposit could be sent, so it stopped.",
            money: "The approval went through and nothing else was sent. " + approvalAllows,
            hashes: [RunSigner.hash(0)], canRetry: true))
        // Nothing was handed over for step two, so no marker was written for it.
        #expect(rig.hold.marker == nil)
        #expect(rig.runner.needsNewPlan)
        #expect(rig.kept.isEmpty)
    }

    @Test func aStepAlreadyWithTheWalletStillFinishesWhenTheAppLeaves() async {
        let rig = Rig(Hand.wrap)
        let gate = RunGate()
        rig.signer.gate = gate
        let run = Task { await rig.runner.sign() }
        await rig.until { rig.signer.asked.count == 1 }
        rig.presence.away = true
        await gate.release()
        await run.value
        // The last step was already handed over: it is waited for and the plan is done.
        #expect(rig.receipt?.hashes == [RunSigner.hash(0)])
        #expect(rig.hold.marker == nil)
    }

    @Test func theAppLeavingBeforeStepOneSendsNothingAndMayBeSignedAgain() async {
        let rig = Rig()
        rig.presence.away = true
        await rig.runner.sign()
        #expect(rig.failure == PlanFailure(step: 0, sentence: "The app left the screen before the approval could be sent, so it stopped.",
                                           money: "Nothing was sent.", canRetry: true))
        #expect(rig.door.box.issued.isEmpty)
        #expect(rig.signer.asked.isEmpty)
        #expect(rig.hold.marker == nil)
        rig.presence.away = false
        await rig.runner.sign()
        #expect(rig.receipt?.hashes.count == 2)
    }

    @Test func theScreenIsWatchedFromTheHoldToTheOutcome() async {
        let rig = Rig()
        #expect(rig.presence.starts == 0)
        #expect(rig.runner.claim())
        #expect(rig.presence.starts == 1)
        #expect(rig.presence.stops == 0)
        await rig.runner.run()
        #expect(rig.presence.starts == 1)
        #expect(rig.presence.stops == 1)
        // A press that starts nothing watches nothing.
        await rig.runner.sign()
        #expect(rig.presence.starts == 1)
    }

    @Test func theAppsOwnWatchRemembersTheBackgroundAfterTheAppIsBack() {
        // A center of the test's own: the app's real notification is never posted here.
        let center = NotificationCenter()
        var inBackground = false
        let watch = AppPresence(center: center, inBackground: { inBackground })
        // Not watching yet: nothing is marked.
        center.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        #expect(!watch.away)

        watch.start()
        #expect(!watch.away)
        // Face ID, a banner pulled down: inactive is not away.
        center.post(name: UIApplication.willResignActiveNotification, object: nil)
        #expect(!watch.away)
        // The phone is locked.
        inBackground = true
        center.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        #expect(watch.away)
        // Forty minutes later it is back on screen. Still away: nobody was there.
        inBackground = false
        center.post(name: UIApplication.willEnterForegroundNotification, object: nil)
        #expect(watch.away)

        // The next hold starts a new watch.
        watch.stop()
        watch.start()
        #expect(!watch.away)
        // In the background right now, with no notification seen: away.
        inBackground = true
        #expect(watch.away)
        watch.stop()
        inBackground = false
        center.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        #expect(!watch.away)
    }

    @Test func theDoorIsToldOnceWhenARunIsOverHoweverItEnds() async {
        // Done.
        let done = Rig()
        await done.runner.sign()
        #expect(done.door.box.ended == 1)
        // Refused at step two.
        let refused = Rig()
        refused.door.box.refuseStep = [1: SendGuard.planChanged]
        await refused.runner.sign()
        #expect(refused.door.box.ended == 1)
        // No number for step two.
        let offline = Rig()
        offline.nonces.box.failAt = [1]
        await offline.runner.sign()
        #expect(offline.door.box.ended == 1)
        // The app left the screen before step one.
        let away = Rig()
        away.presence.away = true
        await away.runner.sign()
        #expect(away.door.box.ended == 1)
        // An outcome nobody saw.
        let lost = Rig()
        lost.signer.answers = [.lost]
        await lost.runner.sign()
        #expect(lost.door.box.ended == 1)
        // Rejected by the network.
        let rejected = Rig()
        rejected.receipts.box.answers = [.rejected]
        await rejected.runner.sign()
        #expect(rejected.door.box.ended == 1)
        // Face ID closed, or the plan refused: there was no confirmation to end.
        let closed = Rig()
        closed.auth.box.problem = .cancelled
        await closed.runner.sign()
        #expect(closed.door.box.ended == 0)
        // Each try that passes Face ID is ended once.
        closed.auth.box.problem = nil
        closed.nonces.box.offline = true
        await closed.runner.sign()
        closed.nonces.box.offline = false
        await closed.runner.sign()
        #expect(closed.door.box.confirms == 2)
        #expect(closed.door.box.ended == 2)
    }

    // MARK: The network says no

    @Test func aRevertAtStepOneStopsAndStepTwoIsNeverSent() async {
        let rig = Rig()
        rig.receipts.box.answers = [.rejected]
        await rig.runner.sign()
        #expect(rig.failure == PlanFailure(step: 0, sentence: "The network rejected the approval.",
                                           money: "No money moved; only the network fee was spent."))
        #expect(rig.signer.asked == [rig.plan.steps[0].tx])
        #expect(rig.runner.stoppedHash == RunSigner.hash(0))
        // Seen (two nodes agreed it was rejected): the marker goes.
        #expect(rig.hold.marker == nil)
        #expect(rig.kept.isEmpty)
        await rig.runner.sign()
        #expect(rig.signer.asked.count == 1)
    }

    @Test func aRevertAtStepTwoSaysWhatDidAndDidNotHappen() async {
        let rig = Rig()
        rig.receipts.box.answers = [.ok, .rejected]
        await rig.runner.sign()
        #expect(rig.failure == PlanFailure(
            step: 1, sentence: "The network rejected the deposit.",
            money: "The approval went through; the deposit did not. Your 50 USDC is still in your wallet; only the network fee was spent. The approval lets Morpho take 50 USDC and no more.",
            hashes: [RunSigner.hash(0)]))
        #expect(rig.runner.stoppedHash == RunSigner.hash(1))
        #expect(rig.hold.marker == nil)
        #expect(rig.kept.isEmpty)
        #expect(!rig.runner.needsNewPlan)
        await rig.runner.sign()
        #expect(rig.signer.asked.count == 2)
    }

    @Test func aRevertedWrapSaysTheEthIsStillThere() async {
        let rig = Rig(Hand.wrap)
        rig.receipts.box.answers = [.rejected]
        await rig.runner.sign()
        #expect(rig.failure == PlanFailure(step: 0, sentence: "The network rejected the wrap.",
                                           money: "Your 0.01 ETH is still in your wallet; only the network fee was spent."))
    }

    @Test func aRevertedWithdrawalSaysTheMoneyHasNotMoved() async {
        let rig = Rig(Hand.withdraw)
        rig.receipts.box.answers = [.rejected]
        await rig.runner.sign()
        #expect(rig.failure == PlanFailure(step: 0, sentence: "The network rejected the withdrawal.",
                                           money: "Your 50 USDC in Morpho has not moved; only the network fee was spent."))
    }

    // MARK: An outcome the app never saw

    @Test func aLostAnswerFromTheWalletIsTerminalAndTheMarkerStays() async {
        let rig = Rig()
        rig.signer.answers = [.hash, .lost]
        await rig.runner.sign()
        #expect(rig.failure == PlanFailure(
            step: 1, sentence: "We could not confirm whether your deposit was sent.",
            money: "The approval went through. The deposit may still go through, and your 50 USDC may move. Look at Activity on the Wallet tab before you try again.",
            hashes: [RunSigner.hash(0)]))
        #expect(rig.runner.outcomeUnknown)
        // The marker stays, with the number that transaction carries.
        #expect(rig.hold.marker == SendHoldMarker(address: Hand.wallet, nonce: 8, at: rig.clock.date))
        #expect(rig.kept.isEmpty)
        #expect(!rig.runner.isBusy)
        // Nothing is ever sent again from this runner, whatever is pressed or written.
        await rig.runner.sign()
        rig.runner.phase = .ready
        await rig.runner.sign()
        #expect(rig.signer.asked.count == 2)
        #expect(rig.auth.box.reasons.count == 1)
    }

    @Test func aLostAnswerAtStepOneNeverSaysNothingWasSent() async {
        let rig = Rig()
        rig.signer.answers = [.lost]
        await rig.runner.sign()
        #expect(rig.failure == PlanFailure(
            step: 0, sentence: "We could not confirm whether your approval was sent.",
            money: "The approval may still go through. It moves no money by itself. Look at Activity on the Wallet tab before you try again."))
        #expect(rig.hold.marker?.nonce == 7)
        #expect(rig.signer.asked.count == 1)
        #expect(rig.receipts.box.asked.isEmpty)
    }

    @Test func somethingThatIsNotAHashIsALostAnswer() async {
        let rig = Rig(Hand.wrap)
        rig.signer.answers = [.notAHash]
        await rig.runner.sign()
        #expect(rig.failure == PlanFailure(
            step: 0, sentence: "We could not confirm whether your wrap was sent.",
            money: "The wrap may still go through, and your 0.01 ETH may move. Look at Activity on the Wallet tab before you try again."))
        #expect(rig.hold.marker?.nonce == 7)
        #expect(rig.receipts.box.asked.isEmpty)
        #expect(rig.runner.stoppedHash == nil)
    }

    @Test func anUnconfirmedReceiptIsTerminalAndTheMarkerStays() async {
        let rig = Rig()
        rig.receipts.box.answers = [.unconfirmed]
        await rig.runner.sign()
        #expect(rig.failure == PlanFailure(
            step: 0, sentence: "The approval was sent, but the app could not confirm what happened to it.",
            money: "The approval may have gone through. It moves no money by itself. Look at Activity on the Wallet tab before you try again."))
        #expect(rig.runner.outcomeUnknown)
        #expect(rig.runner.stoppedHash == RunSigner.hash(0))
        #expect(rig.hold.marker?.nonce == 7)
        // Step two is never sent behind an approval nobody saw confirm.
        #expect(rig.signer.asked.count == 1)
        await rig.runner.sign()
        #expect(rig.signer.asked.count == 1)
    }

    @Test func anUnconfirmedReceiptAtStepTwoSaysTheMoneyMayHaveMoved() async {
        let rig = Rig()
        rig.receipts.box.answers = [.ok, .unconfirmed]
        await rig.runner.sign()
        #expect(rig.failure == PlanFailure(
            step: 1, sentence: "The deposit was sent, but the app could not confirm what happened to it.",
            money: "The approval went through. The deposit may have gone through, and your 50 USDC may have moved. Look at Activity on the Wallet tab before you try again.",
            hashes: [RunSigner.hash(0)]))
        #expect(rig.hold.marker?.nonce == 8)
        #expect(rig.kept.isEmpty)
    }

    @Test func aReceiptThatNeverComesIsTerminalToo() async {
        let rig = Rig(Hand.wrap)
        rig.receipts.box.answers = [.timedOut]
        await rig.runner.sign()
        #expect(rig.failure == PlanFailure(
            step: 0, sentence: "The wrap was sent, but the app did not see Base include it.",
            money: "The wrap may have gone through, and your 0.01 ETH may have moved. Look at Activity on the Wallet tab before you try again."))
        #expect(rig.hold.marker?.nonce == 7)
        #expect(rig.runner.outcomeUnknown)
    }

    @Test func aReceiptForSomeOtherTransactionIsNotAnOutcome() async {
        let rig = Rig(Hand.wrap)
        rig.receipts.box.answers = [.otherHash]
        await rig.runner.sign()
        #expect(rig.failure?.sentence == "The wrap was sent, but the app could not confirm what happened to it.")
        #expect(rig.hold.marker?.nonce == 7)
        #expect(rig.kept.isEmpty)
    }

    @Test func aWalletThatRefusesBeforeAnythingLeavesThePhoneIsASeenOutcome() async {
        let rig = Rig()
        rig.signer.answers = [.refused]
        await rig.runner.sign()
        #expect(rig.failure == PlanFailure(step: 0, sentence: "Your wallet did not send the approval.", money: "Nothing was sent."))
        #expect(rig.hold.marker == nil)
        #expect(!rig.runner.outcomeUnknown)
    }

    // MARK: One run at a time

    @Test func aSecondSignWhileOneIsRunningDoesNothing() async {
        let rig = Rig()
        let gate = RunGate()
        rig.signer.gate = gate
        let run = Task { await rig.runner.sign() }
        await rig.until { rig.signer.asked.count == 1 }
        #expect(rig.runner.isBusy)
        #expect(WalletTraffic.isBusy)

        #expect(!rig.runner.claim())
        await rig.runner.sign()
        await rig.runner.run()
        #expect(rig.auth.box.reasons.count == 1)
        #expect(rig.signer.asked.count == 1)

        await gate.release()
        await run.value
        #expect(rig.receipt?.hashes.count == 2)
        #expect(rig.signer.asked.count == 2)
        #expect(rig.auth.box.reasons.count == 1)
        #expect(!rig.runner.isBusy)
    }

    @Test func aFinishedPlanIsNeverRunAgain() async {
        let rig = Rig()
        await rig.runner.sign()
        await rig.runner.sign()
        rig.runner.phase = .ready                      // a phase written from outside
        await rig.runner.sign()
        rig.runner.phase = .failed(PlanFailure(step: 0, sentence: "", money: "", canRetry: true))
        await rig.runner.sign()
        #expect(rig.signer.asked.count == 2)
        #expect(rig.kept.count == 1)
        #expect(rig.auth.box.reasons.count == 1)
    }

    @Test func busyFromTheInstantTheButtonIsHeld() async {
        let rig = Rig()
        #expect(!rig.runner.isBusy)
        #expect(rig.runner.claim())
        #expect(rig.runner.isBusy)
        #expect(rig.runner.phase == .ready)
        await rig.runner.run()
        #expect(!rig.runner.isBusy)
        #expect(rig.receipt != nil)
        // `run()` without a claim does nothing.
        let other = Rig()
        await other.runner.run()
        #expect(other.runner.phase == .ready)
        #expect(other.auth.box.reasons.isEmpty)
    }

    // MARK: The sentences

    @Test func theMoneySentenceSaysLessWhenTheApprovalDoesNotMatchTheStepAfterIt() {
        // An approval for another amount than the deposit takes: nothing is guessed.
        let odd = Plan(wish: Hand.lendWish, wallet: Hand.wallet, steps: [Hand.approval(atoms: 60_000_000), Hand.deposit(id: 1)],
                       line: "Lend 50 USDC on Morpho", leaves: Hand.fifty, arrives: Hand.fiftyInMorpho)
        #expect(PlanRunWords.stopped(odd, landed: 1) == "The approval went through and nothing else was sent.")
        // An approval to another spender than the deposit's contract: the same.
        let other = Plan(wish: Hand.lendWish, wallet: Hand.wallet, steps: [Hand.approval(spender: Hand.weth), Hand.deposit(id: 1)],
                         line: "Lend 50 USDC on Morpho", leaves: Hand.fifty, arrives: Hand.fiftyInMorpho)
        #expect(PlanRunWords.allowance(of: other.steps[0], in: other) == nil)
        #expect(PlanRunWords.allowance(of: Hand.lend.steps[0], in: Hand.lend)?.amount == "50 USDC")
        // A deposit is not an approval.
        #expect(PlanRunWords.allowance(of: Hand.lend.steps[1], in: Hand.lend) == nil)
    }

    @Test func nothingLandedIsNothingSent() {
        #expect(PlanRunWords.stopped(Hand.lend, landed: 0) == "Nothing was sent.")
        #expect(PlanRunWords.stopped(Hand.wrap, landed: 0) == "Nothing was sent.")
    }

    @Test func aMoneyStepThatLandedSaysWhatTheWalletHasNow() {
        #expect(PlanRunWords.stopped(Hand.wrap, landed: 1) == "The first step went through and nothing else was sent. You now have 0.01 WETH.")
    }

    @Test func noSentenceHasJargonOrHexInIt() {
        var sentences: [String] = [PlanRunWords.nothingSent, PlanRunWords.whereToLook, PlanRunWords.nothingToSign,
                                   PlanRunWords.otherWallet, PlanRunWords.notChecked]
        let kinds: [PlanReading.Kind] = [.approve, .supply, .withdraw, .wrap, .unwrap]
        for kind in kinds {
            sentences += [PlanRunWords.expired(kind), PlanRunWords.away(kind), PlanRunWords.notSent(kind), PlanRunWords.lost(kind),
                          PlanRunWords.unconfirmed(kind), PlanRunWords.notSeen(kind), PlanRunWords.rejected(kind)]
        }
        for plan in [Hand.lend, Hand.lendOnly, Hand.wrap, Hand.withdraw] {
            for landed in 0...plan.steps.count {
                sentences.append(PlanRunWords.stopped(plan, landed: landed))
                for step in plan.steps.indices where step >= landed {
                    sentences += [PlanRunWords.rejected(plan, landed: landed, step: step),
                                  PlanRunWords.unseen(plan, landed: landed, step: step, sent: true),
                                  PlanRunWords.unseen(plan, landed: landed, step: step, sent: false)]
                }
            }
        }
        for sentence in sentences {
            let lower = sentence.lowercased()
            #expect(!lower.contains("nonce"), "\(sentence)")
            #expect(!lower.contains("0x"), "\(sentence)")
            #expect(!lower.contains("revert"), "\(sentence)")
            #expect(!lower.contains("calldata"), "\(sentence)")
            #expect(!sentence.contains("\u{2014}"), "\(sentence)")
            #expect(sentence.hasSuffix("."), "\(sentence)")
        }
        // An outcome nobody saw never reads as "nothing was sent".
        for plan in [Hand.lend, Hand.wrap, Hand.withdraw] {
            for step in plan.steps.indices {
                #expect(!PlanRunWords.unseen(plan, landed: step, step: step, sent: false).contains("Nothing was sent"))
                #expect(!PlanRunWords.unseen(plan, landed: step, step: step, sent: true).contains("nothing else was sent"))
            }
        }
    }
}

// MARK: - Through the real door, with plans the real recipes built

/// A runner behind the REAL door (`SendGuard.confirm`, `SendGuard.issue`), with
/// `MockSigner`, which applies the real floor (`SendFloor.check`) to every permit: a send
/// only gets through with a permit `SendGuard` made for exactly that transaction.
@MainActor
private final class RealRig {
    let plan: Plan
    /// `uptime` is used as an offset on the phone's own monotonic clock: the real door
    /// stamps a confirmation with the real one.
    let clock = RunClock()
    let signer = MockSigner(address: Hand.wallet)
    let auth = RunAuth()
    let nonces = RunNonces()
    let receipts = RunReceipts()
    let hold = MemorySendHoldStore()
    let presence = RunPresence()
    let door: WatchedDoor
    var kept: [PlanReceipt] = []
    private(set) var runner: PlanRunner!

    init(_ plan: Plan, holder: PlanHolder = .real(Hand.wallet)) {
        self.plan = plan
        door = WatchedDoor(holder: holder)
        clock.uptime = 0
        receipts.box.hold = hold
        receipts.box.clock = clock
        let clock = clock
        runner = PlanRunner(plan: plan, signer: signer, authenticator: auth, nonces: nonces, receipts: receipts,
                            hold: hold, presence: presence, record: { [weak self] in self?.kept.append($0) },
                            door: door, uptime: { ProcessInfo.processInfo.systemUptime + clock.uptime }, now: { clock.date })
    }

    var failure: PlanFailure? {
        if case .failed(let failure) = runner.phase { return failure }
        return nil
    }

    var receipt: PlanReceipt? {
        if case .done(let receipt) = runner.phase { return receipt }
        return nil
    }
}

/// The real door, with the pass it handed back kept so a test can ask the door about it,
/// and told whose wallet the phone holds (`SendGuard.confirm(_:authenticator:holder:)`, the
/// door's own overload for tests), so no test rests on how the test host was launched.
private struct WatchedDoor: PlanDoor {
    final class Box: @unchecked Sendable { var pass: PlanPass? }
    let box = Box()
    var holder: PlanHolder = .real(Hand.wallet)
    private let real = SendGuardDoor()

    func confirm(_ plan: Plan, authenticator: DeviceAuthenticator) async throws -> PlanPass {
        let holder = holder
        let pass = PlanPass(confirmation: try await SendGuard.confirm(plan, authenticator: authenticator, holder: { holder }))
        box.pass = pass
        return pass
    }

    func permit(forStep index: Int, of plan: Plan, pass: PlanPass, uptime: TimeInterval) throws -> PlanStepPermit {
        try real.permit(forStep: index, of: plan, pass: pass, uptime: uptime)
    }

    func end(_ pass: PlanPass) { real.end(pass) }
}

private enum Real {
    /// "Lend 50 USDC on Morpho", as the recipe builds it for a wallet that has allowed
    /// Morpho `allowance` atoms of USDC so far.
    static func lend(allowance: Decimal = 0) throws -> Plan {
        var facts = PlanFacts()
        facts.eth = 4_213_000_000_000_000
        facts.balances["USDC"] = 120_000_000
        facts.allowances[PlanFacts.allowanceKey(token: "USDC", spender: MorphoPins.singleton)] = allowance
        return try MorphoRecipe().plan(for: PlanWords.wish(.supply, app: MorphoPins.app, token: "USDC", amount: .exact("50")),
                                       wallet: Hand.wallet, facts: facts)
    }

    /// "Withdraw 20 USDC from Morpho", or all of it (a step whose bytes carry shares, so
    /// its reading says "all your USDC" and no amount).
    static func withdraw(all: Bool = false) throws -> Plan {
        let market = MorphoPins.usdc
        var facts = PlanFacts()
        facts.eth = 4_213_000_000_000_000
        facts.balances[market.token] = 0
        facts.allowances[PlanFacts.allowanceKey(token: market.token, spender: MorphoPins.singleton)] = 0
        facts.positions[PlanFacts.positionKey(app: MorphoPins.app, market: nil, token: market.token)] = 50_250_000
        facts.positions[PlanFacts.positionKey(app: MorphoPins.app, market: market.id, token: market.token)] = 50_250_000
        facts.positions[MorphoRecipe.sharesKey(market)] = 48_000_000_000_000
        facts.positions[MorphoRecipe.liquidityKey(market)] = 100_000_000_000
        return try MorphoRecipe().plan(for: PlanWords.wish(.withdraw, app: MorphoPins.app, token: "USDC", amount: all ? .all : .exact("20")),
                                       wallet: Hand.wallet, facts: facts)
    }

    static func wrap() throws -> Plan {
        var facts = PlanFacts()
        facts.eth = 40_000_000_000_000_000
        facts.balances["WETH"] = 0
        return try WrapRecipe().plan(for: PlanWords.wish(.wrap, app: PlanWish.wrapped, token: "ETH", amount: .exact("0.01")),
                                     wallet: Hand.wallet, facts: facts)
    }
}

extension PlanRunnerTests {
    @Test func aRealWithdrawIsOneSendBehindTheRealDoor() async throws {
        let rig = RealRig(try Real.withdraw())
        #expect(rig.plan.steps.map(\.reading.kind) == [.withdraw])
        await rig.runner.sign()
        #expect(rig.signer.sent == rig.plan.steps.map(\.tx))
        #expect(rig.auth.box.reasons == ["Withdraw 20 USDC from Morpho"])
        #expect(rig.receipt?.line == "Withdraw 20 USDC from Morpho")
        #expect(rig.receipt?.hashes.count == 1)
        #expect(rig.kept.count == 1)
        #expect(rig.hold.marker == nil)
    }

    @Test func aRealWithdrawRejectedOrUnseenSaysWhereTheMoneyIs() async throws {
        let rejected = RealRig(try Real.withdraw())
        rejected.receipts.box.answers = [.rejected]
        await rejected.runner.sign()
        #expect(rejected.failure == PlanFailure(step: 0, sentence: "The network rejected the withdrawal.",
                                                money: "Your 20 USDC in Morpho has not moved; only the network fee was spent."))

        let unseen = RealRig(try Real.withdraw())
        unseen.receipts.box.answers = [.unconfirmed]
        await unseen.runner.sign()
        #expect(unseen.failure?.money == "The withdrawal may have gone through, and your 20 USDC in Morpho may have moved. Look at Activity on the Wallet tab before you try again.")
    }

    /// A withdraw of everything carries shares, not an amount: its reading says "all your
    /// USDC", and a sentence made from it must not say "your" twice or name an amount the
    /// phone did not read out of the bytes.
    @Test func aRealWithdrawOfEverythingSaysAllYourAndNoAmount() async throws {
        let plan = try Real.withdraw(all: true)
        #expect(plan.steps[0].reading.leaves?.line == "all your USDC in Morpho")

        let done = RealRig(plan)
        await done.runner.sign()
        #expect(done.signer.sent == plan.steps.map(\.tx))
        #expect(done.receipt?.hashes.count == 1)

        let rejected = RealRig(plan)
        rejected.receipts.box.answers = [.rejected]
        await rejected.runner.sign()
        #expect(rejected.failure == PlanFailure(step: 0, sentence: "The network rejected the withdrawal.",
                                                money: "All your USDC in Morpho has not moved; only the network fee was spent."))

        // The wallet's answer lost: the sentence the runner would say.
        #expect(PlanRunWords.unseen(plan, landed: 0, step: 0, sent: false)
            == "The withdrawal may still go through, and all your USDC in Morpho may move. Look at Activity on the Wallet tab before you try again.")

        let unseen = RealRig(plan)
        unseen.receipts.box.answers = [.unconfirmed]
        await unseen.runner.sign()
        #expect(unseen.failure?.money == "The withdrawal may have gone through, and all your USDC in Morpho may have moved. Look at Activity on the Wallet tab before you try again.")

        // Said about a step that landed (no plan today has a step after it): no amount.
        #expect(PlanRunWords.stopped(plan, landed: 1) == "The first step went through and nothing else was sent.")
    }

    @Test func aRealWrapIsOneSend() async throws {
        let rig = RealRig(try Real.wrap())
        #expect(rig.plan.steps.map(\.reading.kind) == [.wrap])
        await rig.runner.sign()
        #expect(rig.signer.sent == rig.plan.steps.map(\.tx))
        #expect(rig.signer.sentNonces == [7])
        #expect(rig.receipt?.hashes.count == 1)
        #expect(rig.receipt?.words == "Wrap 0.01 ETH")
        #expect(rig.auth.box.reasons == ["Wrap 0.01 ETH"])
        #expect(rig.hold.marker == nil)
    }

    @Test func aRealWrapRejectedByTheNetworkSaysTheEthIsStillThere() async throws {
        let rig = RealRig(try Real.wrap())
        rig.receipts.box.answers = [.rejected]
        await rig.runner.sign()
        #expect(rig.failure == PlanFailure(step: 0, sentence: "The network rejected the wrap.",
                                           money: "Your 0.01 ETH is still in your wallet; only the network fee was spent."))
    }

    @Test func theRealDoorIsNotAskedForStepTwoOnceTheAppHasLeftTheScreen() async throws {
        let rig = RealRig(try Real.lend())
        let gate = RunGate()
        rig.receipts.box.gate = gate
        let run = Task { await rig.runner.sign() }
        for _ in 0..<4_000 where rig.receipts.box.asked.isEmpty { try? await Task.sleep(for: .milliseconds(1)) }
        rig.presence.away = true
        await gate.release()
        await run.value
        #expect(rig.signer.sent == [rig.plan.steps[0].tx])
        #expect(rig.failure?.sentence == "The app left the screen before the deposit could be sent, so it stopped.")
        #expect(rig.failure?.money == "The approval went through and nothing else was sent. It lets Morpho on Base take 50 USDC and no more.")
        #expect(rig.failure?.canRetry == true)
    }

    #if DEBUG
    @Test func aStoppedRunEndsItsConfirmationAtTheRealDoor() async throws {
        let rig = RealRig(try Real.lend())
        let gate = RunGate()
        rig.receipts.box.gate = gate
        let run = Task { await rig.runner.sign() }
        for _ in 0..<4_000 where rig.receipts.box.asked.isEmpty { try? await Task.sleep(for: .milliseconds(1)) }
        // Step one is with Base: the confirmation is live, with step two still to come.
        let pass = try #require(rig.door.box.pass)
        let confirmation = try #require(pass.confirmation)
        #expect(SendGuard.isOpen(confirmation))
        rig.presence.away = true
        await gate.release()
        await run.value

        // The run stopped before step two. The confirmation is closed: nothing can ask the
        // door for that step now, with all of its three minutes left.
        #expect(rig.failure?.step == 1)
        #expect(!SendGuard.isOpen(confirmation))
        #expect(throws: PlanGuardError.refused(SendGuard.planOrder)) {
            try SendGuardDoor().permit(forStep: 1, of: rig.plan, pass: pass, uptime: ProcessInfo.processInfo.systemUptime)
        }
        #expect(rig.signer.sent.count == 1)
    }

    @Test func anUnseenOutcomeEndsTheConfirmationToo() async throws {
        let rig = RealRig(try Real.lend())
        rig.receipts.box.answers = [.unconfirmed]
        await rig.runner.sign()
        let confirmation = try #require(rig.door.box.pass?.confirmation)
        #expect(rig.runner.outcomeUnknown)
        #expect(!SendGuard.isOpen(confirmation))
    }
    #endif

    @Test func aRealLendIsOneFaceIDAndTwoSendsBehindTheRealDoor() async throws {
        let rig = RealRig(try Real.lend())
        #expect(rig.plan.steps.map(\.reading.kind) == [.approve, .supply])
        await rig.runner.sign()

        #expect(rig.auth.box.reasons == ["Lend 50 USDC on Morpho"])
        // `MockSigner` took both: each came with a permit for exactly that transaction.
        #expect(rig.signer.sent == rig.plan.steps.map(\.tx))
        #expect(rig.signer.sentNonces == [7, 8])
        #expect(rig.receipt?.hashes.count == 2)
        #expect(rig.receipt?.words == "Lend 50 USDC on Morpho")
        #expect(rig.receipt?.app == "morpho")
        #expect(rig.kept.count == 1)
        #expect(rig.hold.marker == nil)
    }

    @Test func theRealDoorLetsTheConfirmationRunOutAndThePlanMadeAgainIsOneStep() async throws {
        let rig = RealRig(try Real.lend())
        // Base takes longer over the approval than one confirmation lasts.
        rig.receipts.box.slow = [0: PlanConfirmation.lifetime + 1]
        await rig.runner.sign()
        #expect(rig.failure == PlanFailure(
            step: 1, sentence: "Your confirmation ran out before the deposit could be sent.",
            money: "The approval went through and nothing else was sent. It lets Morpho on Base take 50 USDC and no more.",
            hashes: rig.runner.hashes, canRetry: true))
        #expect(rig.runner.hashes.count == 1)
        #expect(rig.signer.sent == [rig.plan.steps[0].tx])
        #expect(rig.hold.marker == nil)
        #expect(rig.runner.needsNewPlan)
        await rig.runner.sign()
        #expect(rig.signer.sent.count == 1)

        // The card makes the plan again. The chain allows the 50 USDC now, so the recipe
        // leaves the approval out and the second run is the one step that is left.
        let again = RealRig(try Real.lend(allowance: 50_000_000))
        #expect(again.plan.steps.map(\.reading.kind) == [.supply])
        await again.runner.sign()
        #expect(again.signer.sent == [again.plan.steps[0].tx])
        #expect(again.receipt?.hashes.count == 1)
    }

    @Test func theRealSentencesAfterARevertAndALostAnswer() async throws {
        let reverted = RealRig(try Real.lend())
        reverted.receipts.box.answers = [.ok, .rejected]
        await reverted.runner.sign()
        #expect(reverted.failure?.sentence == "The network rejected the deposit.")
        #expect(reverted.failure?.money == "The approval went through; the deposit did not. Your 50 USDC is still in your wallet; only the network fee was spent. The approval lets Morpho on Base take 50 USDC and no more.")
        #expect(reverted.hold.marker == nil)

        let unseen = RealRig(try Real.lend())
        unseen.receipts.box.answers = [.ok, .unconfirmed]
        await unseen.runner.sign()
        #expect(unseen.failure?.money == "The approval went through. The deposit may have gone through, and your 50 USDC may have moved. Look at Activity on the Wallet tab before you try again.")
        #expect(unseen.hold.marker?.nonce == 8)
    }

    @Test func theRealDoorRefusesAPlanForAWalletThePhoneDoesNotHold() async throws {
        // Another wallet is logged in.
        let other = RealRig(try Real.lend(), holder: .real("0x1111111111111111111111111111111111111111"))
        await other.runner.sign()
        #expect(other.failure == PlanFailure(step: 0, sentence: SendGuard.planWallet.sentence, money: "Nothing was sent."))
        #expect(other.auth.box.reasons.isEmpty)
        #expect(other.signer.sent.isEmpty)
        // Nobody is logged in.
        let nobody = RealRig(try Real.lend(), holder: .real(nil))
        await nobody.runner.sign()
        #expect(nobody.failure == PlanFailure(step: 0, sentence: PlanRefusal.noWallet.sentence, money: "Nothing was sent."))
        #expect(nobody.signer.sent.isEmpty)
    }

    @Test func aPlanNoRecipeReadsBackNeverReachesFaceIDOrTheWallet() async {
        // Made by hand: the bytes are not what any recipe builds.
        let rig = RealRig(Hand.lend)
        await rig.runner.sign()
        #expect(rig.failure == PlanFailure(step: 0, sentence: SendGuard.planUnread.sentence, money: "Nothing was sent."))
        #expect(rig.auth.box.reasons.isEmpty)
        #expect(rig.signer.sent.isEmpty)
        #expect(rig.hold.marker == nil)
    }

    @Test func aDoorOfOnesOwnCannotMakeARealSignerSend() async throws {
        // The test's door says yes to everything and has no permit to give. `MockSigner`
        // applies the real floor, as `BackendSigner` does: nothing is sent.
        let plan = try Real.lend()
        let clock = RunClock()
        let signer = MockSigner(address: Hand.wallet)
        let hold = MemorySendHoldStore()
        let runner = PlanRunner(plan: plan, signer: signer, authenticator: RunAuth(), nonces: RunNonces(), receipts: RunReceipts(),
                                hold: hold, presence: RunPresence(), record: { _ in }, door: RunDoor(clock: clock), uptime: { clock.uptime })
        await runner.sign()
        #expect(runner.phase == .failed(PlanFailure(step: 0, sentence: "Your wallet did not send the approval.", money: "Nothing was sent.")))
        #expect(signer.sent.isEmpty)
        #expect(hold.marker == nil)
    }

    #if DEBUG
    // MARK: The stand-in's scripted run (Debug only)

    /// The script's parts with the receipt kept here and not in the phone's ledger.
    private func demo(_ script: PlanRunDemo.Script, _ plan: Plan) -> (PlanRunner, () -> [PlanReceipt]) {
        final class Kept { var receipts: [PlanReceipt] = [] }
        let kept = Kept()
        var parts = PlanRunDemo.parts(script, for: plan)
        parts.record = { kept.receipts.append($0) }
        parts.presence = RunPresence()
        // The real door, told the phone is on a stand-in (which is when these parts are made).
        parts.door = WatchedDoor(holder: .standIn)
        return (PlanRunner(plan: plan, parts: parts), { kept.receipts })
    }

    @Test func theStandInsRunFinishesThroughTheRealDoor() async throws {
        let plan = try Real.lend()
        let (runner, kept) = demo(.ok, plan)
        #expect(runner.isDemo)
        await runner.sign()
        guard case .done(let receipt) = runner.phase else { Issue.record("not done: \(runner.phase)"); return }
        // One made-up hash per step, each its own, each shaped like a hash.
        #expect(receipt.hashes.count == 2)
        #expect(Set(receipt.hashes).count == 2)
        #expect(receipt.hashes.allSatisfy(EvmRPC.isHash))
        #expect(kept() == [receipt])
    }

    @Test func theStandInsSlowRunIsTheSameRunOnlySlower() async throws {
        let (runner, kept) = demo(.slow, try Real.wrap())
        let start = Date()
        await runner.sign()
        guard case .done(let receipt) = runner.phase else { Issue.record("not done: \(runner.phase)"); return }
        #expect(receipt.hashes.count == 1)
        #expect(kept() == [receipt])
        #expect(Date().timeIntervalSince(start) > 3)
    }

    @Test func theStandInsRevertStopsOnTheLastStep() async throws {
        let (runner, kept) = demo(.revert, try Real.lend())
        await runner.sign()
        guard case .failed(let failure) = runner.phase else { Issue.record("not failed: \(runner.phase)"); return }
        #expect(failure.step == 1)
        #expect(failure.sentence == "The network rejected the deposit.")
        #expect(failure.hashes.count == 1)
        #expect(kept().isEmpty)
    }

    @Test func theStandInsLostAnswerIsTerminal() async throws {
        let (runner, _) = demo(.lost, try Real.lend())
        await runner.sign()
        guard case .failed(let failure) = runner.phase else { Issue.record("not failed: \(runner.phase)"); return }
        #expect(failure.step == 1)
        #expect(failure.sentence == "We could not confirm whether your deposit was sent.")
        #expect(failure.hashes.count == 1)
        #expect(!failure.canRetry)
        #expect(runner.outcomeUnknown)
    }

    @Test func theStandInsConfirmationRunsOutBetweenSteps() async throws {
        let (runner, _) = demo(.expired, try Real.lend())
        await runner.sign()
        guard case .failed(let failure) = runner.phase else { Issue.record("not failed: \(runner.phase)"); return }
        #expect(failure.step == 1)
        #expect(failure.canRetry)
        #expect(failure.money == "The approval went through and nothing else was sent. It lets Morpho on Base take 50 USDC and no more.")
        #expect(runner.needsNewPlan)
    }
    #endif
}
