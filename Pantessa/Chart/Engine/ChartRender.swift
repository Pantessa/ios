import SwiftUI

/// Everything one canvas draw needs, captured by value.
struct ChartFrame {
    let candles: [Candle]
    let viewport: ChartViewport
    let layout: ChartLayout
    let layers: [any ChartLayer]     // sorted by z
    let panes: [any ChartPane]
    let marks: [ChartMark]
    let cross: CrossState?
    let timeTicks: [ChartAxis.TimeTick]
    let dayReference: Double?
    /// The screen's own day change (sign = colour), preferred over `dayReference`.
    let dayChange: Double?
    /// The latest price: the live quote when the screen passes one, else the last close.
    let lastPrice: Double?
    /// The venue's own price decimals for the axis tags (nil: follow the grid).
    var priceDecimals: Int? = nil
    let timeframe: Timeframe
    let env: ChartEnv
}

/// Draws the chart into a `GraphicsContext`. Only the visible slice is touched.
enum ChartRender {
    static func font(_ size: CGFloat) -> Font {
        _ = KitFonts.registered
        return .custom(KitFonts.mono, fixedSize: size)
    }

    /// The advance of one Geist Mono character at that size (every glyph is this wide).
    static func charWidth(_ size: CGFloat) -> CGFloat {
        if let cached = charWidths[size] { return cached }
        _ = KitFonts.registered
        let font = UIFont(name: KitFonts.mono, size: size) ?? .monospacedSystemFont(ofSize: size, weight: .regular)
        let w = ("0" as NSString).size(withAttributes: [.font: font]).width
        charWidths[size] = w
        return w
    }

    private static var charWidths: [CGFloat: CGFloat] = [:]

    static func draw(_ ctx: inout GraphicsContext, _ f: ChartFrame) {
        let v = f.viewport
        let plot = f.layout.plot
        let px = 1 / max(f.env.displayScale, 1)
        let fs = f.layout.fontSize
        let font = font(fs)
        guard !f.candles.isEmpty else { return }
        let vis = v.visibleIndices

        // Price grid.
        let target = max(2, Int(plot.height / (fs * 3.6)))
        let step = ChartAxis.niceStep(span: v.priceRange.upperBound - v.priceRange.lowerBound, target: target)
        let prices = v.scale == .log
            ? ChartAxis.logTicks(viewport: v, target: target, minGap: fs * 2.6)
            : ChartAxis.priceTicks(range: v.priceRange, step: step)
        let labelStep = v.scale == .log ? ChartAxis.labelStep(prices, fallback: step) : step
        var grid = Path()
        for p in prices {
            let y = snap(v.y(price: p), px)
            guard y > plot.minY + fs * 0.6, y < plot.maxY - 1 else { continue }
            grid.addRect(CGRect(x: plot.minX, y: y, width: plot.width, height: px))
        }
        // Time grid, through the price pane and every pane under it.
        let gridBottom = f.layout.panes.last?.maxY ?? plot.maxY
        for t in f.timeTicks where t.index >= vis.lowerBound - 1 && t.index <= vis.upperBound + 1 {
            let x = snap(v.x(index: Double(t.index)), px)
            guard x > plot.minX, x < plot.maxX else { continue }
            grid.addRect(CGRect(x: x, y: plot.minY, width: px, height: gridBottom - plot.minY))
        }
        ctx.fill(grid, with: .color(Palette.hairline))

        // The held candle's column.
        if let c = f.cross {
            let x = v.x(index: Double(c.index))
            ctx.fill(Path(CGRect(x: x - v.slotWidth / 2, y: plot.minY, width: v.slotWidth, height: gridBottom - plot.minY)),
                     with: .color(Palette.violet.opacity(0.10)))
        }

        // Layers under the candles.
        drawLayers(&ctx, f, below: true)

        // Candles.
        ctx.drawLayer { c in
            c.clip(to: Path(plot))
            drawCandles(&c, f, px: px)
        }

        // Last price: a dashed hairline in the day's colour.
        let lastPrice = f.lastPrice ?? f.candles[f.candles.count - 1].c
        let dayColor: Color = {
            if let d = f.dayChange { return Palette.change(d) }
            guard let ref = f.dayReference else { return Palette.muted }
            return lastPrice > ref ? Palette.up : lastPrice < ref ? Palette.down : Palette.muted
        }()
        let lastY = snap(v.y(price: lastPrice), px)
        if lastY >= plot.minY, lastY <= plot.maxY {
            var dash = Path()
            dash.move(to: CGPoint(x: plot.minX, y: lastY + px / 2))
            dash.addLine(to: CGPoint(x: plot.maxX, y: lastY + px / 2))
            ctx.stroke(dash, with: .color(dayColor.opacity(0.75)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        }

        // Layers over the candles, then marks.
        drawLayers(&ctx, f, below: false)
        ctx.drawLayer { c in
            c.clip(to: Path(plot.insetBy(dx: 0, dy: -6)))
            let centers = flagCenters(f.marks, viewport: v)
            for (m, center) in zip(f.marks, centers) { drawMark(&c, m, v, center: center) }
        }

        // Panes.
        for (pane, rect) in zip(f.panes, f.layout.panes) {
            ctx.fill(Path(CGRect(x: 0, y: rect.minY, width: f.layout.size.width, height: px)), with: .color(Palette.line))
            ctx.drawLayer { c in
                c.clip(to: Path(rect))
                pane.draw(&c, viewport: v, rect: rect, candles: f.candles, env: f.env)
            }
            let at = f.cross?.index ?? (f.candles.count - 1)
            var title = Text(pane.title.uppercased()).font(font).foregroundColor(Palette.label)
            if let r = pane.readout(at: at, candles: f.candles) {
                title = title + Text("  " + r).font(font).foregroundColor(f.cross != nil ? Palette.violet : Palette.text)
            }
            ctx.draw(title, at: CGPoint(x: rect.minX + 6, y: rect.minY + 4), anchor: .topLeading)
        }

        // Axes: a hairline between the plot and the price labels, and under the panes.
        let axisX = plot.maxX
        ctx.fill(Path(CGRect(x: axisX, y: plot.minY, width: px, height: gridBottom - plot.minY)), with: .color(Palette.line))
        ctx.fill(Path(CGRect(x: 0, y: gridBottom, width: f.layout.size.width, height: px)), with: .color(Palette.line))

        // Price labels.
        let labelX = axisX + 6
        // Lane chart (squad ios-act): a layer's own tags on the axis (kept levels) own their spots too.
        let layerTags = f.layers.flatMap { ($0 as? ChartAxisDrawing)?.axisTagCenters(viewport: v, fontSize: fs) ?? [] }
        for p in prices {
            let y = v.y(price: p)
            guard y > plot.minY + fs * 0.6, y < plot.maxY - fs * 0.6 else { continue }
            if abs(y - lastY) < fs * 1.3 { continue }   // the last-price tag owns that spot
            if layerTags.contains(where: { abs(y - $0) < fs * 1.3 }) { continue }
            if let c = f.cross, plot.contains(c.location), abs(y - c.location.y) < fs * 1.3 { continue }
            ctx.draw(Text(ChartAxis.priceLabel(p, step: labelStep)).font(font).foregroundColor(Palette.label),
                     at: CGPoint(x: labelX, y: y), anchor: .leading)
        }

        // Time labels.
        let timeY = f.layout.timeAxis.midY
        // The crosshair's time tag, where `drawCross` will put it (clamped inside the plot).
        let crossTag: ClosedRange<CGFloat>? = f.cross.map { c in
            let w = CGFloat(Format.candleTime(f.candles[c.index].date, timeframe: f.timeframe).count) * charWidth(fs) + 12
            let cx = min(max(v.x(index: Double(c.index)), w / 2), plot.maxX - w / 2)
            return (cx - w / 2 - 6)...(cx + w / 2 + 6)
        }
        for t in f.timeTicks where t.index >= vis.lowerBound - 2 && t.index <= vis.upperBound + 2 {
            let x = v.x(index: Double(t.index))
            let w = CGFloat(t.text.count) * charWidth(fs)
            guard x - w / 2 >= 0, x + w / 2 <= plot.maxX else { continue }
            if let crossTag, crossTag.overlaps((x - w / 2)...(x + w / 2)) { continue }
            let strong: ChartAxis.Rank = f.timeframe.isCalendarFold ? .year
                : f.timeframe == .d1 || f.timeframe == .h4 ? .month : .day
            let weight: Color = t.rank >= strong ? Palette.text.opacity(0.85) : Palette.label
            ctx.draw(Text(t.text).font(font).foregroundColor(weight), at: CGPoint(x: x, y: timeY), anchor: .center)
        }

        // Lane polish: layers that own a tag on the price axis (a kept level) draw it here,
        // unclipped, under the last-price tag.
        for layer in f.layers {
            (layer as? ChartAxisDrawing)?.drawOnAxis(&ctx, viewport: v, axisWidth: f.layout.axisWidth, fontSize: fs, env: f.env)
        }

        // Last-price tag.
        let crossCovers = f.cross.map { plot.contains($0.location) && abs($0.location.y - lastY) < fs + 8 } ?? false
        if lastY >= plot.minY - fs, lastY <= plot.maxY + fs, !crossCovers {
            let y = min(max(lastY, plot.minY + fs * 0.7), plot.maxY - fs * 0.7)
            tag(&ctx, ChartAxis.tagLabel(lastPrice, step: step, decimals: f.priceDecimals), at: CGPoint(x: axisX, y: y), fill: dayColor,
                ink: Palette.onFill, font: font, fs: fs, width: f.layout.axisWidth)
        }

        // Crosshair.
        if let c = f.cross { drawCross(&ctx, c, f, step: step, font: font, fs: fs, px: px, bottom: gridBottom) }
    }

    // MARK: Candles

    static func drawCandles(_ ctx: inout GraphicsContext, _ f: ChartFrame, px: CGFloat) {
        let v = f.viewport
        let slot = v.slotWidth
        // Bodies: about 76% of the slot when there is room, leaving at least one pixel between
        // candles; below ~2 points they become plain high-low bars.
        let gap = max(px, slot * 0.24)
        var body = floor((slot - gap) / px) * px
        let bars = body < 2
        if !bars, Int((body / px).rounded()) % 2 == 0 { body -= px }   // odd pixel width centres the wick
        let wick = bars ? max(px, min(1, floor(slot * 0.6 / px) * px)) : (slot >= 6 ? max(px, min(1, 3 * px)) : px)
        var up = Path(), down = Path()
        for i in v.visibleIndices {
            let c = f.candles[i]
            let x = snap(v.x(index: Double(i)), px)
            let yh = v.y(price: c.h), yl = v.y(price: c.l)
            var r = Path()
            r.addRect(CGRect(x: x - wick / 2, y: yh, width: wick, height: max(yl - yh, px)))
            if !bars {
                let yo = v.y(price: c.o), yc = v.y(price: c.c)
                var top = snap(min(yo, yc), px), bottom = snap(max(yo, yc), px)
                if bottom - top < 1 {   // a doji still shows a one-point body
                    let mid = (top + bottom) / 2
                    top = snap(mid - 0.5, px); bottom = top + 1
                }
                r.addRect(CGRect(x: x - body / 2, y: top, width: body, height: bottom - top))
            }
            if c.isUp { up.addPath(r) } else { down.addPath(r) }
        }
        ctx.fill(up, with: .color(Palette.up))
        ctx.fill(down, with: .color(Palette.down))
    }

    // MARK: Layers

    static func drawLayers(_ ctx: inout GraphicsContext, _ f: ChartFrame, below: Bool) {
        for layer in f.layers where (layer.z < 0) == below {
            ctx.drawLayer { c in
                c.clip(to: Path(f.layout.plot))
                layer.draw(&c, viewport: f.viewport, candles: f.candles, env: f.env)
            }
        }
    }

    // MARK: Marks

    static let flagSide: CGFloat = 15

    static func markColor(_ kind: String) -> Color {
        switch kind {
        case "hit": return Palette.up
        case "miss": return Palette.down
        case "level": return Palette.violet
        case "stack": return Palette.text
        default: return Palette.muted
        }
    }

    /// The centre of a mark's flag: on its side of the price point (above by default), flipped
    /// when that side would leave the plot.
    /// How far right of the plot's edge an edge-anchored mark's centre sits (on the axis tag).
    static let trailingEdgeInset: CGFloat = 12

    static func flagCenter(for m: ChartMark, viewport v: ChartViewport) -> CGPoint {
        // Lane finish: an edge-anchored mark sits a fixed distance right of the plot, in points,
        // whatever the candles are doing (a level's tag on the price axis).
        let x = m.anchor == .trailingEdge ? v.plot.maxX + trailingEdgeInset : v.x(index: m.index)
        let p = CGPoint(x: x, y: v.y(price: m.price))
        // Lane polish: a level's target is its tag on the price axis, at the price itself.
        if m.kind == "level" || m.anchor == .trailingEdge { return p }
        let above = p.y - 7 - flagSide / 2, below = p.y + 7 + flagSide / 2
        let y: CGFloat
        if m.placement == .below {
            y = below + flagSide / 2 > v.plot.maxY ? above : below
        } else {
            y = above - flagSide / 2 < v.plot.minY ? below : above
        }
        return CGPoint(x: p.x, y: y)
    }

    /// Width of a flag: square, wider for a stack's two- or three-digit count.
    static func flagWidth(for m: ChartMark) -> CGFloat {
        guard m.kind == "stack", let n = m.count else { return flagSide }
        return max(flagSide, CGFloat(String(n).count) * 6.5 + 7)
    }

    /// Every mark's flag centre, with flags that would overlap (a selected call beside a stack,
    /// two levels a hair apart) moved sideways, later ones to the left of earlier ones, so each
    /// keeps its own target. The stems still point at the true price. Owners drawing around a
    /// flag (a selection ring) should use this rather than `flagCenter` when marks can be close.
    static func flagCenters(_ marks: [ChartMark], viewport v: ChartViewport) -> [CGPoint] {
        var out: [CGPoint] = []
        var widths: [CGFloat] = []
        for m in marks {
            var c = flagCenter(for: m, viewport: v)
            let w = flagWidth(for: m)
            var moved = true, guardCount = 0
            while moved, guardCount < marks.count + 1 {
                moved = false
                guardCount += 1
                for (j, o) in out.enumerated() {
                    let needX = (w + widths[j]) / 2 + 3
                    if abs(o.x - c.x) < needX, abs(o.y - c.y) < flagSide + 3 {
                        c.x = o.x - needX
                        moved = true
                    }
                }
            }
            out.append(c)
            widths.append(w)
        }
        return out
    }

    static func drawMark(_ ctx: inout GraphicsContext, _ m: ChartMark, _ v: ChartViewport) {
        drawMark(&ctx, m, v, center: flagCenter(for: m, viewport: v))
    }

    /// Lane polish: flags are quiet. A hairline-outlined cut square on the ground colour, the
    /// verdict's glyph (or a stack's count) inside in ink, a hairline stem to the price. The
    /// candles stay the loudest thing in the plot; a miss is drawn exactly as a hit is.
    static func drawMark(_ ctx: inout GraphicsContext, _ m: ChartMark, _ v: ChartViewport, center c: CGPoint) {
        // A level is drawn by its own layer (hairline + axis tag); the mark is only its target.
        if m.kind == "level" { return }
        let color = markColor(m.kind)
        let stack = m.kind == "stack"
        let p = CGPoint(x: v.x(index: m.index), y: v.y(price: m.price))
        guard p.x > v.plot.minX - flagSide, p.x < v.plot.maxX + flagSide else { return }
        let s = flagSide - 2
        let outline = stack ? Palette.label : color
        var stem = Path()
        stem.move(to: p)
        stem.addLine(to: CGPoint(x: c.x, y: c.y + (c.y < p.y ? s / 2 : -s / 2)))
        ctx.stroke(stem, with: .color(outline.opacity(0.7)), lineWidth: 0.75)
        let fw = flagWidth(for: m) - 2
        let r = CGRect(x: c.x - fw / 2, y: c.y - s / 2, width: fw, height: s)
        let flag = CutCorner(cut: 3.5).path(in: r)
        ctx.fill(flag, with: .color(Palette.background))
        ctx.stroke(CutCorner(cut: 3.5).path(in: r.insetBy(dx: 0.5, dy: 0.5)), with: .color(outline), lineWidth: 1)
        var g = Path()
        let k = s * 0.2
        switch m.kind {
        case "hit":
            g.move(to: CGPoint(x: c.x - k * 1.3, y: c.y))
            g.addLine(to: CGPoint(x: c.x - k * 0.3, y: c.y + k))
            g.addLine(to: CGPoint(x: c.x + k * 1.4, y: c.y - k * 1.1))
        case "miss":
            g.move(to: CGPoint(x: c.x - k, y: c.y - k)); g.addLine(to: CGPoint(x: c.x + k, y: c.y + k))
            g.move(to: CGPoint(x: c.x + k, y: c.y - k)); g.addLine(to: CGPoint(x: c.x - k, y: c.y + k))
        case "stack":
            let n = m.count.map(String.init) ?? "+"
            ctx.draw(Text(n).font(.custom(KitFonts.mono, fixedSize: 9.5)).foregroundColor(Palette.text),
                     at: c, anchor: .center)
            return
        default:
            g.addRect(CGRect(x: c.x - 1.5, y: c.y - 1.5, width: 3, height: 3))
        }
        ctx.stroke(g, with: .color(color), style: StrokeStyle(lineWidth: 1.4, lineCap: .square))
    }

    // MARK: Crosshair

    static func drawCross(_ ctx: inout GraphicsContext, _ c: CrossState, _ f: ChartFrame, step: Double,
                          font: Font, fs: CGFloat, px: CGFloat, bottom: CGFloat) {
        let v = f.viewport
        let plot = f.layout.plot
        let x = snap(v.x(index: Double(c.index)), px)
        let violet = Palette.violet
        ctx.fill(Path(CGRect(x: x - px, y: plot.minY, width: 1, height: bottom - plot.minY)), with: .color(violet))
        if plot.contains(c.location) {
            let y = snap(c.location.y, px)
            let h: CGFloat = c.armed ? 2 : 1
            ctx.fill(Path(CGRect(x: plot.minX, y: y - h / 2, width: plot.width, height: h)), with: .color(violet))
            if c.armed {
                ctx.stroke(Path(ellipseIn: CGRect(x: x - 6, y: y - 6, width: 12, height: 12)), with: .color(violet), lineWidth: 2)
            }
            tag(&ctx, ChartAxis.tagLabel(v.price(y: c.location.y), step: step, decimals: f.priceDecimals), at: CGPoint(x: plot.maxX, y: y),
                fill: violet, ink: Palette.onFill, font: font, fs: fs, width: f.layout.axisWidth)
        }
        // Time tag at the bottom.
        let text = Format.candleTime(f.candles[c.index].date, timeframe: f.timeframe)
        let resolved = ctx.resolve(Text(text).font(font).foregroundColor(Palette.onFill))
        let size = resolved.measure(in: CGSize(width: 400, height: 100))
        let w = size.width + 12
        let cx = min(max(x, w / 2), plot.maxX - w / 2)
        let r = CGRect(x: cx - w / 2, y: f.layout.timeAxis.minY + 1, width: w, height: f.layout.timeAxis.height - 2)
        ctx.fill(CutCorner(cut: 4).path(in: r), with: .color(violet))
        ctx.draw(resolved, at: CGPoint(x: r.midX, y: r.midY), anchor: .center)
    }

    /// A filled price tag on the axis, its pointed side touching the plot.
    static func tag(_ ctx: inout GraphicsContext, _ text: String, at p: CGPoint, fill: Color, ink: Color,
                    font: Font, fs: CGFloat, width: CGFloat) {
        let resolved = ctx.resolve(Text(text).font(font).foregroundColor(ink))
        let size = resolved.measure(in: CGSize(width: 400, height: 100))
        let h = fs + 8
        let w = max(width, size.width + 10)
        let r = CGRect(x: p.x, y: p.y - h / 2, width: w, height: h)
        ctx.fill(CutCorner(cut: 4).path(in: r), with: .color(fill))
        ctx.draw(resolved, at: CGPoint(x: r.minX + 6, y: r.midY), anchor: .leading)
    }

    @inline(__always) static func snap(_ v: CGFloat, _ px: CGFloat) -> CGFloat { (v / px).rounded() * px }
}
