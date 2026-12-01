#if DEBUG
import SwiftUI

/// `-chartDemo layers`: one sample of each extension point, built only on the engine's
/// contract, so other lanes can see a layer, a pane and marks working. Debug builds only.
enum ChartDemo {
    static var isOn: Bool { DebugLaunch.chartDemo == "layers" }

    static func layers() -> [any ChartLayer] { [DemoAverageLayer(period: 20)] }
    static func panes() -> [any ChartPane] { [DemoVolumePane()] }

    static func marks(_ candles: [Candle]) -> [ChartMark] {
        guard candles.count > 40 else { return [] }
        let n = candles.count
        return [
            ChartMark(id: "demo-hit", index: Double(n - 35), price: candles[n - 35].h, kind: "hit"),
            ChartMark(id: "demo-miss", index: Double(n - 22), price: candles[n - 22].h, kind: "miss"),
            ChartMark(id: "demo-open", index: Double(n - 8), price: candles[n - 8].h, kind: "open"),
            ChartMark(id: "demo-below", index: Double(n - 28), price: candles[n - 28].l, kind: "hit", placement: .below),
            ChartMark(id: "demo-stack", index: Double(n - 45), price: candles[n - 45].h, kind: "stack", count: 12),
            // A selected call landing on the stack: the engine sets the two flags side by side.
            ChartMark(id: "demo-close", index: Double(n - 45), price: candles[n - 45].h, kind: "hit"),
            ChartMark(id: "demo-level", index: Double(n - 1), price: candles[n - 15].l, kind: "level"),
        ]
    }
}

/// A sample layer: the 20-candle simple average as a hairline.
struct DemoAverageLayer: ChartLayer {
    let period: Int
    var id: String { "sma\(period)" }
    var z: Int { 1 }

    func value(at i: Int, _ candles: [Candle]) -> Double? {
        guard i >= period - 1, i < candles.count else { return nil }
        var sum = 0.0
        for j in (i - period + 1)...i { sum += candles[j].c }
        return sum / Double(period)
    }

    func priceExtent(candles: [Candle], visible: ClosedRange<Int>) -> ClosedRange<Double>? {
        let values = visible.compactMap { value(at: $0, candles) }
        guard let lo = values.min(), let hi = values.max() else { return nil }
        return lo...hi
    }

    func draw(_ ctx: inout GraphicsContext, viewport: ChartViewport, candles: [Candle], env: ChartEnv) {
        var path = Path()
        var started = false
        let r = viewport.visibleIndices
        for i in max(0, r.lowerBound - 1)...r.upperBound {
            guard let v = value(at: i, candles) else { continue }
            let p = CGPoint(x: viewport.x(index: Double(i)), y: viewport.y(price: v))
            if started { path.addLine(to: p) } else { path.move(to: p); started = true }
        }
        ctx.stroke(path, with: .color(Palette.magenta.opacity(0.85)), lineWidth: 1.25)
    }
}

/// A sample pane: volume bars in the candle's colour.
struct DemoVolumePane: ChartPane {
    var id: String { "volume" }
    var title: String { "Vol" }
    var height: CGFloat { 64 }

    func draw(_ ctx: inout GraphicsContext, viewport: ChartViewport, rect: CGRect, candles: [Candle], env: ChartEnv) {
        let r = viewport.visibleIndices
        guard let top = candles[r].map(\.v).max(), top > 0 else { return }
        let w = max(1 / env.displayScale, viewport.slotWidth * 0.7)
        let floorY = rect.maxY - 2, room = rect.height - 20
        var up = Path(), down = Path()
        for i in r {
            let h = CGFloat(candles[i].v / top) * room
            let rr = CGRect(x: viewport.x(index: Double(i)) - w / 2, y: floorY - h, width: w, height: h)
            if candles[i].isUp { up.addRect(rr) } else { down.addRect(rr) }
        }
        ctx.fill(up, with: .color(Palette.up.opacity(0.45)))
        ctx.fill(down, with: .color(Palette.down.opacity(0.45)))
    }

    func readout(at index: Int, candles: [Candle]) -> String? {
        candles.indices.contains(index) ? Format.volume(candles[index].v) : nil
    }
}
#endif
