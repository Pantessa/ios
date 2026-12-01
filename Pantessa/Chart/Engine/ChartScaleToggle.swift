import Observation
import SwiftUI

/// Linear or log price scale, remembered on this iPhone (one setting for every chart).
/// The screen owns one, mounts `ChartScaleToggle(setting:)` where it likes, and passes
/// `setting.scale` to `ChartCanvas(…).chartPriceScale(_:)`. Off (linear) by default.
@MainActor
@Observable
final class ChartScaleSetting {
    static let key = "chart.priceScale.log"
    @ObservationIgnored private let defaults: UserDefaults

    var isLog: Bool {
        didSet { defaults.set(isLog, forKey: Self.key) }
    }

    var scale: PriceScale { isLog ? .log : .linear }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.isLog = defaults.bool(forKey: Self.key)
    }
}

/// The "LOG" chip: a kit-style toggle (cut corners, hairline off, violet on), 44 pt tall.
struct ChartScaleToggle: View {
    @Bindable var setting: ChartScaleSetting

    var body: some View {
        Button {
            setting.isLog.toggle()
            Haptics.tap()
        } label: {
            Text("LOG")
                .font(.mono(.footnote))
                .tracking(1)
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(setting.isLog ? Palette.text : Palette.muted)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background {
                    let shape = CutCorner(cut: 7)
                    Group {
                        if setting.isLog {
                            shape.fill(Palette.violet.opacity(0.16))
                                .overlay(shape.strokeBorder(Palette.violet, lineWidth: 1))
                        } else {
                            shape.strokeBorder(Palette.hairline, lineWidth: 1)
                        }
                    }
                    .padding(.vertical, 6)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Log scale")
        .accessibilityValue(setting.isLog ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
        .accessibilityHint("Equal percentage moves take equal height")
        .accessibilityIdentifier("chart.scale.log")
    }
}
