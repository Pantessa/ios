import SwiftUI

// Lane links-connect: small local pieces built on the TESSERA kit for the Links
// tab, the connect flow and About. Nothing here replaces a kit name; these are
// the shapes these screens need that the kit does not carry (a tile chart, a
// hairline list, a numbered step).

/// A run of flat tiles drawn with the kit's tile geometry, in one Canvas.
/// `lit` tiles take `color`; the rest stay dim. Decoration and charts only.
struct TileRun: View {
    let total: Int
    let lit: Int
    let color: Color
    var size: CGFloat = 14
    var gap: CGFloat = 3

    var body: some View {
        Canvas { ctx, _ in
            for i in 0..<max(total, 0) {
                let origin = CGPoint(x: CGFloat(i) * (size + gap), y: 0)
                TileGeometry.draw(&ctx, i < lit ? color : Palette.tileDim, at: origin, size: size)
            }
        }
        .frame(width: CGFloat(max(total, 0)) * (size + gap) - gap, height: size)
        .accessibilityHidden(true)
    }

    /// How many of `total` tiles a count earns against the top count. A count above
    /// zero always shows at least one tile, so a small step never reads as nothing.
    static func lit(_ count: Int, of top: Int, total: Int) -> Int {
        guard count > 0, top > 0, total > 0 else { return 0 }
        let share = Double(count) / Double(top) * Double(total)
        return min(total, max(1, Int(share.rounded())))
    }
}

/// A short static strip of sweep tiles: the brand's quiet flourish.
struct TileStrip: View {
    var count = 5
    var size: CGFloat = 10
    var offset = 0

    var body: some View {
        HStack(spacing: size * 0.25) {
            ForEach(0..<count, id: \.self) { i in
                Tile(Palette.tileSweep[(i + offset) % Palette.tileSweep.count], size: size)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A small capital section label above a block.
struct SectionTitle: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .kitLabel()
            .padding(.top, 10)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A label over a number: small capitals over Geist Mono.
struct Metric: View {
    let label: String
    let value: String
    var color: Color = Palette.text

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.mono(.caption2))
                .textCase(.uppercase)
                .tracking(0.8)
                .foregroundStyle(Palette.label)
                .lineLimit(2)
            Text(value)
                .font(.mono(.subheadline))
                .monospacedDigit()
                .foregroundStyle(color)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A hairline between rows.
struct Hairline: View {
    var body: some View {
        Rectangle().fill(Palette.hairline).frame(height: 1)
    }
}

/// A numbered step: the number in mono inside a small cut square.
struct Step<Extra: View>: View {
    let number: Int
    let text: Text
    @ViewBuilder let extra: () -> Extra

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.mono(.footnote))
                .foregroundStyle(Palette.violet)
                .frame(width: 26, height: 26)
                .overlay(CutCorner(cut: 6).strokeBorder(Palette.violet.opacity(0.6), lineWidth: 1))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 10) {
                text
                    .font(.ui(.body))
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                extra()
            }
        }
        .accessibilityElement(children: .contain)
    }
}

/// A working state: the kit's loader beside a few words, never a spinner.
struct BusyLabel: View {
    let text: String
    let tint: Color

    var body: some View {
        HStack(spacing: 10) {
            MosaicLoader(size: 20)
            Text(text)
        }
    }
}

/// The five steps of a link as runs of tiles, each as a share of the top step.
/// Steps that mean money moved (signed, settled) are the market's green: done.
struct FunnelBars: View {
    let funnel: LinkFunnel

    var body: some View {
        let steps = funnel.steps
        let top = max(steps.map(\.count).max() ?? 0, 1)

        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(step.name)
                            .kitLabel()
                        Spacer(minLength: 8)
                        if index > 0, let rate = Format.rate(step.count, of: funnel.open) {
                            Text(rate)
                                .font(.mono(.caption))
                                .foregroundStyle(Palette.muted)
                        }
                        Text(Format.count(step.count))
                            .font(.mono(.subheadline))
                            .foregroundStyle(Palette.text)
                            .frame(minWidth: 40, alignment: .trailing)
                    }
                    GeometryReader { geo in
                        let total = max(4, Int((geo.size.width + 3) / 17))
                        TileRun(
                            total: total,
                            lit: TileRun.lit(step.count, of: top, total: total),
                            color: index >= 3 ? Palette.up : Palette.violet
                        )
                    }
                    .frame(height: 14)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Link funnel")
        .accessibilityValue(FunnelBars.spoken(funnel))
    }

    static func spoken(_ funnel: LinkFunnel) -> String {
        funnel.steps.enumerated().map { index, step in
            var part = "\(step.name) \(step.count)"
            if index > 0, let rate = Format.rate(step.count, of: funnel.open) { part += ", \(rate) of opens" }
            return part
        }.joined(separator: ". ")
    }
}

/// Weekly signed volume as columns of tiles, oldest on the left.
struct TileWeeks: View {
    let weeks: [WeekEarning]

    private let rows = 6

    var body: some View {
        let top = max(weeks.map(\.signedUsd).max() ?? 0, 1)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Spacer()
                Text("Top week \(Format.usd(top))")
                    .font(.mono(.caption))
                    .foregroundStyle(Palette.muted)
            }
            GeometryReader { geo in
                let count = max(weeks.count, 1)
                let pitch = geo.size.width / CGFloat(count)
                let size = min(pitch * 0.78, geo.size.height / CGFloat(rows) * 0.82)
                let vPitch = geo.size.height / CGFloat(rows)
                Canvas { ctx, _ in
                    for (i, week) in weeks.enumerated() {
                        let lit = TileRun.lit(Int((week.signedUsd / top * 1000).rounded()), of: 1000, total: rows)
                        for r in 0..<rows {
                            let x = CGFloat(i) * pitch + (pitch - size) / 2
                            let y = geo.size.height - CGFloat(r + 1) * vPitch + (vPitch - size)
                            TileGeometry.draw(&ctx, r < lit ? Palette.violet : Palette.tileDim, at: CGPoint(x: x, y: y), size: size)
                        }
                    }
                }
            }
            .frame(height: 120)
            HStack {
                Text(weeks.first.flatMap { $0.date.map(Format.weekLabel) } ?? weeks.first?.weekStart ?? "")
                Spacer()
                Text(weeks.last.flatMap { $0.date.map(Format.weekLabel) } ?? weeks.last?.weekStart ?? "")
            }
            .kitLabel()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Signed volume by week")
        .accessibilityValue(spoken)
    }

    private var spoken: String {
        guard let best = weeks.max(by: { $0.signedUsd < $1.signedUsd }) else { return "No weeks" }
        let label = best.date.map(Format.weekLabel) ?? best.weekStart
        let latest = weeks.last.map { Format.usd($0.signedUsd) } ?? "none"
        return "\(weeks.count) weeks. Highest \(Format.usd(best.signedUsd)), week of \(label). Latest week \(latest)."
    }
}

/// Metrics side by side that wrap to more lines when the text is large.
struct MetricGrid<Content: View>: View {
    var minimum: CGFloat = 76
    @ViewBuilder let content: () -> Content
    @ScaledMetric(relativeTo: .caption2) private var scale: CGFloat = 1

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minimum * scale), spacing: 14, alignment: .topLeading)], alignment: .leading, spacing: 12) {
            content()
        }
    }
}
