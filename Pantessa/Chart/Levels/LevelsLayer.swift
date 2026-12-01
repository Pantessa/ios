import SwiftUI

/// Kept levels on the price pane: a violet hairline across the plot, the price in a
/// small cut-corner tag on the price axis, and at the right edge how far the last
/// price is from it ("−2.4%", neutral ink: distance to a level is not a market move).
/// Levels off the visible range show as one small marker at the top or bottom edge;
/// they never stretch the axis (`priceExtent` is nil).
struct LevelsLayer: ChartLayer, ChartAxisDrawing {
    let levels: [Level]
    let last: Double?
    /// The level being edited (moved or just pressed): drawn stronger.
    var editing: UUID? = nil
    /// Levels the live price just crossed: their tag is filled, like a tile locking.
    var locked: Set<UUID> = []
    /// The candle index where the engine draws this layer's level flags (`LevelsModel.marks`).
    var flagIndex: Double? = nil
    /// Lane polish: a level just kept draws its hairline from the axis inward (0...1).
    var drawingIn: UUID? = nil
    var drawProgress: Double = 1

    var id: String { "levels" }
    var z: Int { 5 }

    /// Size of the price tag, drawn inside the plot against the price axis.
    static let tagSize = CGSize(width: 64, height: 18)
    /// Room left of the tag for the engine's 15 pt mark flag.
    static let flagGap: CGFloat = 26

    /// Where a level's mark sits, so its flag lands just left of the tag.
    static func markIndex(viewport: ChartViewport) -> Double {
        // Lane polish: the target is the tag on the price axis, just right of the plot's edge.
        viewport.index(x: viewport.plot.maxX + 12)
    }

    func priceExtent(candles: [Candle], visible: ClosedRange<Int>) -> ClosedRange<Double>? { nil }

    func draw(_ ctx: inout GraphicsContext, viewport: ChartViewport, candles: [Candle], env: ChartEnv) {
        let plot = viewport.plot
        let hair = 1 / max(env.displayScale, 1)
        var above: [Level] = [], below: [Level] = []

        for level in levels {
            let y = viewport.y(price: level.price)
            if y < plot.minY { above.append(level); continue }
            if y > plot.maxY { below.append(level); continue }
            let strong = level.id == editing

            var line = Path()
            let grown = level.id == drawingIn ? CGFloat(min(max(drawProgress, 0), 1)) : 1
            line.move(to: CGPoint(x: plot.maxX - plot.width * grown, y: y))
            line.addLine(to: CGPoint(x: plot.maxX, y: y))
            ctx.stroke(line, with: .color(Palette.violet.opacity(strong ? 1 : 0.75)), lineWidth: strong ? 1.5 : max(hair, 0.75))

            // Lane polish: one calm object. The hairline, and just inside the plot beside the axis
            // tag, how far the live price is from it in small neutral text. The tag itself is on
            // the axis (`drawOnAxis`) and is what a finger presses and drags.
            if let last {
                let text = ctx.resolve(Text(LevelMath.distanceLabel(price: level.price, last: last))
                    .font(ChartRender.font(10)).foregroundColor(Palette.muted))
                let size = text.measure(in: CGSize(width: 120, height: 30))
                let right = plot.maxX - 6
                // Above the line, or under it when the plot's top is in the way.
                // On the far side from the live price, so it never sits on the last-price line.
                let over = level.price >= last ? y - 3 - size.height > plot.minY : y + 3 + size.height > plot.maxY
                let box = CGRect(x: right - 3 - size.width, y: over ? y - 3 - size.height : y + 3, width: size.width + 6, height: size.height)
                ctx.fill(Path(box), with: .color(Palette.background.opacity(0.85)))
                ctx.draw(text, at: CGPoint(x: right, y: box.midY), anchor: .trailing)
            }
        }

        // Off-range levels are drawn on the axis (`drawOnAxis`), pinned to its top or bottom.
        _ = (above, below)
    }

    /// The price tag ON the price axis: the last-price tag's place and shape, in violet outline
    /// (filled while it is being moved, or when the live price has just crossed it).
    func drawOnAxis(_ ctx: inout GraphicsContext, viewport: ChartViewport, axisWidth: CGFloat, fontSize fs: CGFloat, env: ChartEnv) {
        let plot = viewport.plot
        // Lane finish: off-range levels as a small violet-outline tag pinned to the top or bottom
        // of the axis: the nearest one's price, with a count when more are off on that side.
        let above = levels.filter { viewport.y(price: $0.price) < plot.minY }
        let below = levels.filter { viewport.y(price: $0.price) > plot.maxY }
        if let nearest = above.min(by: { $0.price < $1.price }) {
            edgeTag(&ctx, plot: plot, axisWidth: axisWidth, fontSize: fs, price: nearest.price, more: above.count - 1, top: true)
        }
        if let nearest = below.max(by: { $0.price < $1.price }) {
            edgeTag(&ctx, plot: plot, axisWidth: axisWidth, fontSize: fs, price: nearest.price, more: below.count - 1, top: false)
        }
        for place in tagPlaces(viewport: viewport, fontSize: fs) {
            let filled = place.filled
            let h = fs + 8
            let label = ctx.resolve(Text(Format.axisPrice(place.level.price).replacingOccurrences(of: "$", with: ""))
                .font(ChartRender.font(fs)).foregroundColor(filled ? Palette.onFill : Palette.violet))
            let w = max(axisWidth, label.measure(in: CGSize(width: 200, height: 40)).width + 10)
            let rect = CGRect(x: plot.maxX, y: place.center - h / 2, width: w, height: h)
            ctx.fill(CutCorner(cut: 4).path(in: rect), with: .color(filled ? Palette.violet : Palette.background))
            if !filled {
                ctx.stroke(CutCorner(cut: 4).path(in: rect.insetBy(dx: 0.5, dy: 0.5)), with: .color(Palette.violet), lineWidth: 1)
            }
            ctx.draw(label, at: CGPoint(x: rect.minX + 6, y: rect.midY), anchor: .leading)
        }
    }

    /// One in-range level's tag on the axis: whose it is and where its centre sits.
    struct TagPlace: Equatable {
        let level: Level
        let center: CGFloat
        /// Filled while it is being moved, or when the live price has just crossed it.
        let filled: Bool
    }

    /// Where each in-range level's tag goes (lane chart, squad ios-act). The last-price tag
    /// owns its spot on the axis: a level within a tag's height of the live price used to
    /// lose its tag behind it; now its tag steps just clear, on the level's own side of the
    /// price, so both read. The hairline stays on the level's true price. The level in hand
    /// keeps its place under the finger. Pure geometry, so the tests pin it.
    func tagPlaces(viewport: ChartViewport, fontSize fs: CGFloat) -> [TagPlace] {
        let plot = viewport.plot
        let h = fs + 8
        let anyAbove = levels.contains { viewport.y(price: $0.price) < plot.minY }
        let anyBelow = levels.contains { viewport.y(price: $0.price) > plot.maxY }
        // Clear of an off-range tag pinned to that end of the axis.
        let top = plot.minY + (anyAbove ? edgeHeight(fs) : 0), bottom = plot.maxY - (anyBelow ? edgeHeight(fs) : 0)
        let lastTagY: CGFloat? = last.flatMap { last in
            let ly = viewport.y(price: last)
            guard ly >= plot.minY - fs, ly <= plot.maxY + fs else { return nil }   // the engine's own rule
            return min(max(ly, plot.minY + fs * 0.7), plot.maxY - fs * 0.7)
        }
        var out: [TagPlace] = []
        // The level in hand first, so it keeps its tag.
        for level in levels.sorted(by: { a, _ in a.id == editing }) {
            let y = viewport.y(price: level.price)
            guard y >= plot.minY, y <= plot.maxY else { continue }
            let center = level.id == editing ? min(max(y, top + h / 2), bottom - h / 2)
                : LevelMath.tagCenter(levelY: y, lastTagY: lastTagY, height: h, levelIsAbove: last.map { level.price >= $0 } ?? true,
                                      top: top, bottom: bottom)
            // Two levels a hair apart share one tag's room: the hairline and the distance still show each.
            if out.contains(where: { abs($0.center - center) < h }) { continue }
            out.append(TagPlace(level: level, center: center, filled: level.id == editing || locked.contains(level.id)))
        }
        return out
    }

    /// The axis's own labels step aside for these (lane chart, squad ios-act): each level tag's centre.
    func axisTagCenters(viewport: ChartViewport, fontSize fs: CGFloat) -> [CGFloat] {
        tagPlaces(viewport: viewport, fontSize: fs).map(\.center)
    }

    private func edgeHeight(_ fs: CGFloat) -> CGFloat { max(fs - 1, 9) + 6 }

    /// The off-range tag: the in-range tag's shape, smaller, at the axis's top or bottom edge.
    private func edgeTag(_ ctx: inout GraphicsContext, plot: CGRect, axisWidth: CGFloat, fontSize fs: CGFloat,
                         price: Double, more: Int, top: Bool) {
        let size = max(fs - 1, 9)
        let h = edgeHeight(fs)
        let words = (top ? "▲" : "▼") + Format.axisPrice(price).replacingOccurrences(of: "$", with: "") + (more > 0 ? " +\(more)" : "")
        let label = ctx.resolve(Text(words).font(ChartRender.font(size)).foregroundColor(Palette.violet))
        let w = max(axisWidth, label.measure(in: CGSize(width: 200, height: 40)).width + 10)
        let rect = CGRect(x: plot.maxX, y: top ? plot.minY : plot.maxY - h, width: w, height: h)
        let shape = CutCorner(cut: 4).path(in: rect)
        ctx.fill(shape, with: .color(Palette.background))
        ctx.stroke(CutCorner(cut: 4).path(in: rect.insetBy(dx: 0.5, dy: 0.5)), with: .color(Palette.violet.opacity(0.8)), lineWidth: 1)
        ctx.draw(label, at: CGPoint(x: rect.minX + 5, y: rect.midY), anchor: .leading)
    }
}

/// The measure tool's box. Pure geometry.
enum MeasureGeometry {
    /// The box between two points, the same whichever way it was drawn. Uses the
    /// viewport's mapping, so a log scale is handled where the axis is.
    static func rect(from a: MeasurePoint, to b: MeasurePoint, viewport: ChartViewport) -> CGRect {
        let p0 = CGPoint(x: viewport.x(index: Double(a.index)), y: viewport.y(price: a.price))
        let p1 = CGPoint(x: viewport.x(index: Double(b.index)), y: viewport.y(price: b.price))
        return CGRect(x: min(p0.x, p1.x), y: min(p0.y, p1.y), width: abs(p1.x - p0.x), height: abs(p1.y - p0.y))
    }
}

/// The measure tool on the price pane: a neutral tinted box between the two points,
/// a violet hairline from the first point to the second, and a dot at each end.
struct MeasureLayer: ChartLayer {
    let from: MeasurePoint
    let to: MeasurePoint?

    var id: String { "measure" }
    var z: Int { 6 }

    func priceExtent(candles: [Candle], visible: ClosedRange<Int>) -> ClosedRange<Double>? { nil }

    func draw(_ ctx: inout GraphicsContext, viewport: ChartViewport, candles: [Candle], env: ChartEnv) {
        let plot = viewport.plot
        let start = CGPoint(x: viewport.x(index: Double(from.index)), y: viewport.y(price: from.price))
        ctx.clip(to: Path(plot.insetBy(dx: 0, dy: -1)))
        guard let to else {
            dot(&ctx, start)
            var guide = Path()
            guide.move(to: CGPoint(x: plot.minX, y: start.y)); guide.addLine(to: CGPoint(x: plot.maxX, y: start.y))
            ctx.stroke(guide, with: .color(Palette.violet.opacity(0.5)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            return
        }
        let end = CGPoint(x: viewport.x(index: Double(to.index)), y: viewport.y(price: to.price))
        var rect = MeasureGeometry.rect(from: from, to: to, viewport: viewport)
        if rect.width < 2 { rect = rect.insetBy(dx: -viewport.slotWidth / 2, dy: 0) }
        ctx.fill(Path(rect), with: .color(Palette.text.opacity(0.08)))
        ctx.stroke(Path(rect), with: .color(Palette.muted.opacity(0.6)), lineWidth: 0.75)
        var diagonal = Path()
        diagonal.move(to: start); diagonal.addLine(to: end)
        ctx.stroke(diagonal, with: .color(Palette.violet), lineWidth: 1.25)
        dot(&ctx, start)
        dot(&ctx, end)
    }

    private func dot(_ ctx: inout GraphicsContext, _ p: CGPoint) {
        let r: CGFloat = 4
        let square = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
        ctx.fill(Path(square), with: .color(Palette.violet))
    }
}
