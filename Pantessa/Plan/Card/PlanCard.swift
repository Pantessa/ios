import SwiftUI

// Squad ios-plan, lane card. The one look of a plan, wherever it shows.
//
// Other lanes use exactly three things:
//
//   PlanCard(wish:onDone:)  the card by itself, for a place that already has a screen
//                           (an answer in the conversation). It makes the plan, shows it,
//                           runs it and becomes the receipt, all in place.
//   PlanSheet(wish:)        the same card as a sheet of its own, with the sheet's head.
//   router.openPlan(wish)   ask for that sheet from anywhere; `.answersPlan()` on the
//                           app's root presents it.
//
// Top to bottom, and nothing else at rest: the person's words, the plan's line, what
// leaves and what arrives, the mosaic, one line for the checks, the button. The top of the
// card (words, line, money, mosaic) stays where it is from "ready" to "done": only the
// tiles change and the button gives way, so the card becomes its own receipt in place.
//
// Beside this file: `PlanCardBody.swift` (the card's contents), `PlanMosaic.swift`,
// `HoldToSign.swift`, `PlanFace.swift` (the pure parts), `PlanCardModel.swift`,
// `PlanDemo.swift` (Debug only).

struct PlanCard: View {
    let wish: PlanWish
    var onDone: ((PlanReceipt) -> Void)?
    private let seed: PlanCardModel?

    init(wish: PlanWish, onDone: ((PlanReceipt) -> Void)? = nil) {
        self.wish = wish
        self.onDone = onDone
        self.seed = nil
    }

    /// A card for a model that already exists (the Debug demo).
    init(model: PlanCardModel, onDone: ((PlanReceipt) -> Void)? = nil) {
        self.wish = model.wish
        self.onDone = onDone
        self.seed = model
    }

    var body: some View {
        // A different wish is a different card: nothing of the last one is kept.
        PlanCardHost(wish: wish, seed: seed, onDone: onDone).id(wish)
    }
}

private struct PlanCardHost: View {
    @State private var model: PlanCardModel
    let onDone: ((PlanReceipt) -> Void)?

    init(wish: PlanWish, seed: PlanCardModel?, onDone: ((PlanReceipt) -> Void)?) {
        _model = State(initialValue: seed ?? PlanShelf.model(for: wish))
        self.onDone = onDone
    }

    var body: some View {
        PlanCardBody(model: model, inSheet: false, onDone: onDone, close: nil)
            .cutCard(padding: 16)
            // Whatever sheet the card stands in (the conversation's) cannot be swiped away
            // while a step is in flight: busy is set before any task runs (security L9).
            .interactiveDismissDisabled(model.isBusy)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("plan.card")
    }
}

struct PlanSheet: View {
    @State private var model: PlanCardModel
    @State private var height: CGFloat = 0
    @Environment(\.dismiss) private var dismiss

    init(wish: PlanWish) {
        // The same shelf as the card: a sheet opened again for a wish whose run is still on
        // (or ended unseen) shows that run, never a second "Hold to sign" beside it.
        _model = State(initialValue: PlanShelf.model(for: wish))
    }

    /// A sheet for a model that already exists (the Debug demo).
    init(model: PlanCardModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHead(title: "Plan", closeId: "plan.close", close: close)
                // A step in flight is never left behind a closed sheet.
                .disabled(model.isBusy)
            if model.sendsNothing { PlanDemoBand() }
            ScrollView {
                PlanCardBody(model: model, inSheet: true, onDone: nil, close: close)
                    .padding(.horizontal, 20)
                    .padding(.top, 18)
                    .padding(.bottom, 20)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Palette.background.ignoresSafeArea())
        .tint(Palette.violet)
        // The sheet is as tall as the card, so the plan sits in the thumb's reach.
        .presentationDetents(PlanSheet.detents(card: height, demoBand: model.sendsNothing))
        .presentationDragIndicator(.hidden)
        .interactiveDismissDisabled(model.isBusy)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("plan.sheet")
    }

    private func close() {
        guard !model.isBusy else { return }
        dismiss()
    }

    /// The head, the card, and the room under it. Before the card is measured, and when it
    /// is taller than most of the screen, the sheet is simply large.
    static func detents(card: CGFloat, demoBand: Bool, screen: CGFloat = UIScreen.main.bounds.height) -> Set<PresentationDetent> {
        guard card > 0 else { return [.medium] }
        let wanted = 49 + (demoBand ? 36 : 0) + card + 12
        return wanted > screen * 0.82 ? [.large] : [.height(wanted)]
    }
}

/// "Demo, nothing is sent": the same band the trade sheet's demo wears. Only a Debug
/// demo or a Debug stand-in's run is one, so a Release build never draws it.
struct PlanDemoBand: View {
    static let words = "Demo, nothing is sent"

    var body: some View {
        Text(Self.words)
            .font(.ui(.subheadline, weight: .semibold))
            .foregroundStyle(Palette.onFill)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(Palette.magenta)
            .accessibilityIdentifier("plan.demoBand")
    }
}

extension View {
    /// Placed once, on the app's root: presents `PlanSheet` for `AppRouter.plan`.
    func answersPlan() -> some View { modifier(PlanPresenter()) }
}

private struct PlanPresenter: ViewModifier {
    @Environment(AppRouter.self) private var router: AppRouter?

    func body(content: Content) -> some View {
        content
            .sheet(item: Binding(get: { router?.plan }, set: { router?.plan = $0 })) { request in
                PlanSheet(wish: request.wish)
            }
            #if DEBUG
            .modifier(PlanDemoPresenter())
            #endif
    }
}
