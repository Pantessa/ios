import SwiftUI
import UIKit

/// The stepped first run: 1 welcome, 2 pick what you follow, 3 your account
/// (only when this iPhone is not connected), 4 you're set (unless the person
/// skipped everything). The logic is `OnboardingSteps`; this view only draws it.
/// Steps are pages of a NavigationStack, so the slide, the back button and the
/// edge swipe are the system's own.
struct OnboardingStepsView: View {
    let finish: () -> Void

    @Environment(Account.self) private var account
    @Environment(MarketsStore.self) private var markets
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var state: OnboardingSteps = Self.initialState()

    private static func initialState() -> OnboardingSteps {
        var state = OnboardingSteps.load()
        #if DEBUG
        if DebugLaunch.resetOnboarding { state = OnboardingSteps() }
        if let step = DebugLaunch.onboardingStep {
            state.current = step
            if step >= .account { state.sawAccount = true }
            if step > .pick, !DebugLaunch.pickTiles.isEmpty { state.picked = DebugLaunch.pickTiles }
        }
        #endif
        return state
    }

    var body: some View {
        NavigationStack(path: Binding(
            get: { state.path },
            set: { newPath in state.popped(to: newPath.last ?? .welcome) }
        )) {
            WelcomeStep(
                position: state.spokenPosition,
                offersAccount: state.steps.contains(.account),
                start: { go { $0.next() } },
                haveAccount: { go { $0.jumpToAccount(); return .moved } },
                skip: { go { $0.skip() } }
            )
            .navigationDestination(for: OnboardingSteps.Step.self) { step in
                page(step)
            }
        }
        // The indicator sits over the navigation bar, outside the pages, so it
        // never moves while they slide underneath.
        .overlay(alignment: .top) {
            let position = state.position
            StepIndicator(index: position.index, count: position.count)
                .frame(height: 44)
        }
        .onAppear {
            state.connected = account.isConnected
            #if DEBUG
            if DebugLaunch.onboardingStep != nil { return }
            #endif
            if state.normalize() == .finished { complete() }
        }
        .onChange(of: account.isConnected) { _, connected in
            Task {
                // A beat on the connected state (and the pair screen closing) before moving on.
                if connected {
                    Haptics.success()
                    try? await Task.sleep(for: .milliseconds(450))
                }
                go { $0.setConnected(connected) }
            }
        }
        .onChange(of: state) { _, new in new.save() }
        #if DEBUG
        .onAppear {
            if let speed = DebugLaunch.slowMotion {
                for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                    scene.windows.forEach { $0.layer.speed = speed }
                }
            }
        }
        .task {
            if let wait = DebugLaunch.onboardingNext {
                try? await Task.sleep(for: .seconds(wait))
                if state.current == .done { complete() } else { go { $0.next() } }
            }
        }
        #endif
    }

    @ViewBuilder
    private func page(_ step: OnboardingSteps.Step) -> some View {
        switch step {
        case .welcome:
            EmptyView()
        case .pick:
            PickStep(
                position: state.spokenPosition,
                picked: $state.picked,
                next: { go { $0.next() } },
                skip: { go { $0.skip() } }
            )
        case .account:
            AccountStep(
                position: state.spokenPosition,
                next: { go { $0.next() } },
                skip: { go { $0.skip() } }
            )
        case .done:
            DoneStep(position: state.spokenPosition, picked: state.picked, open: complete)
        }
    }

    /// Every move goes through here: a cut instead of a slide with Reduce Motion,
    /// a light tap as the next tile of the indicator locks, and the end of the flow.
    private func go(_ change: (inout OnboardingSteps) -> OnboardingSteps.Outcome?) {
        var transaction = Transaction()
        transaction.disablesAnimations = reduceMotion
        var outcome: OnboardingSteps.Outcome?
        withTransaction(transaction) { outcome = change(&state) }
        switch outcome {
        case .finished: complete()
        case .moved: Haptics.tap()
        case nil: break
        }
    }

    /// Finished or skipped: picks become the watchlist, the done flag is set,
    /// the saved step is cleared, and Markets opens.
    private func complete() {
        if !state.picked.isEmpty { markets.setWatchlist(state.picked) }
        OnboardingSteps.finish()
        finish()
    }
}

// MARK: - The indicator

/// One kit tile per step actually shown: done ones filled, the current one
/// violet, upcoming ones outlined. One VoiceOver element: "Step 2 of 4".
struct StepIndicator: View {
    let index: Int
    let count: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let side: CGFloat = 12

    var body: some View {
        HStack(spacing: 7) {
            ForEach(1...max(count, 1), id: \.self) { step in
                ZStack {
                    CutCorner(cut: 3)
                        .strokeBorder(Palette.line, lineWidth: 1)
                    if step <= index {
                        Tile(step == index ? Palette.violet : Palette.label, size: side)
                            .transition(reduceMotion ? .identity : .offset(y: -14).combined(with: .opacity))
                    }
                }
                .frame(width: side, height: side)
            }
        }
        .animation(reduceMotion ? nil : Motion.drop, value: index)
        .animation(reduceMotion ? nil : Motion.lock, value: count)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Progress")
        .accessibilityValue("Step \(index) of \(count)")
    }
}

// MARK: - Shared pieces

/// The ONE display line of a step, which takes VoiceOver focus when the step appears.
private struct StepHeading: View {
    let text: String
    let position: String
    @AccessibilityFocusState private var focused: Bool

    var body: some View {
        Text(text)
            .font(.display(30))
            .foregroundStyle(Palette.text)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .accessibilityValue(position)
            .accessibilityFocused($focused)
            .task {
                try? await Task.sleep(for: .milliseconds(500))
                focused = true
            }
    }
}

/// The bottom of a step: buttons pinned above the home indicator, a hairline above.
private struct StepFooter<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 10, content: content)
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity)
            .background(Palette.background)
    }
}

/// "Skip" in the top right, on steps 1 to 3.
private struct SkipButton: ToolbarContent {
    let label: String
    let action: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button("Skip", action: action)
                .accessibilityLabel(label)
        }
    }
}

// MARK: - Step 1: Welcome

private struct WelcomeStep: View {
    let position: String
    let offersAccount: Bool
    let start: () -> Void
    let haveAccount: () -> Void
    let skip: () -> Void

    /// Set a beat after the step appears, so the tiles fall once the cover has
    /// finished sliding up rather than during it. Lives as long as the step.
    @State private var assemble = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Image("CutP")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 56, height: 56)
                    .accessibilityLabel("Pantessa")
                    .padding(.top, 8)

                VStack(alignment: .leading, spacing: 12) {
                    StepHeading(text: "The live market you can act on.", position: position)
                    Text("Live prices and charts for crypto and tokenized stocks, free to look at with no account.")
                        .font(.ui(.body))
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }

                // Assembles once: a pop back here finds it already locked.
                MosaicView(columns: 8, rows: 4, assembled: assemble, seed: 11)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 6)
                    .task {
                        guard !assemble else { return }
                        try? await Task.sleep(for: .milliseconds(450))
                        assemble = true
                    }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Palette.background)
        .safeAreaInset(edge: .bottom) {
            StepFooter {
                Button(action: start) {
                    Text("Get started").frame(maxWidth: .infinity)
                }
                .buttonStyle(CutButtonStyle(.primary))

                if offersAccount {
                    Button("I already have an account", action: haveAccount)
                        .buttonStyle(CutButtonStyle(.quiet))
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { SkipButton(label: "Skip this step", action: skip) }
    }
}

// MARK: - Step 2: Pick what you follow

private struct PickStep: View {
    let position: String
    @Binding var picked: [String]
    let next: () -> Void
    let skip: () -> Void

    @AccessibilityFocusState private var headingFocused: Bool

    var body: some View {
        ScrollView {
            TilePicker(
                title: "Pick what you follow",
                subtitle: "Tap a tile to add it to your watchlist. Prices are live.",
                picked: $picked,
                headingFocus: $headingFocused,
                position: position
            )
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .background(Palette.background)
        .safeAreaInset(edge: .bottom) {
            TileTray(picked: picked) {
                Button(action: next) {
                    Text("Continue").frame(maxWidth: .infinity)
                }
                .buttonStyle(CutButtonStyle(.primary))
                .accessibilityHint(picked.isEmpty ? "Keeps the starter watchlist" : "Saves these as your watchlist")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { SkipButton(label: "Skip and keep the starter watchlist", action: skip) }
        .task {
            try? await Task.sleep(for: .milliseconds(500))
            headingFocused = true
        }
    }
}

// MARK: - Step 3: Your account

/// The first run's account step is THE account flow, with the step's chrome
/// around it: the indicator above, "Not now" top right, and "Continue" once
/// this iPhone is connected (it also moves on by itself).
private struct AccountStep: View {
    let position: String
    let next: () -> Void
    let skip: () -> Void

    @Environment(Account.self) private var account

    var body: some View {
        AccountFlow(reason: .firstRun, position: position)
            .safeAreaInset(edge: .bottom) {
                if account.isConnected {
                    StepFooter {
                        Button(action: next) {
                            Text("Continue").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(CutButtonStyle(.primary))
                    }
                }
            }
            .toolbar {
                if !account.isConnected {
                    SkipButton(label: "Not now", action: skip)
                }
            }
    }
}

// MARK: - Step 4: You're set

private struct DoneStep: View {
    let position: String
    let picked: [String]
    let open: () -> Void

    @Environment(Account.self) private var account

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                StepHeading(text: "You're set.", position: position)

                if !picked.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        PickedMosaic(count: picked.count, maxSide: 36, maxWidth: 320)
                        (Text("\(picked.count)").font(.mono(.body, weight: .semibold))
                            + Text(picked.count == 1 ? " market on your watchlist" : " markets on your watchlist"))
                            .font(.ui(.body))
                            .foregroundStyle(Palette.text)
                        Text(picked.joined(separator: " · "))
                            .font(.mono(.footnote))
                            .foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .cutCard()
                }

                connection
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Palette.background)
        .safeAreaInset(edge: .bottom) {
            StepFooter {
                Button(action: open) {
                    Text("Open Markets").frame(maxWidth: .infinity)
                }
                .buttonStyle(CutButtonStyle(.primary))
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var connection: some View {
        if account.isConnected {
            Label {
                (Text("Connected as ") + Text(Self.short(account.address)).font(.mono(.body)))
                    .foregroundStyle(Palette.text)
            } icon: {
                Image(systemName: "checkmark")
                    .foregroundStyle(Palette.up)
                    .accessibilityHidden(true)
            }
            .font(.ui(.body))
        } else {
            Text("Browsing without an account. You can connect any time from Links.")
                .font(.ui(.body))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// "0x8f3a…2e4f"; "your account" when the address is not known.
    static func short(_ address: String?) -> String {
        guard let address, address.count > 12 else { return address ?? "your account" }
        return "\(address.prefix(6))…\(address.suffix(4))"
    }
}
