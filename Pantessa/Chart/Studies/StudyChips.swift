import SwiftUI

/// One row of study chips (lane studies): one tap toggles a study, with a light haptic.
/// Kit look: cut corner, mono caps, 44pt targets, a small swatch in the line's colour. On is
/// the kit's picked state (violet 16% fill, violet 1pt border, cut 7); off is a hairline.
/// Scrolls sideways when the row is wider than the screen. Never a modal list.
struct StudyChips: View {
    let studies: StudySet
    let timeframe: Timeframe

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                // The row's name, as a quiet glyph in the same column as the calls row's.
                Image(systemName: "chart.xyaxis.line")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.label)
                    .frame(width: 30, height: 44, alignment: .leading)
                    .accessibilityHidden(true)
                ForEach(studies.offered(on: timeframe)) { kind in
                    StudyChip(kind: kind, isOn: studies.isOn(kind)) {
                        Haptics.tap()
                        studies.toggle(kind)
                    }
                }
            }
            .padding(.horizontal, 16)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Studies")
    }
}

struct StudyChip: View {
    let kind: StudyKind
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                StudySwatch(kind: kind)
                    .opacity(isOn ? 1 : 0.45)
                Text(kind.chipLabel)
                    .font(.mono(.footnote))
                    .tracking(1)
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(isOn ? Palette.text : Palette.muted)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background {
                let shape = CutCorner(cut: 7)
                // Lane polish: a 32-point chip in a 44-point target, the same on every control row.
                Group {
                    if isOn {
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
        .accessibilityLabel(kind.spokenName)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
        .accessibilityHint(isOn ? "Removes it from the chart" : "Shows it on the chart")
    }
}

/// The small mark that matches a study's drawing: a short line for the lines, two bars in the
/// market colours for volume.
struct StudySwatch: View {
    let kind: StudyKind

    var body: some View {
        Group {
            if kind == .vol {
                HStack(alignment: .bottom, spacing: 2) {
                    Rectangle().fill(Palette.up.opacity(VolumeStudyPane.barOpacity + 0.3)).frame(width: 4, height: 7)
                    Rectangle().fill(Palette.down.opacity(VolumeStudyPane.barOpacity + 0.3)).frame(width: 4, height: 11)
                }
                .frame(width: 12, height: 12, alignment: .bottom)
            } else {
                Rectangle()
                    .fill(kind.color.opacity(StudyKind.lineOpacity))
                    .frame(width: 12, height: max(2, kind.lineWidth + 0.5))
                    .frame(width: 12, height: 12)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The legend line(s) over the chart: each active study's swatch, name and value for the
/// candle under the crosshair (or the latest). Compact mono; wraps to a second line if it must.
struct StudyLegend: View {
    let items: [StudyLegendItem]

    var body: some View {
        FlowRow(spacing: 12, lineSpacing: 4) {
            ForEach(items) { item in
                HStack(spacing: 5) {
                    StudySwatch(kind: item.id)
                    Text(item.name).foregroundStyle(Palette.label)
                    Text(item.note ?? item.value)
                        .foregroundStyle(item.note == nil ? Palette.text : Palette.muted)
                        .monospacedDigit()
                }
                .font(.mono(.caption2))
                .lineLimit(1)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(item.id.spokenName + ", " + (item.note ?? item.value))
            }
        }
        // Lane finish: the legend sits over the candles; like the axis labels it follows Dynamic
        // Type a little, then stops (caption2 at xLarge is about 13 pt), so at XXXL it does not
        // cover the plot. VoiceOver still reads each value in full.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

/// A row that wraps its children onto more lines, left-aligned.
private struct FlowRow: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews)
        let height = rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(rows.count - 1, 0))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews) {
            var x = bounds.minX
            for i in row.items {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: .unspecified)
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, _ subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for (i, view) in subviews.enumerated() {
            let size = view.sizeThatFits(.unspecified)
            let needed = row.items.isEmpty ? size.width : row.width + spacing + size.width
            if needed > width, !row.items.isEmpty {
                rows.append(row)
                row = Row()
            }
            row.width = row.items.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.items.append(i)
        }
        if !row.items.isEmpty { rows.append(row) }
        return rows
    }
}
