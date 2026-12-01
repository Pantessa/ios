import CoreGraphics
import Foundation

/// What part of the series is on screen, and how data maps to points. Pure and testable.
///
/// The x axis is the candle INDEX (one slot per candle), so a stock's nights and weekends
/// leave no gap. Slot `i` is centred at `x(index: i)`; the left edge of the plot is
/// `firstIndex - 0.5`, so `firstIndex = 0` shows candle 0 whole.
struct ChartViewport: Equatable {
    /// Fractional candle index at the left edge.
    var firstIndex: Double
    /// Candles across the plot (zoom); clamped 12...240.
    var visibleCount: Double
    var priceRange: ClosedRange<Double>
    /// The candle area, in the canvas's coordinates.
    var plot: CGRect
    var scale: PriceScale
    /// How many candles are in the series (for clamping `visibleIndices`). The engine sets it.
    var candleCount: Int = 0

    static let minVisible: Double = 12
    static let maxVisible: Double = 240
    /// What "fit latest" shows.
    static let defaultVisible: Double = 60

    /// Width of one candle slot in points.
    var slotWidth: CGFloat { plot.width / CGFloat(max(visibleCount, 1)) }

    /// Centre of that candle slot.
    func x(index: Double) -> CGFloat {
        plot.minX + CGFloat(index - firstIndex + 0.5) * slotWidth
    }

    func index(x: CGFloat) -> Double {
        Double((x - plot.minX) / slotWidth) + firstIndex - 0.5
    }

    func y(price: Double) -> CGFloat {
        plot.maxY - CGFloat(fraction(price)) * plot.height
    }

    func price(y: CGFloat) -> Double {
        let f = Double((plot.maxY - y) / max(plot.height, 1))
        let lo = Self.toScale(priceRange.lowerBound, scale), hi = Self.toScale(priceRange.upperBound, scale)
        return Self.fromScale(lo + f * (hi - lo), scale)
    }

    private func fraction(_ price: Double) -> Double {
        let lo = Self.toScale(priceRange.lowerBound, scale), hi = Self.toScale(priceRange.upperBound, scale)
        guard hi > lo else { return 0.5 }
        return (Self.toScale(price, scale) - lo) / (hi - lo)
    }

    static func toScale(_ p: Double, _ scale: PriceScale) -> Double {
        scale == .log ? log(max(p, 1e-12)) : p
    }

    static func fromScale(_ v: Double, _ scale: PriceScale) -> Double {
        scale == .log ? exp(v) : v
    }

    /// The candles at least partly on screen, clamped to the data.
    var visibleIndices: ClosedRange<Int> {
        guard candleCount > 0 else { return 0...0 }
        let lo = max(0, min(candleCount - 1, Int(floor(firstIndex - 0.5))))
        let hi = max(lo, min(candleCount - 1, Int(ceil(firstIndex + visibleCount - 0.5))))
        return lo...hi
    }
}

// MARK: - Clamping, zoom, pan, fit (pure)

extension ChartViewport {
    /// Empty space allowed after the latest candle, in candles.
    static func rightMargin(visibleCount: Double) -> Double {
        max(2, (visibleCount * 0.05).rounded())
    }

    /// Zoom limits for a series of `count` candles: never wider than the data plus its margin.
    static func visibleRange(count: Int) -> ClosedRange<Double> {
        let most = min(maxVisible, max(minVisible, Double(count) + rightMargin(visibleCount: Double(count))))
        return minVisible...most
    }

    static func clampVisible(_ value: Double, count: Int) -> Double {
        let r = visibleRange(count: count)
        return min(max(value, r.lowerBound), r.upperBound)
    }

    /// Where the left edge may sit: from the first candle to the latest plus the right margin.
    /// When the data is narrower than the plot, both ends pin the data to the right.
    static func firstIndexBounds(count: Int, visibleCount: Double) -> ClosedRange<Double> {
        let hi = Double(count) + rightMargin(visibleCount: visibleCount) - visibleCount
        return min(0, hi)...hi
    }

    var firstIndexBounds: ClosedRange<Double> {
        Self.firstIndexBounds(count: candleCount, visibleCount: visibleCount)
    }

    /// Zoom and position inside the limits.
    func clamped() -> ChartViewport {
        var v = self
        v.visibleCount = Self.clampVisible(visibleCount, count: candleCount)
        let b = v.firstIndexBounds
        v.firstIndex = min(max(v.firstIndex, b.lowerBound), b.upperBound)
        return v
    }

    /// Showing the latest candles (the right edge is at its limit).
    var isAtLatest: Bool { firstIndex >= firstIndexBounds.upperBound - 0.5 }

    /// The latest candles at the given zoom.
    static func fitLatest(count: Int, plot: CGRect, visibleCount: Double = defaultVisible,
                          scale: PriceScale = .linear) -> ChartViewport {
        var v = ChartViewport(firstIndex: 0, visibleCount: visibleCount, priceRange: 0...1,
                              plot: plot, scale: scale, candleCount: count)
        v.visibleCount = clampVisible(visibleCount, count: count)
        v.firstIndex = v.firstIndexBounds.upperBound
        return v
    }

    /// Moves by a finger's travel in points (right = back in time). Not clamped.
    func panned(byPoints dx: CGFloat) -> ChartViewport {
        var v = self
        v.firstIndex -= Double(dx / slotWidth)
        return v
    }

    /// Zooms to `newCount` candles keeping the candle under `anchorX` under it, then clamps.
    func zoomed(to newCount: Double, anchorX: CGFloat) -> ChartViewport {
        let anchor = index(x: anchorX)
        var v = self
        v.visibleCount = Self.clampVisible(newCount, count: candleCount)
        let slot = Double(v.slotWidth)
        v.firstIndex = anchor + 0.5 - Double(anchorX - plot.minX) / slot
        return v.clamped()
    }

    /// Past an edge while a finger drags: the overshoot is resisted, never more than
    /// `limit` candles. Inside the bounds the value is unchanged.
    static func rubberBand(_ proposed: Double, bounds: ClosedRange<Double>, limit: Double) -> Double {
        func resist(_ over: Double) -> Double { limit * over / (limit + over) }
        if proposed < bounds.lowerBound { return bounds.lowerBound - resist(bounds.lowerBound - proposed) }
        if proposed > bounds.upperBound { return bounds.upperBound + resist(proposed - bounds.upperBound) }
        return proposed
    }

    /// The inverse of `rubberBand`: the unresisted position for a shown one (so a drag that
    /// starts past an edge continues smoothly).
    static func unRubberBand(_ shown: Double, bounds: ClosedRange<Double>, limit: Double) -> Double {
        func unresist(_ d: Double) -> Double { d >= limit ? 1e6 : limit * d / (limit - d) }
        if shown < bounds.lowerBound { return bounds.lowerBound - unresist(bounds.lowerBound - shown) }
        if shown > bounds.upperBound { return bounds.upperBound + unresist(shown - bounds.upperBound) }
        return shown
    }

    /// The price range for the visible candles plus every layer's extent, padded top and
    /// bottom by `padding` of the span (in the scale's space). Never zero-height.
    static func fitPrice(candles: [Candle], visible: ClosedRange<Int>, layers: [any ChartLayer] = [],
                         scale: PriceScale = .linear, padding: Double = 0.08,
                         include extra: Double? = nil) -> ClosedRange<Double> {
        guard !candles.isEmpty, visible.lowerBound >= 0, visible.upperBound < candles.count else { return 0...1 }
        var lo = Double.infinity, hi = -Double.infinity
        for i in visible {
            let c = candles[i]
            if c.l < lo { lo = c.l }
            if c.h > hi { hi = c.h }
        }
        for layer in layers {
            if let e = layer.priceExtent(candles: candles, visible: visible), e.lowerBound.isFinite, e.upperBound.isFinite {
                lo = min(lo, e.lowerBound)
                hi = max(hi, e.upperBound)
            }
        }
        if let extra, extra.isFinite {
            lo = min(lo, extra)
            hi = max(hi, extra)
        }
        guard lo.isFinite, hi.isFinite else { return 0...1 }
        let positive = lo > 0
        if scale == .log { lo = max(lo, 1e-12) }
        var a = toScale(lo, scale), b = toScale(hi, scale)
        if b - a <= 1e-12 * max(abs(a), 1) {
            // A flat slice: give it a visible band around the price.
            let pad = scale == .log ? 0.002 : max(abs(a) * 0.002, 1e-9)
            a -= pad; b += pad
        }
        let pad = (b - a) * padding
        let low = fromScale(a - pad, scale), high = fromScale(b + pad, scale)
        // A price axis for positive prices never dips under zero.
        return (positive ? max(low, 0) : low)...high
    }

    /// The candle index nearest a time (binary search on open times), or nil when the
    /// series is empty. Used to keep the view still when the series is re-read.
    static func index(ofTime t: Double, in candles: [Candle]) -> Int? {
        guard !candles.isEmpty else { return nil }
        var lo = 0, hi = candles.count - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            if candles[mid].t < t { lo = mid + 1 } else { hi = mid }
        }
        if lo > 0, abs(candles[lo - 1].t - t) < abs(candles[lo].t - t) { return lo - 1 }
        return lo
    }
}
