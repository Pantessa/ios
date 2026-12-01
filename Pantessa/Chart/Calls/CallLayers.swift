import SwiftUI

// Lane calls (squad ios-chart, 2026-11-30): the call pins and "what the price did next".

/// The colour of a verdict. Market green and red only for "called it" and "missed";
/// the other two are neutral. Never violet or magenta.
enum CallInk {
    static func color(_ verdict: CallVerdict) -> Color {
        switch verdict {
        case .right: return Palette.up
        case .wrong: return Palette.down
        case .flat, .open: return Palette.muted
        }
    }
}

/// The pins are the engine's marks: pass `CallPin.mark` to `ChartCanvas(marks:)` and the engine
/// draws each as its flag (green tick for called it, red cross for missed, a neutral dot for no
/// real move / too early, the same size: a miss is as visible as a hit) and hit-tests it.
/// This layer adds what a flag cannot say, beside the engine's flag (`ChartRender.flagCenter`),
/// for the SAME pins the marks came from (so the two always agree): a stack's count with a split bar of what is inside
/// (called it / missed / the rest, in proportion), a ring on the selected call or opened stack,
/// and a hollow dot on a call a viewer added (shown, never counted).
struct CallPinsLayer: ChartLayer {
    /// The pins whose `mark`s went to the engine.
    let pins: [CallPin]
    var selected: String?
    /// The id of an opened stack (its list is showing).
    var openStack: String?
    var id: String { "calls.pins" }
    var z: Int { 20 }

    func priceExtent(candles: [Candle], visible: ClosedRange<Int>) -> ClosedRange<Double>? { nil }

    func draw(_ ctx: inout GraphicsContext, viewport: ChartViewport, candles: [Candle], env: ChartEnv) {
        let visible = viewport.visibleIndices
        let side = ChartRender.flagSide
        // Lane screen (round 2) edit: the engine spreads overlapping flags sideways, so the ring and
        // the count follow `flagCenters` (the calls' marks go to the engine first, in this order).
        let centers = ChartRender.flagCenters(pins.map(\.mark), viewport: viewport)
        for (i, pin) in pins.enumerated() where visible.contains(pin.index) {
            let c = centers[i]
            let isSelected = (!pin.isStack && pin.members[0].call.postId == selected) || pin.id == openStack
            let fw = ChartRender.flagWidth(for: pin.mark)
            if isSelected {
                let ring = CGRect(x: c.x - fw / 2 - 2.5, y: c.y - side / 2 - 2.5, width: fw + 5, height: side + 5)
                ctx.stroke(CutCorner(cut: 5.5).path(in: ring), with: .color(Palette.text), lineWidth: 1.5)
            }
            if pin.isStack {
                // Lane polish: the count is inside the engine's flag; what is inside the stack
                // (called it / missed / the rest, in proportion) is one thin bar on the flag's far side.
                let w = fw - 2
                var bx = c.x - w / 2
                let below = pin.mark.placement == .below && c.y > viewport.y(price: pin.mark.price)
                let barY = below ? c.y + side / 2 + (isSelected ? 4 : 1.5) : c.y - side / 2 - (isSelected ? 6 : 3.5)
                for v in [CallVerdict.right, .wrong, .flat, .open] {
                    let n = pin.members.filter { $0.call.verdict == v }.count
                    guard n > 0 else { continue }
                    let part = w * CGFloat(n) / CGFloat(pin.count)
                    ctx.fill(Path(CGRect(x: bx, y: barY, width: part, height: 2)), with: .color(CallInk.color(v)))
                    bx += part
                }
            } else if pin.members[0].call.wasAdded {
                ctx.stroke(Path(ellipseIn: CGRect(x: c.x + side / 2 - 1, y: c.y - side / 2 - 5, width: 6, height: 6)),
                           with: .color(Palette.muted), lineWidth: 1)
            }
        }
    }
}

/// "What the price did next" for the ONE selected call: from the call's candle to the candle
/// it was judged on (or to the latest candle while it is still open), a hairline at the price
/// when it was posted and the region between that price and where price went. Tinted market
/// green for a call that was right, red for one that was wrong, neutral otherwise. The judged
/// move is the route's number, printed small in mono.
struct CallOutcomeLayer: ChartLayer {
    let outcome: CallOutcome
    /// The region and lines draw under the candles (context; the candles stay readable); the
    /// move's label draws over them. Mount both: `CallOutcomeLayer.pair(outcome)`.
    var label = false
    /// Lane polish: 0...1 while the region grows from the call's candle forward (1 = at rest).
    var progress: Double = 1
    var id: String { label ? "calls.outcome.label" : "calls.outcome" }
    var z: Int { label ? 15 : -5 }

    static func pair(_ outcome: CallOutcome) -> [any ChartLayer] {
        [CallOutcomeLayer(outcome: outcome), CallOutcomeLayer(outcome: outcome, label: true)]
    }

    func priceExtent(candles: [Candle], visible: ClosedRange<Int>) -> ClosedRange<Double>? {
        guard visible.overlaps(outcome.startIndex...outcome.endIndex) else { return nil }
        return min(outcome.startPrice, outcome.endPrice)...max(outcome.startPrice, outcome.endPrice)
    }

    func draw(_ ctx: inout GraphicsContext, viewport: ChartViewport, candles: [Candle], env: ChartEnv) {
        let ink = CallInk.color(outcome.verdict)
        let half = viewport.slotWidth / 2
        let x0 = viewport.x(index: Double(outcome.startIndex)) - half
        let fullX1 = viewport.x(index: Double(outcome.endIndex)) + half
        let x1 = x0 + (fullX1 - x0) * CGFloat(min(max(progress, 0), 1))
        let y0 = viewport.y(price: outcome.startPrice)
        let y1 = viewport.y(price: outcome.endPrice)
        if label { if progress >= 1 { drawLabel(&ctx, viewport: viewport, x1: x1, y0: y0, y1: y1, ink: ink) }; return }
        let region = CGRect(x: x0, y: min(y0, y1), width: max(1, x1 - x0), height: max(1, abs(y1 - y0)))
        ctx.fill(Path(region), with: .color(ink.opacity(env.colorScheme == .dark ? 0.16 : 0.12)))
        // The price when it was posted.
        var posted = Path()
        posted.move(to: CGPoint(x: x0, y: y0))
        posted.addLine(to: CGPoint(x: x1, y: y0))
        ctx.stroke(posted, with: .color(Palette.text.opacity(0.75)), lineWidth: 1)
        // Where it was judged.
        var judged = Path()
        judged.move(to: CGPoint(x: x0, y: y1))
        judged.addLine(to: CGPoint(x: x1, y: y1))
        ctx.stroke(judged, with: .color(ink), style: StrokeStyle(lineWidth: 1, dash: outcome.reachesLatest ? [3, 3] : []))
    }

    private func drawLabel(_ ctx: inout GraphicsContext, viewport: ChartViewport, x1: CGFloat, y0: CGFloat, y1: CGFloat, ink: Color) {
        // The judged move, at the far end, outside the region.
        let words = CallWords.move(outcome.move) + (outcome.verdict == .open ? " so far" : " in 30d")
        let label = ctx.resolve(Text(words).font(.mono(.caption2, weight: .semibold)).foregroundStyle(ink))
        let size = label.measure(in: CGSize(width: 200, height: 40))
        let up = y1 < y0
        var at = CGPoint(x: min(x1, viewport.plot.maxX - 4) - size.width / 2 - 2,
                         y: up ? y1 - size.height / 2 - 3 : y1 + size.height / 2 + 3)
        at.x = max(viewport.plot.minX + size.width / 2 + 2, at.x)
        let plate = CGRect(x: at.x - size.width / 2 - 3, y: at.y - size.height / 2 - 1, width: size.width + 6, height: size.height + 2)
        ctx.fill(Path(plate), with: .color(Palette.background))
        ctx.draw(label, at: at)
    }
}
