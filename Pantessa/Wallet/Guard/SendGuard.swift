import Foundation
import LocalAuthentication

// Lane wallet-core (2026-11-30): the seal on `WalletSigner.send`.
//
// A `SendPermit` is the only thing `send` accepts, and its initializer is
// `fileprivate` to THIS file. The one function that can make one is `SendGuard.issue`.
//
// Lane trade (2026-11-30): `issue` runs the verifier (`TradeGuard`: pinned
// allow-list, calldata reading, freshness, intent binding), then device
// authentication, and only then returns a permit for exactly that transaction.
// There is no debug bypass of authentication anywhere in this file.
//
// Wallet tab (2026-12-01): a second door, `issue(forTransfer:)`, for a plain send of
// ETH or USDC on Base (Debug builds only). Same order: the verifier (`TransferGuard`,
// which builds the transaction and reads it back), device authentication, then a permit
// for exactly that transaction. These two functions are the only ways to get one.

/// Proof that the verifier passed this exact transaction. Cannot be made outside this file.
struct SendPermit: Equatable, Sendable {
    let tx: EvmTx
    /// fix-ios #6: single use, short lived. `SendFloor` consumes `id` on the first send
    /// (even one that then fails) and refuses a permit older than `lifetime`.
    let id: UUID
    /// `ProcessInfo.systemUptime` at issue: monotonic, so a clock change cannot extend it.
    let issuedUptime: TimeInterval
    static let lifetime: TimeInterval = 60

    fileprivate init(tx: EvmTx) {
        self.tx = tx
        self.id = UUID()
        self.issuedUptime = ProcessInfo.processInfo.systemUptime
    }
}

/// The permits already used. Process-wide, behind a lock.
enum PermitLedger {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var used: Set<UUID> = []

    /// True the first time for an id, false ever after.
    static func consume(_ id: UUID) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return used.insert(id).inserted
    }
}

enum SendGuardError: Error, Equatable {
    /// The verifier refused the step.
    case refused(GuardRefusal)
    /// Face ID / passcode did not pass, or the device cannot ask for it.
    case notAuthenticated(DeviceAuthProblem)
}

enum DeviceAuthProblem: Error, Equatable, Sendable {
    /// No passcode on this device, or a simulator: the app refuses rather than skipping.
    case unavailable
    case cancelled
    case failed

    var sentence: String {
        switch self {
        case .unavailable: return "This iPhone cannot confirm it is you (no passcode set), so the app will not sign."
        case .cancelled: return "You closed the confirmation."
        case .failed: return "Face ID or the passcode did not match."
        }
    }
}

/// Device authentication, behind a protocol so tests can inject a fake.
protocol DeviceAuthenticator: Sendable {
    func authenticate(reason: String) async throws
}

/// The real one: `LocalAuthentication`, `.deviceOwnerAuthentication` (Face ID or passcode).
struct LocalDeviceAuthenticator: DeviceAuthenticator {
    func authenticate(reason: String) async throws {
        #if targetEnvironment(simulator)
        // A simulator has no owner to confirm. Refuse; never skip.
        throw DeviceAuthProblem.unavailable
        #else
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            throw DeviceAuthProblem.unavailable
        }
        do {
            let ok = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            guard ok else { throw DeviceAuthProblem.failed }
        } catch let la as LAError {
            switch la.code {
            case .userCancel, .appCancel, .systemCancel, .userFallback: throw DeviceAuthProblem.cancelled
            case .passcodeNotSet, .biometryNotAvailable, .biometryNotEnrolled: throw DeviceAuthProblem.unavailable
            default: throw DeviceAuthProblem.failed
            }
        }
        #endif
    }
}

enum SendGuard {
    /// What the system sheet says.
    static let reason = "Sign this trade"

    /// The single way to get a `SendPermit`: verify, authenticate, verify again
    /// (Face ID can sit open past a deadline), then a permit bound to exactly this
    /// step's transaction. The executor asks for a new permit for every send, and
    /// `send` refuses a permit issued for any other transaction.
    static func issue(
        for step: SwapStep,
        in build: SwapBuild,
        verifier: TradeGuard,
        authenticator: DeviceAuthenticator
    ) async throws -> (permit: SendPermit, reading: StepReading) {
        let reading = try check(step, build, verifier)
        do {
            try await authenticator.authenticate(reason: reason)
        } catch let problem as DeviceAuthProblem {
            throw SendGuardError.notAuthenticated(problem)
        } catch {
            throw SendGuardError.notAuthenticated(.failed)
        }
        let again = try check(step, build, verifier)
        guard again.tx == reading.tx else { throw SendGuardError.refused(.malformed) }
        // fix-ios #2: the permit carries the transaction the guard rebuilt from its own
        // parse, not the server's text. The executor sends `permit.tx`.
        return (SendPermit(tx: reading.tx), reading)
    }

    private static func check(_ step: SwapStep, _ build: SwapBuild, _ verifier: TradeGuard) throws -> StepReading {
        do {
            return try verifier.verify(step: step, in: build)
        } catch let refusal as GuardRefusal {
            throw SendGuardError.refused(refusal)
        }
    }
}

// MARK: - A plain send (wallet tab)

extension SendGuard {
    /// What the system sheet says for a send: the amount and where it goes.
    static func reason(for reading: TransferReading) -> String { reading.line }

    /// The single way to get a `SendPermit` for a send: verify (the guard builds the
    /// transaction and reads it back), authenticate, then a permit bound to exactly
    /// that transaction. Nothing in a send changes with time, so there is no second
    /// verify after Face ID as there is for a swap.
    static func issue(
        forTransfer intent: TransferIntent,
        verifier: TransferGuard,
        balances: TransferBalances,
        authenticator: DeviceAuthenticator
    ) async throws -> (permit: SendPermit, reading: TransferReading) {
        let reading: TransferReading
        do {
            reading = try verifier.verify(intent, balances: balances)
        } catch let refusal as TransferRefusal {
            throw TransferGuardError.refused(refusal)
        }
        do {
            try await authenticator.authenticate(reason: reason(for: reading))
        } catch let problem as DeviceAuthProblem {
            throw TransferGuardError.notAuthenticated(problem)
        } catch {
            throw TransferGuardError.notAuthenticated(.failed)
        }
        return (SendPermit(tx: reading.tx), reading)
    }
}

enum TransferGuardError: Error, Equatable {
    /// The verifier refused the send.
    case refused(TransferRefusal)
    /// Face ID / passcode did not pass, or the device cannot ask for it.
    case notAuthenticated(DeviceAuthProblem)
}

// MARK: - A plan (squad ios-plan, 2026-12-15)

/// Proof that the person confirmed ONE plan, on this phone, a moment ago. Cannot be made
/// outside this file. It is bound to every byte of every step (`Plan.digest`).
struct PlanConfirmation: Equatable, Sendable {
    let digest: String
    /// `ProcessInfo.systemUptime` when Face ID passed: monotonic.
    let issuedUptime: TimeInterval
    fileprivate let id: UUID
    /// How long one confirmation lasts: long enough for an approval and the step after it
    /// to be included on Base, short enough that a phone put down is not still confirmed.
    static let lifetime: TimeInterval = 180

    fileprivate init(digest: String) {
        self.digest = digest
        self.id = UUID()
        self.issuedUptime = ProcessInfo.processInfo.systemUptime
    }
}

enum PlanGuardError: Error, Equatable {
    /// The door refused the plan or the step.
    case refused(PlanRefusal)
    /// Face ID / passcode did not pass, or the device cannot ask for it.
    case notAuthenticated(DeviceAuthProblem)
}

/// Which step of a confirmed plan is next. Process-wide, behind a lock: every step is
/// issued once, in order, and never again.
private enum PlanStepLedger {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var next: [UUID: Int] = [:]

    static func take(_ id: UUID, step: Int) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard next[id, default: 0] == step else { return false }
        next[id] = step + 1
        return true
    }
}

extension SendGuard {
    static let planChanged = PlanRefusal(code: "plan-changed", sentence: "This plan changed after you confirmed it, so the app will not sign it. Start it again.")
    static let planExpired = PlanRefusal(code: "plan-expired", sentence: "The confirmation ran out before this step. Nothing more was sent. Start it again.")
    static let planOrder = PlanRefusal(code: "plan-order", sentence: "This step was already signed, or is out of order, so the app will not sign it.")
    static let planUnread = PlanRefusal(code: "plan-unread", sentence: "The app could not read a step of this plan back as what you were shown, so it will not sign it.")

    /// Every step of the plan, read again by the registry's own recipes: the transaction
    /// must read back as exactly the reading the card shows, on Base, for this wallet.
    private static func verify(_ plan: Plan) throws {
        guard !plan.steps.isEmpty, StrictASCII.address(plan.wallet) == plan.wallet else { throw PlanGuardError.refused(planUnread) }
        for (index, step) in plan.steps.enumerated() {
            guard step.id == index, step.tx.chainId == WalletChain.base,
                  let reading = PlanRecipes.reading(of: step.tx, wallet: plan.wallet), reading == step.reading
            else { throw PlanGuardError.refused(planUnread) }
        }
    }

    /// One confirmation for a whole plan: verify every step, authenticate once (the sheet
    /// says the plan's own line), verify again. The third way to a `SendPermit` starts here.
    static func confirm(_ plan: Plan, authenticator: DeviceAuthenticator) async throws -> PlanConfirmation {
        try verify(plan)
        let digest = plan.digest
        do {
            try await authenticator.authenticate(reason: plan.line)
        } catch let problem as DeviceAuthProblem {
            throw PlanGuardError.notAuthenticated(problem)
        } catch {
            throw PlanGuardError.notAuthenticated(.failed)
        }
        try verify(plan)
        guard plan.digest == digest else { throw PlanGuardError.refused(planChanged) }
        return PlanConfirmation(digest: digest)
    }

    /// A permit for step `index` of the confirmed plan, and only that: the plan is the one
    /// that was confirmed, the confirmation is fresh, the steps go in order and once each,
    /// and the step reads back again as what was shown.
    static func issue(
        forStep index: Int,
        of plan: Plan,
        confirmation: PlanConfirmation,
        uptime: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) throws -> SendPermit {
        guard confirmation.digest == plan.digest else { throw PlanGuardError.refused(planChanged) }
        let age = uptime - confirmation.issuedUptime
        guard age >= 0, age <= PlanConfirmation.lifetime else { throw PlanGuardError.refused(planExpired) }
        guard plan.steps.indices.contains(index) else { throw PlanGuardError.refused(planOrder) }
        try verify(plan)
        guard PlanStepLedger.take(confirmation.id, step: index) else { throw PlanGuardError.refused(planOrder) }
        return SendPermit(tx: plan.steps[index].tx)
    }
}
