import SwiftUI

// Strips under the price pane (lane studies): volume and RSI. Both share the price pane's x
// axis through the viewport, so a bar sits exactly under its candle.

/// Volume bars in the candle's own market colour at reduced strength, with a 20-candle
/// volume average. Scaled to the tallest bar in view. The unit is the feed's: crypto feeds
/// count the coin (ETH), stock feeds count shares.
struct VolumeStudyPane: ChartPane {
    /// What the feed's volume counts: the base symbol ("ETH", "AAPL"). Empty = no unit shown.
    let unit: String
    let averagePeriod: Int
    var height: CGFloat

    private let cache = StudySeriesCache()

    init(unit: String, averagePeriod: Int = 20, height: CGFloat = 64) {
        self.unit = unit
        self.averagePeriod = averagePeriod
        self.height = height
    }

    var id: String { "study.vol" }
    var title: String { "VOL" }

    /// Bars at this strength of the market colour, so they never shout over the candles.
    static let barOpacity: Double = 0.42
    /// Share of a candle slot a bar fills.
    static let barFill: CGFloat = 0.62

    func average(_ candles: [Candle]) -> [Double?] {
        cache.series(for: candles) { [averagePeriod] in StudyMath.volumeAverage($0, period: averagePeriod) }
    }

    /// The y of a volume in this pane, scaled so `peak` touches the top (with 4pt of air).
    static func y(_ volume: Double, peak: Double, rect: CGRect) -> CGFloat {
        guard peak > 0, volume.isFinite, volume > 0 else { return rect.maxY }
        let usable = max(rect.height - 4, 1)
        return rect.maxY - CGFloat(min(volume / peak, 1)) * usable
    }

    func draw(_ ctx: inout GraphicsContext, viewport: ChartViewport, rect: CGRect, candles: [Candle], env: ChartEnv) {
        guard !candles.isEmpty else { return }
        let vis = viewport.visibleIndices
        let lo = max(0, vis.lowerBound - 1), hi = min(candles.count - 1, vis.upperBound + 1)
        guard lo <= hi else { return }
        let avg = average(candles)
        let peak = (lo...hi).map { max(candles[$0].v.isFinite ? candles[$0].v : 0, 0) }.max() ?? 0
        guard peak > 0 else { return }
        var g = ctx
        g.clip(to: Path(rect))
        let w = max(1 / max(env.displayScale, 1), viewport.slotWidth * Self.barFill)
        var up = Path(), down = Path()
        for i in lo...hi {
            let c = candles[i]
            let top = Self.y(c.v, peak: peak, rect: rect)
            guard top < rect.maxY else { continue }
            let x = viewport.x(index: Double(i))
            let bar = CGRect(x: x - w / 2, y: top, width: w, height: rect.maxY - top)
            if c.isUp { up.addRect(bar) } else { down.addRect(bar) }
        }
        g.fill(up, with: .color(Palette.up.opacity(Self.barOpacity)))
        g.fill(down, with: .color(Palette.down.opacity(Self.barOpacity)))
        // The volume average: a neutral hairline over the bars.
        var line = Path()
        var pen = false
        for i in lo...hi {
            guard let a = avg[i], a.isFinite else { pen = false; continue }
            let p = CGPoint(x: viewport.x(index: Double(i)), y: Self.y(a, peak: peak, rect: rect))
            if pen { line.addLine(to: p) } else { line.move(to: p); pen = true }
        }
        g.stroke(line, with: .color(Palette.label), style: StrokeStyle(lineWidth: 1, lineJoin: .round))
    }

    func readout(at index: Int, candles: [Candle]) -> String? {
        guard candles.indices.contains(index) else { return nil }
        // The engine shows the title ("VOL") beside this: "VOL 2.6K ETH".
        return StudyFormat.volume(candles[index].v) + (unit.isEmpty ? "" : " " + unit)
    }
}

/// RSI 14 (Wilder) between 0 and 100, with hairlines at 30 and 70 and a faint band between.
/// It shows a number and nothing else: no words about what anyone should do.
struct RSIPane: ChartPane {
    let period: Int
    var height: CGFloat

    private let cache = StudySeriesCache()

    init(period: Int = 14, height: CGFloat = 64) {
        self.period = period
        self.height = height
    }

    var id: String { "study.rsi" }
    var title: String { "RSI \(period)" }

    func series(_ candles: [Candle]) -> [Double?] {
        cache.series(for: candles) { [period] in StudyMath.rsi($0, period: period) }
    }

    /// The y of an RSI value: 0 at the bottom, 100 at the top, 3pt of air at each end.
    static func y(_ value: Double, rect: CGRect) -> CGFloat {
        let inset: CGFloat = 3
        let f = CGFloat(min(max(value, 0), 100) / 100)
        return rect.maxY - inset - f * max(rect.height - 2 * inset, 1)
    }

    func draw(_ ctx: inout GraphicsContext, viewport: ChartViewport, rect: CGRect, candles: [Candle], env: ChartEnv) {
        var g = ctx
        g.clip(to: Path(rect))
        let y70 = Self.y(70, rect: rect), y30 = Self.y(30, rect: rect)
        g.fill(Path(CGRect(x: rect.minX, y: y70, width: rect.width, height: y30 - y70)),
               with: .color(Palette.text.opacity(env.colorScheme == .dark ? 0.045 : 0.035)))
        let hair = 1 / max(env.displayScale, 1)
        for y in [y70, y30] {
            g.fill(Path(CGRect(x: rect.minX, y: y - hair / 2, width: rect.width, height: hair)),
                   with: .color(Palette.line))
        }
        // The levels' numbers, small and quiet, at the right edge of the plot.
        for (level, y) in [(70, y70), (30, y30)] {
            g.draw(Text("\(level)").font(.mono(.caption2)).foregroundStyle(Palette.label),
                   at: CGPoint(x: viewport.plot.maxX - 3, y: y), anchor: .trailing)
        }
        let s = series(candles)
        guard !s.isEmpty else { return }
        let vis = viewport.visibleIndices
        let lo = max(0, vis.lowerBound - 1), hi = min(s.count - 1, vis.upperBound + 1)
        guard lo <= hi else { return }
        var line = Path()
        var pen = false
        for i in lo...hi {
            guard let v = s[i], v.isFinite else { pen = false; continue }
            let p = CGPoint(x: viewport.x(index: Double(i)), y: Self.y(v, rect: rect))
            if pen { line.addLine(to: p) } else { line.move(to: p); pen = true }
        }
        g.stroke(line, with: .color(StudyKind.rsi.color.opacity(StudyKind.lineOpacity)),
                 style: StrokeStyle(lineWidth: StudyKind.rsi.lineWidth, lineCap: .round, lineJoin: .round))
    }

    func readout(at index: Int, candles: [Candle]) -> String? {
        let s = series(candles)
        guard s.indices.contains(index) else { return nil }
        // The engine shows the title ("RSI 14") beside this: "RSI 14 43.2".
        return StudyFormat.oscillator(s[index])
    }
}
