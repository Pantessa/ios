import CoreGraphics
import Foundation
import Testing
@testable import Pantessa

@Suite struct LevelSnapTests {
    private func candle(_ i: Int, h: Double, l: Double) -> Candle {
        Candle(t: Double(i) * 3600, o: l, h: h, l: l, c: h, v: 1)
    }

    @Test func snapsToARoundNumberNearby() {
        // Visible 1,600–1,700: step 10, tolerance 1.2 (1.2% of 100).
        let snapped = LevelMath.snap(price: 1649.3, candles: [], visible: 0...0, visibleRange: 1600...1700, last: 1620)
        #expect(snapped == 1650)
    }

    @Test func nothingCloseMeansNoSnap() {
        let snapped = LevelMath.snap(price: 1644.0, candles: [], visible: 0...0, visibleRange: 1600...1700, last: 1620)
        #expect(snapped == nil)
    }

    @Test func snapsToAVisibleCandleHighFirstOnATie() {
        let candles = [candle(0, h: 1663.4, l: 1611.2), candle(1, h: 1688.0, l: 1640.0)]
        let snapped = LevelMath.snap(price: 1663.0, candles: candles, visible: 0...1, visibleRange: 1600...1700, last: 1620)
        #expect(snapped == 1663.4)
        let low = LevelMath.snap(price: 1611.9, candles: candles, visible: 0...1, visibleRange: 1600...1700, last: 1650)
        #expect(low == 1611.2)
    }

    @Test func aHairIsNotASnap() {
        let candles = [candle(0, h: 1663.4, l: 1611.2)]
        #expect(LevelMath.snap(price: 1663.38, candles: candles, visible: 0...0, visibleRange: 1600...1700, last: 1620) == nil)
    }

    @Test func candlesOutsideTheVisibleSliceDoNotCount() {
        let candles = [candle(0, h: 1663.4, l: 1611.2), candle(1, h: 1688.0, l: 1640.0)]
        let snapped = LevelMath.snap(price: 1663.0, candles: candles, visible: 1...1, visibleRange: 1600...1700, last: 1620)
        #expect(snapped == nil)
    }

    @Test func neverSnapsAcrossTheLastPrice() {
        // 1,649.5 is below the last price 1,649.8; 1,650 would be above it.
        let snapped = LevelMath.snap(price: 1649.5, candles: [], visible: 0...0, visibleRange: 1600...1700, last: 1649.8)
        #expect(snapped == nil)
        // Nor onto it.
        let onto = LevelMath.snap(price: 1649.5, candles: [], visible: 0...0, visibleRange: 1600...1700, last: 1650)
        #expect(onto == nil)
    }

    @Test func toleranceFollowsTheRangeButIsCappedByThePrice() {
        // Zoomed far out: 1.2% of a 2,000 range would be 24; capped at 0.4% of 1,650 = 6.6.
        #expect(abs(LevelMath.snapTolerance(price: 1650, visibleRange: 1000...3000) - 6.6) < 1e-9)
        // Zoomed in: 1.2% of a 10 range = 0.12; floor 0.02% of 1,650 = 0.33.
        #expect(abs(LevelMath.snapTolerance(price: 1650, visibleRange: 1645...1655) - 0.33) < 1e-9)
    }

    @Test func tinyPricesSnapToTheirOwnScale() {
        let snapped = LevelMath.snap(price: 0.0001998, candles: [], visible: 0...0, visibleRange: 0.00019...0.00021, last: 0.00019)
        #expect(snapped.map { abs($0 - 0.0002) < 1e-12 } == true)
    }

    @Test func nudgeWalksTheGrid() {
        #expect(LevelMath.nudge(price: 1650, by: 1, visibleRange: 1600...1700) == 1660)
        #expect(LevelMath.nudge(price: 1650, by: -1, visibleRange: 1600...1700) == 1640)
        #expect(LevelMath.nudge(price: 1653.2, by: 1, visibleRange: 1600...1700) == 1660)
        #expect(LevelMath.nudge(price: 1653.2, by: -1, visibleRange: 1600...1700) == 1650)
    }

    @Test func distanceIsSignedAndNeutral() {
        #expect(LevelMath.distanceLabel(price: 1650, last: 1690.5) == "−2.4%")
        #expect(LevelMath.distanceLabel(price: 1725, last: 1690.5) == "+2.0%")
        #expect(LevelMath.distanceLabel(price: 1690.5, last: 1690.5) == "0.0%")
    }
}

@Suite struct CrossingTests {
    private let a = Level(price: 1650)
    private let b = Level(price: 1700)

    @Test func firstPriceOnlySetsTheBaseline() {
        var watch = CrossingWatch()
        #expect(watch.update(price: 1660, levels: [a]).isEmpty)
    }

    @Test func crossingUp() {
        var watch = CrossingWatch(lastPrice: 1640)
        let out = watch.update(price: 1655, levels: [a, b])
        #expect(out == [.init(level: a, up: true)])
    }

    @Test func crossingDown() {
        var watch = CrossingWatch(lastPrice: 1660)
        let out = watch.update(price: 1645, levels: [a])
        #expect(out == [.init(level: a, up: false)])
    }

    @Test func touchingExactlyCountsOnce() {
        var watch = CrossingWatch(lastPrice: 1640)
        #expect(watch.update(price: 1650, levels: [a]).count == 1)
        // Leaving the level from exactly on it is not a second crossing.
        #expect(watch.update(price: 1651, levels: [a]).isEmpty)
    }

    @Test func aGapOverTwoLevelsReportsBothNearestFirst() {
        var watch = CrossingWatch(lastPrice: 1620)
        let out = watch.update(price: 1720, levels: [b, a])
        #expect(out.map(\.level.price) == [1650, 1700])
        #expect(CrossingWatch.sentence(symbol: "ETH", out) == "ETH crossed $1,650.00 and $1,700.00.")
    }

    @Test func noRepeatUntilItMovesAwayAndComesBack() {
        var watch = CrossingWatch(lastPrice: 1640)
        #expect(watch.update(price: 1651, levels: [a]).count == 1)
        // Wobbles around the level inside the band: quiet.
        #expect(watch.update(price: 1649, levels: [a]).isEmpty)
        #expect(watch.update(price: 1652, levels: [a]).isEmpty)
        // Moves away (0.3% of 1,650 = 4.95) and comes back down through it.
        #expect(watch.update(price: 1660, levels: [a]).isEmpty)
        #expect(watch.update(price: 1645, levels: [a]) == [.init(level: a, up: false)])
    }

    @Test func oneLevelSentence() {
        #expect(CrossingWatch.sentence(symbol: "ETH", [.init(level: a, up: true)]) == "ETH crossed $1,650.00.")
    }
}

@Suite struct MeasureTests {
    /// Hourly candles from a start time, skipping hours where `skip` says so.
    private func hourly(_ n: Int, start: Double = 1_700_000_000, step: Double = 3600) -> [Candle] {
        (0..<n).map { Candle(t: start + Double($0) * step, o: 100, h: 101, l: 99, c: 100, v: 1) }
    }

    @Test func forwardAcross14Candles() {
        let m = Measurement(from: .init(index: 10, price: 1620), to: .init(index: 24, price: 1662.1),
                            candles: hourly(40), timeframe: .h1)
        #expect(m.candles == 14)
        #expect(!m.calendarDiffers)
        #expect(m.line == "+$42.10 · +2.6% · 14 candles · 14 hours")
    }

    @Test func backwardIsTheSameSpanWithTheSignFromTheFirstPoint() {
        let m = Measurement(from: .init(index: 24, price: 1662.1), to: .init(index: 10, price: 1620),
                            candles: hourly(40), timeframe: .h1)
        #expect(m.candles == 14)
        #expect(m.line == "−$42.10 · −2.5% · 14 candles · 14 hours")
    }

    @Test func sameCandle() {
        let m = Measurement(from: .init(index: 5, price: 100), to: .init(index: 5, price: 101),
                            candles: hourly(10), timeframe: .h1)
        #expect(m.line == "+$1.00 · +1.0% · 0 candles · 0 minutes")
    }

    @Test func aStockAcrossTheWeekendShowsTradingAndCalendarTime() {
        // Friday 15:30 and 16:30 bars, then Monday 9:30 onwards (hourly bars, US session).
        let friday = 1_764_343_800.0 // a Friday 15:30 UTC-ish anchor; only differences matter
        var series = [Candle(t: friday, o: 1, h: 1, l: 1, c: 1, v: 1)]
        let monday = friday + 66 * 3600 // the next bar, 66 hours later
        series += (0..<13).map { Candle(t: monday + Double($0) * 3600, o: 1, h: 1, l: 1, c: 1, v: 1) }
        let m = Measurement(from: .init(index: 0, price: 200), to: .init(index: 13, price: 210),
                            candles: series, timeframe: .h1)
        #expect(m.candles == 13)
        #expect(m.calendarDiffers)
        #expect(m.parts.suffix(2) == ["13 hours trading", "3 days 6 hours on the calendar"])
    }

    @Test func logScaleBoxUsesTheViewportMapping() {
        let vp = ChartViewport(firstIndex: 0, visibleCount: 20, priceRange: 100...400,
                               plot: CGRect(x: 0, y: 0, width: 200, height: 300), scale: .log, candleCount: 20)
        let rect = MeasureGeometry.rect(from: .init(index: 2, price: 100), to: .init(index: 6, price: 200), viewport: vp)
        // On a log scale 200 sits half way between 100 and 400.
        #expect(abs(rect.minY - 150) < 0.001)
        #expect(abs(rect.maxY - 300) < 0.001)
        #expect(abs(rect.minX - vp.x(index: 2)) < 0.001)
        #expect(abs(rect.maxX - vp.x(index: 6)) < 0.001)
        // Backwards gives the same box.
        #expect(MeasureGeometry.rect(from: .init(index: 6, price: 200), to: .init(index: 2, price: 100), viewport: vp) == rect)
    }

    @Test func durations() {
        #expect(Measurement.duration(45 * 60) == "45 minutes")
        #expect(Measurement.duration(3600) == "1 hour")
        #expect(Measurement.duration(90 * 60) == "1 hour 30 minutes")
        #expect(Measurement.duration(3 * 86_400) == "3 days")
    }
}

@MainActor
@Suite struct LevelStoreTests {
    private func fresh() -> LevelStore {
        let name = "levels-tests-\(UUID().uuidString)"
        return LevelStore(defaults: UserDefaults(suiteName: name)!)
    }

    @Test func addMoveRemovePersist() {
        let name = "levels-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        let store = LevelStore(defaults: defaults)
        guard case .added(let a) = store.add(1650, note: "last week's floor", for: "eth") else { Issue.record("not added"); return }
        store.add(1725, for: "ETH")
        #expect(store.levels(for: "ETH").map(\.price) == [1725, 1650])
        store.move(a.id, to: 1640, for: "ETH")
        // A second store on the same defaults reads the same list back.
        let again = LevelStore(defaults: defaults)
        #expect(again.levels(for: "ETH").map(\.price) == [1725, 1640])
        #expect(again.levels(for: "ETH").last?.note == "last week's floor")
        again.remove(a.id, for: "ETH")
        #expect(LevelStore(defaults: defaults).levels(for: "ETH").map(\.price) == [1725])
        #expect(LevelStore(defaults: defaults).levels(for: "BTC").isEmpty)
    }

    @Test func capAndDuplicates() {
        let store = fresh()
        for i in 0..<LevelStore.cap { store.add(1000 + Double(i) * 10, for: "ETH") }
        #expect(store.add(2000, for: "ETH") == .atCap)
        if case .exists = store.add(1000, for: "ETH") {} else { Issue.record("expected exists") }
        #expect(store.levels(for: "ETH").count == LevelStore.cap)
    }

    @Test func nearestFirst() {
        let store = fresh()
        for p in [1600.0, 1725, 1650] { store.add(p, for: "ETH") }
        #expect(store.nearest(for: "ETH", last: 1690).map(\.price) == [1725, 1650, 1600])
    }
}

/// Lane engine2: dragging a level's tag, and the two-finger-tap measure.
@MainActor
@Suite struct LevelDragTests {
    private func store() -> LevelStore {
        LevelStore(defaults: UserDefaults(suiteName: "levels-drag-\(UUID().uuidString)")!)
    }

    private var viewport: ChartViewport {
        ChartViewport(firstIndex: 0, visibleCount: 20, priceRange: 1600...1700,
                      plot: CGRect(x: 0, y: 0, width: 300, height: 200), scale: .linear, candleCount: 0)
    }

    @Test func aDragNearASnapPointLandsOnIt() {
        let t = LevelMath.dragTarget(price: 1649.4, candles: [], visible: 0...0, visibleRange: 1600...1700, last: 1620)
        #expect(t.price == 1650 && t.snapped)
        let free = LevelMath.dragTarget(price: 1644.0, candles: [], visible: 0...0, visibleRange: 1600...1700, last: 1620)
        #expect(free.price == 1644.0 && !free.snapped)
    }

    @Test func aDragNeverSnapsAcrossTheLastPrice() {
        // 1,620.6 is just above the last price 1,620.5; the round 1,620 is below it: no snap.
        let t = LevelMath.dragTarget(price: 1620.6, candles: [], visible: 0...0, visibleRange: 1600...1700, last: 1620.5)
        #expect(t.price == 1620.6 && !t.snapped)
    }

    @Test func theModelShowsTheLivePriceAndStoresOnLift() {
        let s = store()
        let model = LevelsModel(symbol: "ETH", store: s)
        guard case .added(let level) = s.add(1630, for: "ETH") else { Issue.record("not added"); return }
        let mark = model.marks(candleCount: 10, viewport: viewport)[0]
        #expect(mark.isDraggable)
        model.dragged(mark, price: 1630, phase: .began, candles: [], viewport: viewport, last: 1620)
        model.dragged(mark, price: 1649.2, phase: .changed, candles: [], viewport: viewport, last: 1620)
        #expect(model.drag?.price == 1650)
        #expect(model.shownLevels.first?.price == 1650)
        #expect(s.levels(for: "ETH").first?.price == 1630, "stored only on lift")
        model.dragged(mark, price: 1662.3, phase: .ended, candles: [], viewport: viewport, last: 1620)
        #expect(model.drag == nil)
        #expect(s.levels(for: "ETH").first?.price == 1662.3)
        // A cancelled drag leaves the level where it was.
        let mark2 = model.marks(candleCount: 10, viewport: viewport)[0]
        model.dragged(mark2, price: 1662.3, phase: .began, candles: [], viewport: viewport, last: 1620)
        model.dragged(mark2, price: 1690, phase: .changed, candles: [], viewport: viewport, last: 1620)
        model.dragged(mark2, price: 1690, phase: .cancelled, candles: [], viewport: viewport, last: 1620)
        #expect(s.levels(for: "ETH").first?.id == level.id)
        #expect(s.levels(for: "ETH").first?.price == 1662.3)
    }

    @Test func aTwoFingerTapStartsAMeasureThatFollowsTheCrosshair() {
        let model = LevelsModel(symbol: "ETH", store: store())
        model.twoFingerTapped(index: 12, price: 1640)
        #expect(model.measure?.from == MeasurePoint(index: 12, price: 1640))
        model.follow(Crosshair(index: 18, price: 1666, location: .zero))
        #expect(model.measure?.to == MeasurePoint(index: 18, price: 1666))
        model.follow(nil)
        #expect(model.measure?.to == MeasurePoint(index: 18, price: 1666), "stays when the finger lifts")
    }

    @Test func dragPriceFollowsTheFingerAndStaysInThePlot() {
        let v = viewport
        let markY = v.y(price: 1650)
        #expect(abs(ChartEngine.dragPrice(viewport: v, markY: markY, startY: 100, fingerY: 120) - v.price(y: markY + 20)) < 1e-9)
        #expect(ChartEngine.dragPrice(viewport: v, markY: markY, startY: 100, fingerY: 900) == 1600)
    }
}
