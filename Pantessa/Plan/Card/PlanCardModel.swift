import Foundation
import Observation

// Squad ios-plan, lane card. What a card holds: a wish, then a refusal or a plan with its
// runner. The card makes its plan through `PlanMaker` and runs it through `PlanRunner`
// (lane run); nothing in this folder builds, reads, confirms or sends a transaction.

/// What the card needs from outside itself. The live ones are the squad's seats.
struct PlanCardDoors: Sendable {
    var make: @Sendable (PlanWish, String?) async -> Result<Plan, PlanRefusal>
    var rate: @Sendable (PlanWish) async -> Double?
    /// The door's own sentence for a plan: what Face ID will say, and the card's display
    /// line (security L1). Nil: the door would refuse this plan, and the card offers no
    /// button for it. The default writes the same sentence from the last step's reading,
    /// for a plan made by hand (a test, the Debug demo) that no recipe would read back.
    var sentence: @Sendable (Plan) -> String? = { PlanFace.line($0) }

    static let live = PlanCardDoors(
        make: { wish, wallet in await PlanMaker.make(wish, wallet: wallet, chain: PlanChain.live) },
        rate: { wish in await PlanRecipes.recipe(for: wish)?.rate(for: wish, chain: PlanChain.live) },
        sentence: { SendGuard.sentence(for: $0) }
    )
}

@MainActor @Observable
final class PlanCardModel: Identifiable {
    enum Stage {
        /// The plan is being made. The person's words are already on screen.
        case making
        /// No plan: one sentence and one way on.
        case refused(PlanRefusal)
        /// Built and read back. The runner's `phase` is what the card draws.
        case plan(PlanRunner)
    }

    let wish: PlanWish
    private(set) var stage: Stage = .making
    /// A fraction a year, when the recipe reads one from the chain. Nil: nothing is shown.
    private(set) var rate: Double?
    /// From the hold's last instant until the run has stopped. Set before any task runs,
    /// so Close pressed in the same moment finds the sheet busy (as on the trade sheet).
    private(set) var signing = false
    /// A Debug demo made this card: a band says so and nothing is sent.
    private(set) var isDemo = false

    @ObservationIgnored private let doors: PlanCardDoors
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var hasMade = false
    /// Debug demo only: plays the phases in place of the runner. Always nil in Release.
    /// (The Debug stand-in's own run, `PlanRunDemo`, is the runner's: it needs no script.)
    @ObservationIgnored private var script: (@MainActor (PlanRunner) async -> Void)?

    /// How long a wallet that is still opening is waited for before the plan is made.
    static let openingWait: Duration = .seconds(6)

    init(wish: PlanWish, doors: PlanCardDoors = .live) {
        self.wish = wish
        self.doors = doors
    }

    // MARK: What the card reads

    var runner: PlanRunner? {
        if case .plan(let runner) = stage { return runner }
        return nil
    }

    var plan: Plan? { runner?.plan }

    var refusal: PlanRefusal? {
        if case .refused(let refusal) = stage { return refusal }
        return nil
    }

    var isMaking: Bool {
        if case .making = stage { return true }
        return false
    }

    /// The display line: the plan's own, and before there is a plan the phone's own
    /// sentence for the wish. Never the person's words, never anybody else's.
    var line: String {
        doorLine ?? plan.map(PlanFace.line) ?? PlanWords.sentence(wish.verb, app: wish.app, token: wish.token, amount: wish.amount)
    }

    /// The door's sentence for the plan on the card, asked when the plan was made.
    private var doorLine: String?

    /// A step is in flight: nothing closes the sheet.
    /// A plan paid for with ETH carries a price that runs out (`FundRecipe.deadlineAhead`).
    /// While the card waits for its hold, the plan is made again this long before that,
    /// so the price under the button is never an old one. Nil: no swap, nothing to refresh.
    var refreshAt: Date? {
        guard let plan, let first = plan.steps.first, first.reading.kind == .swap,
              let deadline = FundRecipe.deadline(of: first.tx, wallet: plan.wallet) else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(deadline) - FundRecipe.refreshBefore)
    }

    /// Make the plan again for a fresh price, if it is still only waiting.
    func refresh(wallet: AppWallet?) async {
        guard runner?.phase == .ready, !isBusy else { return }
        await make(wallet: wallet)
    }

    var isBusy: Bool { signing || (runner.map { $0.isBusy || PlanFace.inFlight($0.phase) } ?? false) }

    var receipt: PlanReceipt? {
        if case .done(let receipt) = runner?.phase { return receipt }
        return nil
    }

    /// The wallet changed under the card: is what it shows now for the wrong wallet?
    /// True for a refusal for want of a wallet once there is one, and for a plan at rest
    /// that was built for another wallet (or for one that has logged out). Never while a
    /// run is on, and never for a receipt or a failure: those are records of what happened.
    func isStale(for address: String?) -> Bool {
        guard !isBusy, !isDemo else { return false }
        if refusal?.code == PlanRefusal.noWallet.code { return address != nil }
        guard let runner, runner.phase == .ready else { return false }
        return runner.plan.wallet.lowercased() != address?.lowercased()
    }

    /// Nothing this card does is sent: a Debug demo made it, or its runner is the Debug
    /// stand-in's script. The sheet wears the band; the card in a conversation says so in
    /// one small line. Always false in a Release build.
    var sendsNothing: Bool { isDemo || (runner?.isDemo ?? false) || Self.standIn }

    /// A Debug stand-in wallet's launch: nothing it shows can be sent, whatever the card
    /// is showing (still making, a refusal, a plan). So the band is there from the first
    /// frame and nothing moves when the plan arrives. Always false in a Release build.
    private static var standIn: Bool {
        #if DEBUG
        PlanRunDemo.launchScript != nil
        #else
        false
        #endif
    }

    // MARK: Making

    /// Make the plan once, the first time the card is on screen.
    func makeIfNeeded(wallet: AppWallet?) async {
        guard !hasMade else { return }
        await make(wallet: wallet)
    }

    /// Make the plan from the wish, for the wallet as it stands now.
    func make(wallet: AppWallet?) async {
        guard !isBusy else { return }
        hasMade = true
        generation += 1
        let mine = generation
        stage = .making
        rate = nil
        doorLine = nil

        let standing = await settled(wallet)
        guard mine == generation else { return }
        if case .needsSecondStep = standing {
            stage = .refused(PlanFace.secondStep)
            return
        }
        let result = await doors.make(wish, wallet?.address)
        guard mine == generation else { return }
        switch result {
        case .failure(let refusal):
            stage = .refused(refusal)
        case .success(let plan):
            // The door is asked before the person is: a plan it would refuse at Face ID is
            // refused here, in the door's own words, and never gets a button.
            guard let sentence = doors.sentence(plan) else {
                stage = .refused(SendGuard.planUnread)
                return
            }
            doorLine = sentence
            stage = .plan(PlanRunner(plan: plan, signer: wallet?.signer))
            // A rate is what lending earns. On a withdraw, a wrap or an unwrap it would be
            // a number about something the plan does not do, so it is not asked for.
            guard PlanFace.asksRate(wish.verb) else { return }
            let rate = await doors.rate(wish)
            guard mine == generation else { return }
            self.rate = rate
        }
    }

    /// Where the wallet stands once it has stopped opening (or the wait ran out).
    private func settled(_ wallet: AppWallet?) async -> WalletStanding {
        guard let wallet else { return .logInToSign }
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: Self.openingWait)
        while true {
            let standing = WalletStanding.of(wallet.state, mfaEnrolled: wallet.mfaEnrolled)
            guard standing == .opening, clock.now < deadline else { return standing }
            guard (try? await Task.sleep(for: .milliseconds(200))) != nil else { return standing }
        }
    }

    // MARK: Signing

    /// The hold reached its end. True once: a second call while a run is on is refused.
    func claim() -> Bool {
        guard let runner, runner.phase == .ready, !signing else { return false }
        // The runner is claimed in the same instant (it counts itself into the wallet's
        // traffic from here), unless a Debug demo's script stands in for it.
        if script == nil, !runner.claim() { return false }
        signing = true
        PlanShelf.keep(self)
        return true
    }

    /// Run the plan: one confirmation, then every step. Call after `claim()`.
    func run() async {
        guard signing, let runner else { return }
        if let script {
            await script(runner)
        } else {
            await runner.run()
        }
        signing = false
        // A card is drawing the outcome: nothing more to keep. No card is (the conversation
        // it stood in was closed): the outcome stays on the shelf until one draws it, so
        // "the approval went through and nothing else was sent" is never said to nobody.
        if onScreen > 0 { PlanShelf.let(go: self) }
    }

    // MARK: On screen (security L8)

    /// How many cards are drawing this model now.
    @ObservationIgnored private(set) var onScreen = 0
    @ObservationIgnored private var told = false

    /// A card is drawing this model. An outcome kept for want of a card has now been seen.
    func appeared() {
        onScreen += 1
        if !isBusy { PlanShelf.let(go: self) }
    }

    func disappeared() { onScreen = max(0, onScreen - 1) }

    /// The receipt to hand to the card's host, once and only once.
    func receiptToTell() -> PlanReceipt? {
        guard !told, let receipt else { return nil }
        told = true
        return receipt
    }

    #if DEBUG
    /// A Debug demo's card: a plan made by hand, in a phase, with a script in place of the
    /// runner's own `sign()`. Nothing here can reach a wallet.
    static func demo(wish: PlanWish, stage: Stage, rate: Double? = nil,
                     script: (@MainActor (PlanRunner) async -> Void)? = nil,
                     doors: PlanCardDoors) -> PlanCardModel {
        let model = PlanCardModel(wish: wish, doors: doors)
        model.stage = stage
        model.rate = rate
        model.script = script
        model.isDemo = true
        if case .making = stage {} else { model.hasMade = true }
        return model
    }
    #endif
}

/// The cards with a run in flight, or with an outcome nobody has seen yet, by wish. A card
/// in a conversation can leave the screen (the conversation is closed and opened again)
/// while its plan is still being sent: the card that comes back for the same wish is given
/// the same run and its outcome, never a fresh "Hold to sign" for a plan already on its
/// way. Once a card has drawn the outcome it is let go, and the next card is a new one.
/// In memory only: it lasts as long as the app is running.
@MainActor
enum PlanShelf {
    private static var kept: [PlanWish: PlanCardModel] = [:]

    static func keep(_ model: PlanCardModel) { kept[model.wish] = model }

    static func `let`(go model: PlanCardModel) {
        if kept[model.wish] === model { kept[model.wish] = nil }
    }

    /// The run kept for this wish, or a new card.
    static func model(for wish: PlanWish) -> PlanCardModel { kept[wish] ?? PlanCardModel(wish: wish) }
}
