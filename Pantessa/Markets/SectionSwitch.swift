import SwiftUI

/// Our own segmented switch (lane markets-chart; the kit has none): mono capital
/// labels, the picked one in the kit's picked state (violet 16% fill, violet
/// 1pt border, cut 7). One tap, 44pt targets. VoiceOver reads each option as a
/// button with the Selected trait inside a labelled group.
/// Used by the Markets sections and the Chart timeframes.
struct SectionSwitch<Option: Hashable>: View {
    let title: String
    let options: [Option]
    @Binding var selection: Option
    /// Timeframes stay as written ("1m" is a minute, "1M" would read as a month).
    var uppercase = true
    let label: (Option) -> String

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.self) { option in
                let picked = option == selection
                Button {
                    guard !picked else { return }
                    Haptics.tap()
                    selection = option
                } label: {
                    Text(label(option))
                        .font(.mono(.footnote))
                        .tracking(1)
                        .textCase(uppercase ? .uppercase : nil)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.horizontal, 6)
                        .foregroundStyle(picked ? Palette.violet : Palette.muted)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background {
                            if picked {
                                CutCorner(cut: 7)
                                    .fill(Palette.violet.opacity(0.16))
                                    .overlay(CutCorner(cut: 7).strokeBorder(Palette.violet, lineWidth: 1))
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(label(option))
                .accessibilityAddTraits(picked ? [.isSelected] : [])
            }
        }
        .padding(3)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Palette.hairline).frame(height: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

/// One stone per watched market, coloured by today's move (market green/red;
/// here a tile MEANS a price move, so the market colours, never the sweep).
/// Reads the whole list at a glance. Drops in with the kit's motion when the
/// quotes first arrive; with Reduce Motion the stones simply appear.
struct WatchStrip: View {
    let changes: [Double?]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var landed = false

    var body: some View {
        let up = changes.compactMap { $0 }.filter { $0 > 0 }.count
        let down = changes.compactMap { $0 }.filter { $0 < 0 }.count
        HStack(spacing: 10) {
            HStack(spacing: 3) {
                ForEach(Array(changes.prefix(24).enumerated()), id: \.offset) { index, change in
                    Rectangle()
                        .fill(color(change))
                        .frame(width: 12, height: 12)
                        .offset(y: landed || reduceMotion ? 0 : -18)
                        .opacity(landed || reduceMotion ? 1 : 0)
                        .animation(reduceMotion ? nil : Motion.drop.delay(Double(index) * 0.03), value: landed)
                }
            }
            Spacer(minLength: 4)
            Text("\(up) up · \(down) down")
                .font(.mono(.caption))
                .foregroundStyle(Palette.label)
                .lineLimit(1)
        }
        .frame(minHeight: 24)
        .onAppear { landed = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Today: \(up) up, \(down) down")
    }

    private func color(_ change: Double?) -> Color {
        guard let change, change.isFinite, abs(change) >= 0.005 else { return Palette.tileDim }
        return change > 0 ? Palette.up : Palette.down
    }
}
