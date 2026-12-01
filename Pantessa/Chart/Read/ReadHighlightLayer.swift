import SwiftUI

/// Marks on the chart what a tapped read fact refers to, in neutral ink (never market green
/// or red, never violet): a frame round one candle, a hairline at a high or low with its
/// label, or a light band behind a run of candles. Draws nothing when `highlight` is nil.
struct ReadHighlightLayer: ChartLayer {
    let highlight: ReadHighlight?

    var id: String { "read-highlight" }
    /// A band sits under the candles; frames and lines are drawn over them.
    var z: Int {
        if case .span = highlight { return -1 }
        return 5
    }

    func priceExtent(candles: [Candle], visible: ClosedRange<Int>) -> ClosedRange<Double>? {
        // A high or low line must be on screen even when it lies outside the visible slice.
        if case .level(let price, _) = highlight, price.isFinite, price > 0 { return price...price }
        return nil
    }

    func draw(_ ctx: inout GraphicsContext, viewport: ChartViewport, candles: [Candle], env: ChartEnv) {
        guard let highlight else { return }
        let ink = env.colorScheme == .dark ? Color.white : Color(white: 0.06)
        let hair = 1 / max(env.displayScale, 1)
        switch highlight {
        case .candle(let index):
            guard candles.indices.contains(index) else { return }
            let c = candles[index]
            let x = viewport.x(index: Double(index))
            let w = max(viewport.slotWidth * 0.9, 6)
            let top = viewport.y(price: c.h) - 4, bottom = viewport.y(price: c.l) + 4
            let rect = CGRect(x: x - w / 2, y: min(top, bottom), width: w, height: abs(bottom - top))
            ctx.stroke(Path(rect), with: .color(ink.opacity(0.85)), lineWidth: max(hair, 1))
        case .level(let price, let label):
            let y = viewport.y(price: price)
            guard y.isFinite else { return }
            var line = Path()
            line.move(to: CGPoint(x: viewport.plot.minX, y: y))
            line.addLine(to: CGPoint(x: viewport.plot.maxX, y: y))
            ctx.stroke(line, with: .color(ink.opacity(0.7)), style: StrokeStyle(lineWidth: max(hair, 0.5), dash: [2, 3]))
            let text = Text("\(label) \(Format.axisPrice(price))")
                .font(.mono(.caption2))
                .foregroundColor(ink.opacity(0.85))
            ctx.draw(text, at: CGPoint(x: viewport.plot.minX + 6, y: y - 3), anchor: .bottomLeading)
        case .span(let range):
            guard !candles.isEmpty else { return }
            let lo = max(0, range.lowerBound), hi = min(candles.count - 1, range.upperBound)
            guard lo <= hi else { return }
            let x0 = viewport.x(index: Double(lo)) - viewport.slotWidth / 2
            let x1 = viewport.x(index: Double(hi)) + viewport.slotWidth / 2
            let rect = CGRect(x: x0, y: viewport.plot.minY, width: max(x1 - x0, 1), height: viewport.plot.height)
            ctx.fill(Path(rect), with: .color(ink.opacity(0.07)))
        }
    }
}
