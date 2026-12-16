import SwiftUI
import UIKit

// Squad ios-plan, lane card. The one gesture for a whole plan: press and hold, a flat violet
// fill travels across the button, and at its end the plan goes to Face ID. Let go early and
// the fill runs back and nothing happens.
//
// This is not a second button style. It is the kit's primary button (the same cut, the same
// violet, the same type) with its fill held back until the person has held for it.

/// The numbers of the gesture, in one place. Pinned by `PlanCardTests`.
enum HoldToSignNumbers {
    /// How long the hold lasts before it signs.
    static let duration: Double = 0.7
    /// How long the fill takes to run back after an early release.
    static let runBack: Double = 0.18
    /// How far a finger may wander before the hold is dropped, in points.
    static let slack: CGFloat = 44
    /// The button's least height. Above the kit's 44 so a thumb can rest on it.
    static let height: CGFloat = 52

    /// With VoiceOver or Switch Control a hold is the wrong gesture: the control is an
    /// ordinary button named "Sign", and Face ID is the real confirmation.
    static func isPlainButton(voiceOver: Bool, switchControl: Bool, forced: Bool = false) -> Bool {
        voiceOver || switchControl || forced
    }

    /// The fill's motion: travels for the whole hold, or (Reduce Motion) changes in one step.
    static func fillAnimation(pressing: Bool, reduceMotion: Bool) -> Animation? {
        if reduceMotion { return nil }
        return pressing ? .linear(duration: duration) : .easeOut(duration: runBack)
    }
}

extension Haptics {
    /// The end of a hold: one firm knock, before Face ID.
    static func firm() {
        Task { @MainActor in UIImpactFeedbackGenerator(style: .heavy).impactOccurred(intensity: 1) }
    }
}

struct HoldToSign: View {
    /// Called once, when a hold reaches its end (or the plain button is pressed).
    let action: () -> Void

    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress: CGFloat = HoldToSign.heldAt
    @State private var fired = false

    private static let shape = CutCorner(cut: 9)

    var body: some View {
        // AssistiveTouch too: somebody who uses it may not be able to keep a finger down.
        if HoldToSignNumbers.isPlainButton(voiceOver: voiceOver, switchControl: switchControl,
                                           forced: Self.forcedPlain || UIAccessibility.isAssistiveTouchRunning) {
            Button(action: fire) {
                Text("Sign").frame(maxWidth: .infinity, minHeight: HoldToSignNumbers.height - 20)
            }
            .buttonStyle(CutButtonStyle(.primary))
            .accessibilityLabel("Sign")
            .accessibilityHint("Then confirm with Face ID")
            .accessibilityIdentifier("plan.sign")
        } else {
            hold
        }
    }

    private var hold: some View {
        label(Palette.violet)
            .overlay {
                // The same words in the ground colour, shown only where the fill has reached.
                label(Palette.onFill)
                    .background(Palette.violet)
                    .clipShape(SlantFill(progress: progress))
                    .accessibilityHidden(true)
            }
            .background(Palette.surface)
            .clipShape(Self.shape)
            .overlay(Self.shape.strokeBorder(Palette.violet, lineWidth: 1.5))
            .contentShape(Self.shape)
            .onLongPressGesture(minimumDuration: HoldToSignNumbers.duration, maximumDistance: HoldToSignNumbers.slack) {
                fire()
            } onPressingChanged: { pressing in
                guard !fired else { return }
                if pressing { Haptics.tap() }
                withAnimation(HoldToSignNumbers.fillAnimation(pressing: pressing, reduceMotion: reduceMotion)) {
                    progress = pressing ? 1 : 0
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Sign")
            .accessibilityHint("Press and hold, then confirm with Face ID")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { fire() }
            .accessibilityIdentifier("plan.sign")
    }

    private func label(_ color: Color) -> some View {
        Text("Hold to sign")
            .font(.ui(.body, weight: .semibold))
            .foregroundStyle(color)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: HoldToSignNumbers.height)
    }

    private func fire() {
        guard !fired else { return }
        fired = true
        progress = 1
        Haptics.firm()
        action()
    }

    /// Debug only, `-planHoldAt 0.5`: the fill drawn part of the way, as it is mid-hold, so
    /// the travelling edge can be seen in a screenshot. A press starts it again from there.
    private static var heldAt: CGFloat {
        #if DEBUG
        CGFloat(min(max(UserDefaults.standard.double(forKey: "planHoldAt"), 0), 1))
        #else
        0
        #endif
    }

    /// Debug only, `-planPlainSign YES`: the ordinary button without VoiceOver running, so a
    /// UI test can press it the way VoiceOver's activation does.
    private static var forcedPlain: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "planPlainSign")
        #else
        false
        #endif
    }
}

/// The travelling fill: everything left of a hard edge that leans the way the brand's cut
/// does (top-right to bottom-left). At 0 nothing, at 1 the whole button.
struct SlantFill: Shape {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let p = min(max(progress, 0), 1)
        guard p > 0, rect.width > 0 else { return Path() }
        // The edge's top travels from the left side to one height past the right side, so
        // the lean is fully off the button at both ends.
        let top = rect.minX + p * (rect.width + rect.height)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: top, y: rect.minY))
        path.addLine(to: CGPoint(x: top - rect.height, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
