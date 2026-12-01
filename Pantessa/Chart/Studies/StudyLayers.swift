import SwiftUI

// Lines drawn over the candles (lane studies): the moving averages and VWAP.

/// How far a study line may widen the price axis. The rule (also in studies.md):
/// take the candles' own low and high over the visible slice, span = high − low. A layer's
/// visible values may stretch the axis by at most `maxWiden` (a quarter) of that span above
/// the high and below the low. Beyond that the line simply leaves the plot (it is clipped)
/// and its value stays readable in the legend. A layer wholly outside the band asks for
/// nothing (nil), so a far-away 200 average never squashes the candles.
enum StudyExtent {
    static let maxWiden = 0.25

    static func clamp(values: [Double], candleLow: Double, candleHigh: Double,
                      maxWiden: Double = StudyExtent.maxWiden) -> ClosedRange<Double>? {
        let finite = values.filter(\.isFinite)
        guard let vMin = finite.min(), let vMax = finite.max(),
              candleLow.isFinite, candleHigh.isFinite, candleHigh >= candleLow else { return nil }
        // A flat slice still gets a band: a thousandth of the price, or 1e-9 at zero.
        let span = max(candleHigh - candleLow, abs(candleHigh) * 0.001, 1e-9)
        let floor = candleLow - span * maxWiden
        let ceiling = candleHigh + span * maxWiden
        let lo = max(vMin, floor)
        let hi = min(vMax, ceiling)
        guard lo <= hi else { return nil }
        return lo...hi
    }

    /// The extent for a series over the visible slice of these candles.
    static func extent(series: [Double?], candles: [Candle], visible: ClosedRange<Int>) -> ClosedRange<Double>? {
        guard !candles.isEmpty, !series.isEmpty else { return nil }
        let lo = max(0, visible.lowerBound), hi = min(candles.count - 1, series.count - 1, visible.upperBound)
        guard lo <= hi else { return nil }
        let slice = candles[lo...hi]
        guard let cLow = slice.map(\.l).min(), let cHigh = slice.map(\.h).max() else { return nil }
        return clamp(values: series[lo...hi].compactMap { $0 }, candleLow: cLow, candleHigh: cHigh)
    }
}

/// Remembers one computed series for one candle array, so a frame does not recompute it.
final class StudySeriesCache: @unchecked Sendable {
    // Lane qa: the key is the candle array itself. `==` on arrays answers at once when both
    // share one buffer (every frame of an unchanged series), and only walks the elements when
    // the series really is a new array. The old key (count, first/last time, the last candle's
    // OHLV) missed a poll that revised a CLOSED candle while the live one stayed put.
    // Holding the array also means an in-place edit of the caller's copy cannot alias it.
    private var key: [Candle]?
    private var value: [Double?] = []
    private let lock = NSLock()
    /// How many times the series was computed (tests).
    private(set) var computeCount = 0

    func series(for candles: [Candle], compute: ([Candle]) -> [Double?]) -> [Double?] {
        lock.lock(); defer { lock.unlock() }
        // Equal contents in a new buffer: adopt the new buffer so later frames take the fast path.
        if let key, key == candles { self.key = candles; return value }
        key = candles
        value = compute(candles)
        computeCount += 1
        return value
    }
}

/// Draws a series as a polyline over the visible slice (plus one candle each side so the
/// line runs off the edge), breaking at gaps, clipped to the plot.
enum StudyLine {
    static func draw(_ ctx: inout GraphicsContext, series: [Double?], viewport: ChartViewport,
                     color: Color, width: CGFloat, breakAt: ((Int) -> Bool)? = nil) {
        guard !series.isEmpty else { return }
        let vis = viewport.visibleIndices
        let lo = max(0, vis.lowerBound - 1), hi = min(series.count - 1, vis.upperBound + 1)
        guard lo <= hi else { return }
        var path = Path()
        var pen = false
        for i in lo...hi {
            guard let v = series[i], v.isFinite else { pen = false; continue }
            let p = CGPoint(x: viewport.x(index: Double(i)), y: viewport.y(price: v))
            if pen && !(breakAt?(i) ?? false) { path.addLine(to: p) } else { path.move(to: p); pen = true }
        }
        var g = ctx
        g.clip(to: Path(viewport.plot))
        g.stroke(path, with: .color(color.opacity(StudyKind.lineOpacity)),
                 style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }
}

/// A moving average of the close over `period` candles, drawn as a hairline.
struct MovingAverageLayer: ChartLayer {
    enum Kind: String { case simple, exponential }

    let period: Int
    let kind: Kind
    private let cache = StudySeriesCache()

    init(period: Int, kind: Kind = .simple) {
        self.period = period
        self.kind = kind
    }

    var id: String { "study.\(kind == .simple ? "ma" : "ema")\(period)" }
    /// Over the grid, under the candles: the candles stay the subject.
    var z: Int { -1 }

    /// The study this layer draws, for its colour and width (20, 50, 200; other periods take MA 50's).
    var study: StudyKind {
        switch period {
        case 20: return .ma20
        case 200: return .ma200
        default: return .ma50
        }
    }

    var label: String { "\(kind == .simple ? "MA" : "EMA") \(period)" }

    func series(_ candles: [Candle]) -> [Double?] {
        cache.series(for: candles) { [period, kind] in
            kind == .simple ? StudyMath.sma($0, period: period) : StudyMath.ema($0, period: period)
        }
    }

    func priceExtent(candles: [Candle], visible: ClosedRange<Int>) -> ClosedRange<Double>? {
        StudyExtent.extent(series: series(candles), candles: candles, visible: visible)
    }

    func draw(_ ctx: inout GraphicsContext, viewport: ChartViewport, candles: [Candle], env: ChartEnv) {
        StudyLine.draw(&ctx, series: series(candles), viewport: viewport,
                       color: study.color, width: study.lineWidth)
    }
}

/// The volume-weighted average price since the start of the UTC day; the line breaks at
/// each UTC midnight, where it starts again.
struct VWAPLayer: ChartLayer {
    private let cache = StudySeriesCache()

    init() {}

    var id: String { "study.vwap" }
    var z: Int { -1 }

    func series(_ candles: [Candle]) -> [Double?] {
        cache.series(for: candles) { StudyMath.vwap($0) }
    }

    func priceExtent(candles: [Candle], visible: ClosedRange<Int>) -> ClosedRange<Double>? {
        StudyExtent.extent(series: series(candles), candles: candles, visible: visible)
    }

    func draw(_ ctx: inout GraphicsContext, viewport: ChartViewport, candles: [Candle], env: ChartEnv) {
        StudyLine.draw(&ctx, series: series(candles), viewport: viewport,
                       color: StudyKind.vwap.color, width: StudyKind.vwap.lineWidth,
                       breakAt: { i in i > 0 && i < candles.count && StudyMath.utcDay(candles[i].t) != StudyMath.utcDay(candles[i - 1].t) })
    }
}
