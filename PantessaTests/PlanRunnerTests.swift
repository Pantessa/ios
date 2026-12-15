import Foundation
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
                            hold: hold, record: { [weak self] in self?.kept.append($0) }, door: door,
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
                                hold: rig.hold, record: { _ in }, door: rig.door)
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
            sentences += [PlanRunWords.expired(kind), PlanRunWords.notSent(kind), PlanRunWords.lost(kind),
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
