import Foundation
import Observation

// Squad ios-plan, lane run. SEAT: foundation left it empty; lane run fills it in.
//
// One plan, run once: one confirmation (`SendGuard.confirm`), then every step in order,
// each behind the door (`SendGuard.issue(forStep:of:confirmation:)`), each waited for.
// The card (lane card) makes one with `PlanRunner(plan:signer:)` and draws `phase`.
// Keep that initialiser and `sign()` working as they are; add dependencies with defaults.

@MainActor @Observable
final class PlanRunner {
    let plan: Plan
    /// Written by the runner. (The card's own demo, in a Debug build, writes it too.)
    var phase: PlanPhase

    @ObservationIgnored private let signer: WalletSigner?

    init(plan: Plan, signer: WalletSigner?, phase: PlanPhase = .ready) {
        self.plan = plan
        self.signer = signer
        self.phase = phase
    }

    /// The person held the button: confirm once, then send every step in order.
    func sign() async {
        phase = .failed(PlanFailure(step: 0, sentence: PlanRefusal.notBuilt.sentence, money: "Nothing was sent."))
    }
}
