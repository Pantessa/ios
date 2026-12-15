import SwiftUI

// Squad ios-plan, lane card. SEAT: foundation left it empty; lane card fills it in.
//
// The one look of a plan, wherever it shows. Other lanes use exactly three things:
//
//   PlanCard(wish:)        the card by itself, for a place that already has a screen
//                          (an answer in the conversation). It makes the plan, shows it,
//                          runs it and becomes the receipt, all in place.
//   PlanSheet(wish:)       the card as a sheet of its own, with the sheet's head.
//   router.openPlan(wish)  ask for that sheet from anywhere; `.answersPlan()` on the
//                          app's root presents it.

struct PlanCard: View {
    let wish: PlanWish
    var onDone: ((PlanReceipt) -> Void)?

    init(wish: PlanWish, onDone: ((PlanReceipt) -> Void)? = nil) {
        self.wish = wish
        self.onDone = onDone
    }

    var body: some View {
        Text(wish.words)
            .font(.ui(.body))
            .foregroundStyle(Palette.muted)
            .accessibilityIdentifier("plan.card")
    }
}

struct PlanSheet: View {
    let wish: PlanWish

    var body: some View {
        PlanCard(wish: wish)
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Palette.background.ignoresSafeArea())
            .accessibilityIdentifier("plan.sheet")
    }
}

extension View {
    /// Placed once, on the app's root: presents `PlanSheet` for `AppRouter.plan`.
    func answersPlan() -> some View { modifier(PlanPresenter()) }
}

private struct PlanPresenter: ViewModifier {
    @Environment(AppRouter.self) private var router: AppRouter?

    func body(content: Content) -> some View {
        content.sheet(item: Binding(get: { router?.plan }, set: { router?.plan = $0 })) { request in
            PlanSheet(wish: request.wish)
        }
    }
}
