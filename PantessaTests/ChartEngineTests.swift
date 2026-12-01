import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import Pantessa

/// Lane engine (squad ios-chart): the chart's pure math.
@Suite struct ChartViewportTests {
    static func series(_ n: Int, start: Double = 1_700_000_000, step: Double = 3600, base: Double = 100) -> [Candle] {
        (0..<n).map { i in
            let p = base + Double(i)
            return Candle(t: start + Double(i) * step, o: p, h: p + 2, l: p - 2, c: p + 1, v: 10)
        }
    }

    let plot = CGRect(x: 0, y: 0, width: 300, height: 200)

    func vp(first: Double = 0, count: Double = 60, n: Int = 180, scale: PriceScale = .linear,
            range: ClosedRange<Double> = 100...200) -> ChartViewport {
        ChartViewport(firstIndex: first, visibleCount: count, priceRange: range, plot: plot, scale: scale, candleCount: n)
    }

    @Test func indexAndXRoundTrip() {
        let v = vp(first: 10.25, count: 30)
        for i in stride(from: 5.0, to: 50, by: 3.5) {
            #expect(abs(v.index(x: v.x(index: i)) - i) < 1e-9)
        }
        // Candle `firstIndex` is centred half a slot in.
        #expect(abs(v.x(index: 10.25) - v.slotWidth / 2) < 1e-9)
    }

    @Test func priceAndYRoundTripLinearAndLog() {
        for scale in [PriceScale.linear, .log] {
            let v = vp(scale: scale)
            for p in [100.0, 123.4, 150, 199.9] {
                #expect(abs(v.price(y: v.y(price: p)) - p) < 1e-6)
            }
            #expect(abs(v.y(price: 100) - 200) < 1e-9)
            #expect(abs(v.y(price: 200) - 0) < 1e-9)
        }
        // Log: equal ratios are equal distances.
        let l = vp(scale: .log, range: 10...1000)
        #expect(abs((l.y(price: 10) - l.y(price: 100)) - (l.y(price: 100) - l.y(price: 1000))) < 1e-6)
    }

    @Test func visibleIndicesAreClampedToTheData() {
        #expect(vp(first: -5, count: 20).visibleIndices == 0...15)
        #expect(vp(first: 170, count: 40).visibleIndices == 169...179)
        #expect(vp(first: 0, n: 0).visibleIndices == 0...0)
    }

    @Test func zoomIsClampedTo12Through240() {
        #expect(ChartViewport.clampVisible(3, count: 500) == 12)
        #expect(ChartViewport.clampVisible(1000, count: 500) == 240)
        // Never wider than the data plus its right margin.
        #expect(ChartViewport.clampVisible(240, count: 50) == 50 + ChartViewport.rightMargin(visibleCount: 50))
    }

    @Test func neverScrollsPastTheDataExceptARightMargin() {
        let v = vp(first: 1000, count: 60).clamped()
        #expect(v.firstIndex == 180 + ChartViewport.rightMargin(visibleCount: 60) - 60)
        #expect(vp(first: -40).clamped().firstIndex == 0)
        #expect(v.isAtLatest)
    }

    @Test func fitLatestShowsTheNewestCandleWithItsMargin() {
        let v = ChartViewport.fitLatest(count: 180, plot: plot)
        #expect(v.visibleCount == 60)
        #expect(v.visibleIndices.upperBound == 179)
        let lastX = v.x(index: 179)
        #expect(lastX < plot.maxX - v.slotWidth * 2)   // margin of empty slots after it
    }

    @Test func zoomKeepsTheCandleUnderTheFinger() {
        let v = vp(first: 50, count: 60)
        let anchorX: CGFloat = 120
        let before = v.index(x: anchorX)
        let z = v.zoomed(to: 30, anchorX: anchorX)
        #expect(z.visibleCount == 30)
        #expect(abs(z.index(x: anchorX) - before) < 1e-9)
        // At an edge the clamp wins over the anchor.
        let edge = vp(first: 0, count: 60).zoomed(to: 240, anchorX: 10)
        #expect(edge.firstIndex >= edge.firstIndexBounds.lowerBound)
    }

    @Test func panMovesByTheFingersTravel() {
        let v = vp(first: 50, count: 60)
        #expect(abs(v.panned(byPoints: v.slotWidth * 3).firstIndex - 47) < 1e-9)
    }

    @Test func rubberBandResistsAndInverts() {
        let b = 0.0...100.0
        #expect(ChartViewport.rubberBand(50, bounds: b, limit: 6) == 50)
        let shown = ChartViewport.rubberBand(130, bounds: b, limit: 6)
        #expect(shown > 100 && shown < 106)
        #expect(abs(ChartViewport.unRubberBand(shown, bounds: b, limit: 6) - 130) < 1e-6)
        #expect(ChartViewport.rubberBand(-1000, bounds: b, limit: 6) > -6)
    }

    @Test func fitPriceCoversCandlesAndLayersWithPadding() {
        let c = Self.series(100)
        let r = ChartViewport.fitPrice(candles: c, visible: 10...19)
        // Candles 10...19: lows 108...117, highs 112...121.
        #expect(r.lowerBound < 108 && r.lowerBound > 100)
        #expect(r.upperBound > 121 && r.upperBound < 130)
        struct Wide: ChartLayer {
            var id: String { "w" }
            var z: Int { 0 }
            func priceExtent(candles: [Candle], visible: ClosedRange<Int>) -> ClosedRange<Double>? { 50...60 }
            func draw(_ ctx: inout GraphicsContext, viewport: ChartViewport, candles: [Candle], env: ChartEnv) {}
        }
        let w = ChartViewport.fitPrice(candles: c, visible: 10...19, layers: [Wide()])
        #expect(w.lowerBound < 50)
    }

    @Test func fitPriceNeverFlatAndNeverBelowZero() {
        let flat = [Candle(t: 0, o: 5, h: 5, l: 5, c: 5, v: 0)]
        let r = ChartViewport.fitPrice(candles: flat, visible: 0...0)
        #expect(r.upperBound > r.lowerBound)
        let tiny = [Candle(t: 0, o: 0.00001, h: 0.00002, l: 0.000001, c: 0.00001, v: 0)]
        #expect(ChartViewport.fitPrice(candles: tiny, visible: 0...0).lowerBound >= 0)
    }

    @Test func findsACandleByTime() {
        let c = Self.series(10)
        #expect(ChartViewport.index(ofTime: c[4].t, in: c) == 4)
        #expect(ChartViewport.index(ofTime: c[4].t + 100, in: c) == 4)
        #expect(ChartViewport.index(ofTime: 0, in: c) == 0)
        #expect(ChartViewport.index(ofTime: 1e12, in: c) == 9)
    }
}

@Suite struct ChartAxisTests {
    @Test func niceStepsAreNice() {
        #expect(ChartAxis.niceStep(span: 1250, target: 5) == 250)
        #expect(ChartAxis.niceStep(span: 100, target: 5) == 20)
        #expect(ChartAxis.niceStep(span: 0.0003, target: 6) == 0.00005)
        #expect(ChartAxis.priceTicks(range: 101...159, step: 20) == [120, 140])
    }

    @Test func priceLabelsHaveTheDigitsTheStepNeeds() {
        #expect(ChartAxis.priceLabel(2750, step: 250) == "2,750")
        #expect(ChartAxis.priceLabel(1632.5, step: 2.5) == "1,632.5")
        #expect(ChartAxis.priceLabel(0.0421, step: 0.0005) == "0.0421")
        #expect(ChartAxis.priceLabel(0.25, step: 0.25) == "0.25")
    }

    @Test func subCentPricesCountTheirZeros() {
        // 0.00000082 = "0.0" + six zeros in subscript... five more zeros after "0.0".
        #expect(ChartAxis.priceLabel(0.00000082, step: 0.00000001) == "0.0₆82")
        #expect(ChartAxis.priceLabel(0.0000125, step: 0.0000005) == "0.0₄125")
    }

    @Test func tagsShowCentsOrFourDigits() {
        #expect(ChartAxis.tagLabel(1624.08, step: 250) == "1,624.08")
        #expect(ChartAxis.tagLabel(0.04213, step: 0.005) == "0.04213")
    }

    @Test func ranksFindCalendarBoundaries() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let d = { (s: String) in ISO8601DateFormatter().date(from: s)!.timeIntervalSince1970 }
        #expect(ChartAxis.rank(d("2026-01-01T00:00:00Z"), after: d("2025-12-31T23:00:00Z"), calendar: cal) == .year)
        #expect(ChartAxis.rank(d("2026-12-01T00:00:00Z"), after: d("2026-11-30T00:00:00Z"), calendar: cal) == .month)
        #expect(ChartAxis.rank(d("2026-11-16T00:00:00Z"), after: d("2026-11-15T00:00:00Z"), calendar: cal) == .halfMonth)
        #expect(ChartAxis.rank(d("2026-11-06T00:00:00Z"), after: d("2026-11-05T00:00:00Z"), calendar: cal) == .day5)
        #expect(ChartAxis.rank(d("2026-11-10T00:00:00Z"), after: d("2026-11-09T00:00:00Z"), calendar: cal) == .day)
        #expect(ChartAxis.rank(d("2026-11-10T12:00:00Z"), after: d("2026-11-10T11:00:00Z"), calendar: cal) == .hour12)
        #expect(ChartAxis.rank(d("2026-11-10T11:15:00Z"), after: d("2026-11-10T11:00:00Z"), calendar: cal) == .min15)
        // A stock's overnight gap is a day boundary, labelled as a date, not a clock time.
        #expect(ChartAxis.rank(d("2026-11-10T14:30:00Z"), after: d("2026-11-09T20:45:00Z"), calendar: cal) == .day)
    }

    @Test func timeLabelsNeverOverlap() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let candles = ChartViewportTests.series(500, step: 3600)
        let ranks = ChartAxis.ranks(candles, calendar: cal)
        let labels = ChartAxis.labels(candles, ranks: ranks, timeframe: .h1, calendar: cal)
        for slot in [1.25, 2.5, 6, 12, 25] as [CGFloat] {
            let w: (String) -> CGFloat = { CGFloat($0.count) * 7 }
            let ticks = ChartAxis.timeTicks(ranks: ranks, labels: labels, slotWidth: slot, minGap: 36, width: w)
            #expect(!ticks.isEmpty)
            for (a, b) in zip(ticks, ticks.dropFirst()) {
                let gap = CGFloat(b.index - a.index) * slot
                #expect(gap >= (w(a.text) + w(b.text)) / 2)
            }
        }
    }

    @Test func dayReferenceByKindOfSeries() {
        // Daily: the previous close.
        let daily = ChartViewportTests.series(5, step: 86_400)
        #expect(ChartAxis.dayReference(daily, timeframe: .d1) == daily[3].c)
        // 24/7 hourly: 24 hours back.
        let hourly = ChartViewportTests.series(48, step: 3600)
        #expect(ChartAxis.dayReference(hourly, timeframe: .h1) == hourly[23].c)
    }
}

@Suite struct ChartLayoutTests {
    @Test func panesSitUnderThePlotAndNeverTakeMoreThanAlmostHalf() {
        let l = ChartLayout.make(size: CGSize(width: 360, height: 320), axisWidth: 60, paneHeights: [80, 80, 80], fontSize: 11)
        #expect(l.plot.maxX == 300)
        #expect(l.panes.count == 3)
        #expect(l.panes[0].minY == l.plot.maxY)
        #expect(l.timeAxis.minY == l.panes[2].maxY)
        #expect(l.panes.map(\.height).reduce(0, +) <= (320 - l.timeAxis.height - 8) * 0.45 + 0.5)
    }

    @Test func speechSaysWhatTheChartShows() {
        let c = ChartViewportTests.series(48, step: 3600)
        let s = ChartSpeech.summary(symbol: "ETH", candles: c, timeframe: .h1, reference: c[23].c)
        #expect(s.hasPrefix("ETH, 1 hour candles, 48 candles, last 148.00 dollars, up"))
        #expect(s.contains("range 98.00 to 149.00"))
    }
}

/// Lane engine2: the series growing at the FRONT (history paging) while the person pans.
@MainActor
@Suite struct ChartPrependTests {
    static func series(_ n: Int, start: Double) -> [Candle] {
        ChartViewportTests.series(n, start: start)
    }

    @Test func viewportMathMovesWithThePrepend() {
        let v = ChartViewport(firstIndex: 40.3, visibleCount: 60, priceRange: 100...200,
                              plot: CGRect(x: 0, y: 0, width: 300, height: 200), scale: .linear, candleCount: 180)
        var w = v
        w.firstIndex += 300; w.candleCount += 300
        for i in stride(from: 40.0, to: 100, by: 7) {
            #expect(abs(w.x(index: i + 300) - v.x(index: i)) < 1e-9)
        }
        #expect(w.visibleIndices.lowerBound == v.visibleIndices.lowerBound + 300)
        #expect(w.visibleIndices.upperBound == v.visibleIndices.upperBound + 300)
        #expect(w.clamped() == w)
    }

    @Test func prependShiftCountsOnlyTheFront() {
        let a = Self.series(180, start: 1_700_000_000)
        let older = Self.series(300, start: 1_700_000_000 - 300 * 3600)
        #expect(ChartEngine.prependShift(old: a, new: older + a) == 300)
        #expect(ChartEngine.prependShift(old: a, new: a) == 0)
        // A rolling window (oldest dropped, one new at the end) is not a prepend.
        let rolled = Array(a.dropFirst()) + Self.series(1, start: 1_700_000_000 + 180 * 3600)
        #expect(ChartEngine.prependShift(old: a, new: rolled) == 0)
    }

    @Test func aPanInProgressCarriesOnAcrossThePrepend() {
        let e = ChartEngine()
        e.layout = ChartLayout.make(size: CGSize(width: 360, height: 300), axisWidth: 50, paneHeights: [], fontSize: 11)
        let a = Self.series(180, start: 1_700_000_000)
        e.update(candles: a, timeframe: .h1, requested: nil)
        e.panBegan()
        e.panChanged(translation: 400)            // dragged right: back in time
        let before = e.viewport()
        let shown = before.visibleIndices
        let x0 = before.x(index: Double(shown.lowerBound + 3))
        let older = Self.series(300, start: 1_700_000_000 - 300 * 3600)
        e.update(candles: older + a, timeframe: .h1, requested: nil)
        let after = e.viewport()
        #expect(abs(after.firstIndex - (before.firstIndex + 300)) < 1e-9)
        #expect(abs(after.x(index: Double(shown.lowerBound + 3 + 300)) - x0) < 1e-9, "the candles on screen do not move")
        #expect(after.priceRange == before.priceRange)
        // The same finger keeps going: 30 more points move 30 more points, no jump back by 300.
        e.panChanged(translation: 430)
        let slot = Double(after.slotWidth)
        #expect(abs(e.viewport().firstIndex - (after.firstIndex - 30 / slot)) < 1e-6)
        // The screen echoing the shift in its binding is not a new request.
        let f = e.viewport().firstIndex
        if let w = e.lastWritten { e.adopt(w) }
        #expect(e.viewport().firstIndex == f)
    }

    @Test func thePrependIsPublishedOnceWithoutAGesture() {
        let e = ChartEngine()
        e.layout = ChartLayout.make(size: CGSize(width: 360, height: 300), axisWidth: 50, paneHeights: [], fontSize: 11)
        var written: [ChartViewport?] = []
        e.writeViewport = { written.append($0) }
        let a = Self.series(180, start: 1_700_000_000)
        e.update(candles: a, timeframe: .h1, requested: nil)
        e.adopt(ChartViewport(firstIndex: 10, visibleCount: 60, priceRange: 0...1, plot: e.layout.plot, scale: .linear, candleCount: 180))
        written.removeAll()
        let older = Self.series(600, start: 1_700_000_000 - 600 * 3600)
        e.update(candles: older + a, timeframe: .h1, requested: nil)   // the caller does not touch firstIndex
        #expect(written.count == 1)
        #expect(written.last??.firstIndex == 610)
        #expect(written.last??.candleCount == 780)
    }

    @Test func theCrosshairStaysOnItsCandle() {
        let e = ChartEngine()
        e.layout = ChartLayout.make(size: CGSize(width: 360, height: 300), axisWidth: 50, paneHeights: [], fontSize: 11)
        let a = Self.series(180, start: 1_700_000_000)
        e.update(candles: a, timeframe: .h1, requested: nil)
        e.showCross(index: 170)
        let t = a[170].t
        let older = Self.series(300, start: 1_700_000_000 - 300 * 3600)
        e.update(candles: older + a, timeframe: .h1, requested: nil)
        #expect(e.cross.map { e.candles[$0.index].t } == t)
    }
}

/// Lane engine2: log scale, last price in range, the scale setting.
@MainActor
@Suite struct ChartLogScaleTests {
    /// A market that went 5x across the window.
    static func fiveX() -> [Candle] {
        (0..<120).map { i in
            let p = 100 * pow(5, Double(i) / 119)
            return Candle(t: 1_700_000_000 + Double(i) * 86_400, o: p, h: p * 1.01, l: p * 0.99, c: p, v: 1)
        }
    }

    @Test func logTicksAreEvenOnScreenAndNice() {
        let candles = Self.fiveX()
        var v = ChartViewport(firstIndex: 0, visibleCount: 120, priceRange: 0...1,
                              plot: CGRect(x: 0, y: 0, width: 300, height: 320), scale: .log, candleCount: 120)
        v.priceRange = ChartViewport.fitPrice(candles: candles, visible: v.visibleIndices, scale: .log)
        let ticks = ChartAxis.logTicks(viewport: v, target: 8, minGap: 28)
        #expect(ticks.count >= 5 && ticks.count <= 14, "\(ticks)")
        let ys = ticks.map { v.y(price: $0) }
        let gaps = zip(ys, ys.dropFirst()).map { $0 - $1 }
        #expect(gaps.allSatisfy { $0 >= 28 - 1e-6 }, "no two lines closer than the gap: \(gaps)")
        // Even on screen: the widest gap is at most ~2.6x the narrowest (a linear step would be ~5x).
        #expect((gaps.max() ?? 0) / (gaps.min() ?? 1) < 2.6, "\(gaps)")
        // Every tick is a nice number: 1, 2, 2.5 or 5 times a power of ten, times an integer.
        for t in ticks {
            let e = pow(10, floor(log10(t)) - 1)
            #expect(abs((2 * t / e).rounded() - 2 * t / e) < 1e-6, "\(t)")
        }
        // The step grows with the price.
        #expect(ticks[1] - ticks[0] < ticks[ticks.count - 1] - ticks[ticks.count - 2])
        #expect(ChartAxis.labelStep(ticks, fallback: 50) == ticks[1] - ticks[0])
    }

    @Test func layersAndMarksMapThroughTheSameLogScale() {
        let v = ChartViewport(firstIndex: 0, visibleCount: 60, priceRange: 100...500,
                              plot: CGRect(x: 0, y: 0, width: 300, height: 400), scale: .log, candleCount: 60)
        // Equal ratios take equal height on a log axis.
        #expect(abs((v.y(price: 100) - v.y(price: 200)) - (v.y(price: 200) - v.y(price: 400))) < 1e-9)
        // A mark's flag sits a fixed distance from its price, wherever the price is.
        let m = ChartMark(id: "a", index: 10, price: 200, kind: "hit")
        #expect(abs(ChartRender.flagCenter(for: m, viewport: v).y - (v.y(price: 200) - 7 - ChartRender.flagSide / 2)) < 1e-9)
    }

    @Test func lastPriceWidensTheRangeOnlyWhenTheLatestCandleShows() {
        let c = ChartViewportTests.series(100, base: 100)   // highs up to 201
        #expect(ChartEngine.lastInRange(260, candles: c, visible: 40...99) == 260)
        #expect(ChartEngine.lastInRange(260, candles: c, visible: 10...60) == nil)
        let r = ChartViewport.fitPrice(candles: c, visible: 40...99, include: 260)
        #expect(r.upperBound > 260)
        #expect(ChartViewport.fitPrice(candles: c, visible: 40...99).upperBound < 220)
    }

    @Test func scaleSettingIsOffByDefaultAndRemembered() {
        let d = UserDefaults(suiteName: "scale-\(UUID().uuidString)")!
        let a = ChartScaleSetting(defaults: d)
        #expect(a.scale == .linear)
        a.isLog = true
        #expect(ChartScaleSetting(defaults: d).scale == .log)
    }
}

/// Lane engine2: marks that land on each other.
@Suite struct ChartMarkSpacingTests {
    @Test func closeMarksAreSetSideBySide() {
        let v = ChartViewport(firstIndex: 0, visibleCount: 60, priceRange: 100...200,
                              plot: CGRect(x: 0, y: 0, width: 300, height: 300), scale: .linear, candleCount: 60)
        let a = ChartMark(id: "stack", index: 30, price: 150, kind: "stack", count: 12)
        let b = ChartMark(id: "hit", index: 30.2, price: 150.3, kind: "hit")
        let far = ChartMark(id: "far", index: 5, price: 120, kind: "miss")
        let c = ChartRender.flagCenters([a, b, far], viewport: v)
        #expect(c[0] == ChartRender.flagCenter(for: a, viewport: v), "the first keeps its place")
        #expect(abs(c[0].x - c[1].x) >= (ChartRender.flagWidth(for: a) + ChartRender.flagWidth(for: b)) / 2 + 3 - 1e-9)
        #expect(c[2] == ChartRender.flagCenter(for: far, viewport: v), "marks apart are untouched")
        #expect(ChartRender.flagWidth(for: a) >= 20, "two digits fit")
    }
}

/// Lane finish: a mark can be pinned to the plot's right edge in points (a level's axis tag), so
/// its target holds still while the candles pan under it.
@MainActor
@Suite struct ChartMarkAnchorTests {
    @Test func anEdgeAnchoredMarkHoldsStillWhileTheCandlesPan() {
        let e = ChartEngine()
        e.layout = ChartLayout.make(size: CGSize(width: 360, height: 300), axisWidth: 50, paneHeights: [], fontSize: 11)
        let a = ChartPrependTests.series(180, start: 1_700_000_000)
        e.update(candles: a, timeframe: .h1, requested: nil)
        let v0 = e.viewport()
        let price = (v0.priceRange.lowerBound + v0.priceRange.upperBound) / 2
        // A stale index (as if published 0.12 s ago) must not matter for the edge mark.
        let level = ChartMark(id: "level-x", index: 3, price: price, kind: "level", isDraggable: true, anchor: .trailingEdge)
        let call = ChartMark(id: "hit-x", index: Double(v0.visibleIndices.upperBound - 20), price: price, kind: "hit")
        e.marks = [level, call]
        let at = CGPoint(x: e.layout.plot.maxX + ChartRender.trailingEdgeInset, y: v0.y(price: price))
        #expect(ChartRender.flagCenter(for: level, viewport: v0) == at)
        #expect(e.mark(at: at)?.id == "level-x")
        let callX0 = ChartRender.flagCenter(for: call, viewport: v0).x

        e.panBegan()
        e.panChanged(translation: 120)              // the candles move right under the finger
        let v1 = e.viewport()
        #expect(ChartRender.flagCenter(for: level, viewport: v1).x == at.x, "the edge mark does not move in x")
        #expect(abs(ChartRender.flagCenter(for: call, viewport: v1).x - callX0) > 50, "a candle mark moves with its candle")
        let atNow = CGPoint(x: at.x, y: v1.y(price: price))
        #expect(e.mark(at: atNow)?.id == "level-x")
    }

    @Test func anEdgeMarkOffTheVisibleRangeCannotBePressed() {
        let e = ChartEngine()
        e.layout = ChartLayout.make(size: CGSize(width: 360, height: 300), axisWidth: 50, paneHeights: [], fontSize: 11)
        e.update(candles: ChartPrependTests.series(180, start: 1_700_000_000), timeframe: .h1, requested: nil)
        let v = e.viewport()
        // Just above the top of the plot: inside the old 22 pt slack, but its tag is not drawn.
        let price = v.price(y: v.plot.minY - 10)
        e.marks = [ChartMark(id: "level-y", index: 0, price: price, kind: "level", isDraggable: true, anchor: .trailingEdge)]
        #expect(e.mark(at: CGPoint(x: v.plot.maxX + ChartRender.trailingEdgeInset, y: v.plot.minY - 10)) == nil)
        #expect(e.mark(at: CGPoint(x: v.plot.maxX + ChartRender.trailingEdgeInset, y: v.plot.minY)) == nil)
    }

    @Test func theDefaultAnchorIsTheCandle() {
        #expect(ChartMark(id: "a", index: 1, price: 1, kind: "hit").anchor == .index)
    }
}

/// Lane finish: the engine tells its owner when a finger is on the chart (the screen holds the read).
@MainActor
@Suite struct ChartTouchingTests {
    @Test func aPanOrPinchIsATouchAndInertiaIsNot() {
        let e = ChartEngine()
        e.layout = ChartLayout.make(size: CGSize(width: 360, height: 300), axisWidth: 50, paneHeights: [], fontSize: 11)
        e.update(candles: ChartPrependTests.series(180, start: 1_700_000_000), timeframe: .h1, requested: nil)
        var told: [Bool] = []
        e.onTouching = { told.append($0) }
        e.panBegan()
        e.panChanged(translation: 40)
        #expect(e.isTouching)
        e.pinchBegan(centroid: CGPoint(x: 100, y: 100))   // a second finger: no second "true"
        e.pinchEnded()
        #expect(e.isTouching)
        e.panEnded(velocity: 900)                          // lifted with a flick: inertia runs, no finger
        #expect(!e.isTouching)
        #expect(told == [true, false])
        e.pinchEnded()                                     // an unmatched end never goes negative
        #expect(!e.isTouching)
        #expect(told == [true, false])
    }
}
