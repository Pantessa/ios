import Foundation

// Squad ios-plan (2026-12-15), lane run.
//
// The door, as the runner sees it. There is ONE real door: `SendGuard` (the "A plan"
// section of `Wallet/Guard/SendGuard.swift`), and `SendGuardDoor` below is nothing but a
// call into it. The protocol exists so the runner's state machine can be tested without
// a recipe: a test's door decides yes or no, and that is all it can do.
//
// It cannot open anything. A `SendPermit` and a `PlanConfirmation` can only be made inside
// `SendGuard.swift` (their initialisers are `fileprivate`), so a door that is not the real
// one has no permit to hand back, and every real signer refuses a send without a permit
// for exactly that transaction (`SendFloor.check`). A door of one's own can only say no,
// or say yes to a signer that signs nothing.

/// One confirmed plan, as a door hands it back. From the real door it carries the
/// confirmation only `SendGuard` can make.
struct PlanPass: Sendable {
    let confirmation: PlanConfirmation?
}

/// One step, let through. `permit` is nil only from a door that is not the real one.
struct PlanStepPermit: Sendable {
    let tx: EvmTx
    let permit: SendPermit?
}

protocol PlanDoor: Sendable {
    /// One confirmation for the whole plan. Throws `PlanGuardError`.
    func confirm(_ plan: Plan, authenticator: DeviceAuthenticator) async throws -> PlanPass
    /// Step `index` of the confirmed plan, and only that. Throws `PlanGuardError`.
    func permit(forStep index: Int, of plan: Plan, pass: PlanPass, uptime: TimeInterval) throws -> PlanStepPermit
    /// The run this pass was for is over (done, failed or stopped): nothing more is to be
    /// let through on it. The runner says so once, on every way out after `confirm`.
    func end(_ pass: PlanPass)
}

/// The real door. Every plan the app runs goes through this one.
struct SendGuardDoor: PlanDoor {
    func confirm(_ plan: Plan, authenticator: DeviceAuthenticator) async throws -> PlanPass {
        PlanPass(confirmation: try await SendGuard.confirm(plan, authenticator: authenticator))
    }

    func permit(forStep index: Int, of plan: Plan, pass: PlanPass, uptime: TimeInterval) throws -> PlanStepPermit {
        // A pass that did not come from `SendGuard.confirm` opens nothing.
        guard let confirmation = pass.confirmation else { throw PlanGuardError.refused(SendGuard.planOrder) }
        let permit = try SendGuard.issue(forStep: index, of: plan, confirmation: confirmation, uptime: uptime)
        return PlanStepPermit(tx: permit.tx, permit: permit)
    }

    /// security.md M1, fix 2. `SendGuard` has no way to end a confirmation early yet (lane
    /// guard's to add: `SendGuard.end(_:)`, asked for in requests.md at 19:33). Until it
    /// has, a confirmation ends by itself: when its last step is issued, when the door
    /// finds it run out, or 180 seconds after Face ID on a clock that counts sleep. When
    /// `SendGuard.end` exists, this is the one line that calls it.
    func end(_ pass: PlanPass) {}
}
