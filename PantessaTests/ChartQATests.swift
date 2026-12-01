import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import Pantessa

// Lane qa (squad ios-chart round 3): the open items chased to ground, odd data, politeness.

private func candles(_ n: Int, from t0: Double = 1_790_000_000, step: Double = 3600, base: Double = 1000) -> [Candle] {
    (0..<n).map { i in
        let c = base + Double(i)
        return Candle(t: t0 + Double(i) * step, o: c - 0.5, h: c + 2, l: c - 2, c: c, v: 10 + Double(i % 7))
    }
}

private func viewport(first: Double, count: Double = 60, candles n: Int, range: ClosedRange<Double> = 900...1100) -> ChartViewport {
    ChartViewport(firstIndex: first, visibleCount: count, priceRange: range, plot: CGRect(x: 0, y: 0, width: 300, height: 300),
                  scale: .linear, candleCount: n)
}

@MainActor
private func composer() -> ChartComposer {
    let defaults = UserDefaults(suiteName: "qa-tests-\(UUID().uuidString)")!
    let calls = ChartCallsStore(symbol: "ETH", fetchPlotted: { _ in [] }, fetchRecord: { _, _ in throw APIError.offline })
    let levels = LevelsModel(symbol: "ETH", store: LevelStore(defaults: defaults))
    return ChartComposer(symbol: "eth", studies: StudySet(defaults: defaults, override: [.ma20]), calls: calls, levels: levels)
}

// MARK: - Open items

@Suite struct QAStudyCacheTests {
    /// history.md's "theoretical" case: a poll revises a CLOSED candle while the live one is
    /// bit-identical. The old key (count, first/last t, last OHLV) kept the stale series.
    @Test func aRevisedClosedCandleWithTheLastUnchangedRecomputes() {
        let cache = StudySeriesCache()
        var series = candles(50)
        let a = cache.series(for: series) { StudyMath.sma($0, period: 5) }
        let old = series[40]
        series[40] = Candle(t: old.t, o: old.o, h: old.h + 500, l: old.l, c: old.c + 500, v: old.v)
        let b = cache.series(for: series) { StudyMath.sma($0, period: 5) }
        #expect(a[42] != b[42])
        #expect(b == StudyMath.sma(series, period: 5))
        #expect(cache.computeCount == 2)
    }

    @Test func anUnchangedSeriesIsComputedOnceEvenAsANewArray() {
        let cache = StudySeriesCache()
        let series = candles(3_000)
        for _ in 0..<50 { _ = cache.series(for: series) { StudyMath.sma($0, period: 200) } }
        // A poll that changed nothing hands over an equal array in a new buffer.
        let copy = series.map { $0 }
        for _ in 0..<50 { _ = cache.series(for: copy) { StudyMath.sma($0, period: 200) } }
        #expect(cache.computeCount == 1)
    }

    @Test func theLayerFollowsARevisionThroughItsCache() {
        let layer = MovingAverageLayer(period: 3)
        var series = candles(30)
        let before = layer.priceExtent(candles: series, visible: 20...29)
        series[25] = Candle(t: series[25].t, o: 1, h: 5_000, l: 1, c: 4_000, v: 1)
        let after = layer.priceExtent(candles: series, visible: 20...29)
        #expect(before != after)
    }
}

@MainActor
@Suite struct QAPrependTests {
    /// screen.md: does the composer's shift of the levels' indices double-shift now that the
    /// engine anchors by time? A measure with no finger down: shifted once, same candles.
    @Test func anOpenMeasureFollowsItsCandlesAcrossAPrepend() {
        let c = composer()
        let old = candles(380, from: 1_790_000_000 + 600 * 3600)
        c.levels.measure = .init(from: MeasurePoint(index: 100, price: 1100), to: MeasurePoint(index: 150, price: 1150))
        c.levels.press = .init(price: 1120, pressed: nil, index: 200, level: nil)
        let new = candles(600) + old
        c.historyPrepended(600)
        let m = c.levels.measure!
        #expect(new[m.from.index].t == old[100].t)
        #expect(new[m.to!.index].t == old[150].t)
        #expect(new[c.levels.press!.index].t == old[200].t)
    }

    /// The finger is down, the second point follows the crosshair, and the ENGINE shifts the
    /// crosshair. Order 1: the composer hears the count first, then the engine's write.
    @Test func aFollowingMeasureIsShiftedOnceWhenTheCountComesFirst() {
        let c = composer()
        c.levels.measure = .init(from: MeasurePoint(index: 100, price: 1100), to: nil)
        c.crosshair = Crosshair(index: 150, price: 1150, location: .zero)
        #expect(c.levels.measure?.to?.index == 150)
        c.historyPrepended(600)
        c.crosshair = Crosshair(index: 750, price: 1150, location: .zero)   // the engine's shifted write
        #expect(c.levels.measure?.from.index == 700)
        #expect(c.levels.measure?.to?.index == 750)
    }

    /// Order 2: the engine's shifted crosshair arrives before the count. Before the fix this
    /// left `to` at 1,350 (shifted twice).
    @Test func aFollowingMeasureIsShiftedOnceWhenTheEngineComesFirst() {
        let c = composer()
        c.levels.measure = .init(from: MeasurePoint(index: 100, price: 1100), to: nil)
        c.crosshair = Crosshair(index: 150, price: 1150, location: .zero)
        c.crosshair = Crosshair(index: 750, price: 1150, location: .zero)
        c.historyPrepended(600)
        #expect(c.levels.measure?.from.index == 700)
        #expect(c.levels.measure?.to?.index == 750)
    }

    /// The real store: a page prepended while a measure is open, through `ensureHistory`.
    @Test func aPrependThroughTheStoreKeepsTheMeasureOnItsCandles() async {
        let src = QASource()
        let window = candles(180, from: 1_790_000_000 + 800 * 3600)
        src.window = Self.response(window, warmup: candles(200, from: 1_790_000_000 + 600 * 3600))
        src.page = OlderCandlesResponse(source: "coinbase", feed: "coinbase", older: candles(600), exhausted: false)
        let store = ChartStore(symbol: "ETH", api: APIClient(base: URL(string: "http://127.0.0.1:9")!), history: src)
        await store.loadCandles(.h1)
        #expect(store.candles.count == 380)
        let c = composer()
        let fromT = store.candles[10].t, toT = store.candles[40].t
        c.levels.measure = .init(from: MeasurePoint(index: 10, price: 1100), to: MeasurePoint(index: 40, price: 1150))
        let added = await store.ensureHistory(for: viewport(first: 5, candles: 380))
        c.historyPrepended(added)
        #expect(added == 600)
        #expect(store.candles[c.levels.measure!.from.index].t == fromT)
        #expect(store.candles[c.levels.measure!.to!.index].t == toT)
    }

    static func response(_ c: [Candle], warmup: [Candle]? = nil, feed: String = "coinbase") -> CandlesResponse {
        var r = CandlesResponse(symbol: "ETH", label: "ETH / USD", source: feed, feed: feed, tf: "1h",
                                candles: c, last: c.last?.c, changePct24h: nil, error: nil)
        r.warmup = warmup
        return r
    }
}

@MainActor
@Suite struct QALevelFlagTests {
    /// engine2.md item 1: before the engine's first publish the flag was parked on the latest
    /// candle (mid-chart once the plot is fitted) and the tag stepped left of it; both jumped on
    /// the first publish. Now: no flag until the viewport is known, the tag stays at the axis.
    /// Lane finish (rewritten after the design pass): a level has no flag of its own; its tag ON the
    /// price axis is the target. Before the first viewport there is no mark at all (where the
    /// axis is is not known); from the first viewport on, the target is on the axis at the
    /// level's price, inside the plot's vertical range, and never mid-chart.
    @Test func noLevelTargetBeforeTheFirstViewportAndOnTheAxisAfter() {
        let defaults = UserDefaults(suiteName: "qa-flags-\(UUID().uuidString)")!
        let model = LevelsModel(symbol: "ETH", store: LevelStore(defaults: defaults))
        _ = model.store.add(1050, for: "ETH")
        #expect(model.marks(candleCount: 380).isEmpty)
        let layer = model.layers(last: 1040, candleCount: 380, viewport: nil).first as? LevelsLayer
        #expect(layer?.flagIndex == nil)
        let plot = CGRect(x: 0, y: 0, width: 330, height: 300)
        var v = ChartViewport.fitLatest(count: 380, plot: plot)
        v.priceRange = 1000...1100
        #expect((model.layers(last: 1040, candleCount: 380, viewport: v).first as? LevelsLayer)?.flagIndex == nil,
                "the tag stays at the axis")
        let marks = model.marks(candleCount: 380, viewport: v)
        #expect(marks.count == 1)
        #expect(marks[0].anchor == .trailingEdge)
        let c = ChartRender.flagCenter(for: marks[0], viewport: v)
        #expect(c.x == plot.maxX + ChartRender.trailingEdgeInset, "on the price axis, right of the plot")
        #expect(abs(c.y - v.y(price: 1050)) < 1e-9, "at the level's price")
        #expect(c.y >= plot.minY && c.y <= plot.maxY)
        // Whatever the candles are doing: a viewport scrolled back in time puts it in the same place.
        var back = v
        back.firstIndex -= 100
        #expect(ChartRender.flagCenter(for: model.marks(candleCount: 380, viewport: back)[0], viewport: back).x == c.x)
    }
}

@MainActor
@Suite struct QASeriesReplacedTests {
    @Test func theFirstSeriesClearsNothing() {
        let c = composer()
        c.levels.measure = .init(from: MeasurePoint(index: 1, price: 1), to: nil)
        c.seriesReplaced(version: 1, candles: candles(10), timeframe: .h1)
        #expect(c.levels.measure != nil)
    }

    /// Back from an hour in the background: the store reloads a NEW series (never splices). The
    /// crosshair, a measure, the price card and a call no longer on these candles go.
    @Test func aNewSeriesDropsWhatHeldOldIndices() {
        let c = composer()
        c.seriesReplaced(version: 1, candles: candles(10), timeframe: .h1)
        c.crosshair = Crosshair(index: 5, price: 1, location: .zero)
        c.levels.measure = .init(from: MeasurePoint(index: 1, price: 1), to: nil)
        c.calls.selection = .call(handle: "a", postId: "gone")
        c.seriesReplaced(version: 2, candles: candles(10), timeframe: .h1)
        #expect(c.crosshair == nil)
        #expect(c.levels.measure == nil)
        #expect(c.levels.press == nil)
        #expect(c.calls.selection == nil)
        #expect(c.dock == .none)
    }

    @Test func theStoreBumpsTheVersionOnAReloadNotOnAPoll() async {
        let src = QASource()
        let first = candles(180, from: 1_790_000_000 + 200 * 3600)
        src.window = QAPrependTests.response(first, warmup: candles(200))
        let store = ChartStore(symbol: "ETH", api: APIClient(base: URL(string: "http://127.0.0.1:9")!), history: src)
        await store.loadCandles(.h1)
        let v1 = store.seriesVersion
        // A poll one candle on: merged, same series.
        src.window = QAPrependTests.response(candles(180, from: 1_790_000_000 + 201 * 3600))
        await store.loadCandles(.h1)
        #expect(store.seriesVersion == v1)
        // An hour asleep on 1m-like gaps: the poll does not overlap, so the store reloads.
        src.window = QAPrependTests.response(candles(180, from: 1_790_000_000 + 2_000 * 3600), warmup: candles(200, from: 1_790_000_000 + 1_800 * 3600))
        await store.loadCandles(.h1)
        #expect(store.seriesVersion != v1)
        let expectedFirst: Double = 1_790_000_000 + 1_800 * 3600
        #expect(abs((store.candles.first?.t ?? 0) - expectedFirst) < 1)
    }
}

// MARK: - Calls: the route's count is never shown as the tally

@Suite struct QACallsTallyTests {
    @Test func aChipWithoutItsRecordSaysNoNumber() {
        let row = PlottedRow(handle: "dcinvestor", symbol: "ETH", name: nil, verified: false, calls: 98)
        let spoken = CallsFilterRow.spoken(row, tally: nil, on: true)
        #expect(!spoken.contains("98"))
        let withTally = CallsFilterRow.spoken(row, tally: CalledTally(total: 63, right: 30, wrong: 20, flat: 8, open: 5), on: true)
        #expect(withTally.contains("called it 30"))
        #expect(!withTally.contains("98"))
    }
}

// MARK: - Odd data

@MainActor
@Suite struct QAOddDataTests {
    private func flat(_ n: Int, price: Double = 5) -> [Candle] {
        (0..<n).map { Candle(t: 1_790_000_000 + Double($0) * 3600, o: price, h: price, l: price, c: price, v: 1) }
    }

    @Test(arguments: [0, 1, 2, 11])
    func shortSeriesNeverCrash(_ n: Int) {
        let s = candles(n)
        let v = ChartViewport.fitLatest(count: n, plot: CGRect(x: 0, y: 0, width: 330, height: 300))
        #expect(v.visibleCount >= ChartViewport.minVisible)
        #expect(v.firstIndex.isFinite)
        _ = v.visibleIndices
        let r = ChartViewport.fitPrice(candles: s, visible: v.visibleIndices)
        #expect(r.lowerBound.isFinite && r.upperBound.isFinite && r.upperBound >= r.lowerBound)
        #expect(StudyMath.sma(s, period: 20).count == n)
        #expect(StudyMath.rsi(s).count == n)
        #expect(StudyMath.vwap(s).count == n)
        let read = ReadWriter.read(ReadInput(symbol: "ETH", timeframe: .h1, candles: s, quote: nil))
        #expect(!read.text.contains("nan") && !read.text.contains("inf"))
        let labels = ChartAxis.labels(s, ranks: ChartAxis.ranks(s), timeframe: .h1)
        #expect(labels.count == n)
        #expect(CallPlacement.place([], candles: s, timeframe: .h1).isEmpty)
    }

    @Test func aFlatSeriesHasARealRangeAndSaneStudies() {
        let s = flat(120)
        let r = ChartViewport.fitPrice(candles: s, visible: 0...119)
        #expect(r.upperBound > r.lowerBound)
        var v = viewport(first: 60, candles: 120, range: r)
        v.priceRange = r
        #expect(v.y(price: 5).isFinite)
        let rsi = StudyMath.rsi(s).compactMap { $0 }
        #expect(rsi.allSatisfy { $0.isFinite })
        let read = ReadWriter.read(ReadInput(symbol: "ETH", timeframe: .h1, candles: s, quote: ReadQuote(last: 5, chgPct: 0, session: "24/7")))
        #expect(!read.text.lowercased().contains("nan"))
        let m = Measurement(from: MeasurePoint(index: 0, price: 5), to: MeasurePoint(index: 10, price: 5), candles: s, timeframe: .h1)
        #expect(m.line.hasPrefix("$0.00 · 0.0%"))
    }

    @Test func zeroAndMissingVolume() throws {
        let json = #"{"t":1790000000,"o":1,"h":2,"l":0.5,"c":1.5}"#.data(using: .utf8)!
        let c = try JSONDecoder().decode(Candle.self, from: json)
        #expect(c.v == 0)
        let s = (0..<50).map { Candle(t: 1_790_000_000 + Double($0) * 3600, o: 1, h: 2, l: 0.5, c: 1.5, v: 0) }
        #expect(StudyMath.vwap(s).allSatisfy { $0 == nil || $0!.isFinite })
        #expect(StudyMath.volumeAverage(s, period: 20).compactMap { $0 }.allSatisfy { $0 == 0 })
        let read = ReadWriter.read(ReadInput(symbol: "ETH", timeframe: .h1, candles: s, quote: nil))
        #expect(!read.text.lowercased().contains("nan") && !read.text.contains("inf"))
    }

    @Test func aHugeWickStaysInsideTheFittedRange() {
        var s = candles(60)
        s[30] = Candle(t: s[30].t, o: 1030, h: 1_000_000, l: 0.0001, c: 1030, v: 10)
        let r = ChartViewport.fitPrice(candles: s, visible: 0...59)
        #expect(r.contains(1_000_000) && r.contains(0.0001))
        let log = ChartViewport.fitPrice(candles: s, visible: 0...59, scale: .log)
        #expect(log.lowerBound > 0)
    }

    @Test(arguments: [0.000_003_21, 1_234_567.89])
    func extremePricesFormatAndMeasure(_ p: Double) {
        let s = candles(30, base: p).map { Candle(t: $0.t, o: p, h: p * 1.01, l: p * 0.99, c: p * (1 + Double(Int($0.t) % 3) / 1000), v: 1) }
        let r = ChartViewport.fitPrice(candles: s, visible: 0...29)
        let step = ChartAxis.niceStep(span: r.upperBound - r.lowerBound, target: 6)
        let ticks = ChartAxis.priceTicks(range: r, step: step)
        #expect(!ticks.isEmpty && ticks.count < 50)
        let labels = ticks.map { ChartAxis.priceLabel($0, step: step) }
        #expect(Set(labels).count == labels.count)   // no two ticks print the same
        #expect(!Format.price(p).contains("e"))
        let m = Measurement(from: MeasurePoint(index: 0, price: p), to: MeasurePoint(index: 5, price: p * 1.02), candles: s, timeframe: .h1)
        #expect(m.line.contains("+2.0%"))
    }

    @Test func aStockSeriesWithGapsReadsCalendarTime() {
        // Two sessions with a weekend between: index distance is not calendar distance.
        var s = (0..<7).map { Candle(t: 1_790_000_000 + Double($0) * 3600, o: 10, h: 11, l: 9, c: 10, v: 5) }
        s += (0..<7).map { Candle(t: 1_790_000_000 + 3 * 86_400 + Double($0) * 3600, o: 10, h: 11, l: 9, c: 10, v: 5) }
        let m = Measurement(from: MeasurePoint(index: 0, price: 10), to: MeasurePoint(index: 13, price: 11), candles: s, timeframe: .h1)
        #expect(m.calendarDiffers)
        #expect(m.line.contains("on the calendar"))
        let labels = ChartAxis.labels(s, ranks: ChartAxis.ranks(s), timeframe: .h1)
        #expect(labels.count == s.count)
    }

    /// The chart prints dates and numbers in ONE locale whatever the device is set to.
    @Test func datesAndNumbersIgnoreACommaDecimalDayMonthDevice() {
        let date = Date(timeIntervalSince1970: 1_790_000_000)
        let a = Format.candleTime(date, timeframe: .d1)
        #expect(a.range(of: #"^[A-Z][a-z]{2} \d{1,2}, \d{4}$"#, options: .regularExpression) != nil)
        #expect(Format.price(1234.5) == "$1,234.50")
        #expect(CallWords.move(0.0153) == "+1.5%")
        #expect(Format.utcDay(date) == "21 Sep 2026")
    }
}

// MARK: - Politeness

@Suite struct QABackoffTests {
    @Test func aFailingRouteWaitsLongerEachTimeNeverUnderTheBase() {
        #expect(Backoff.interval(base: 20, failures: 0) == 20)
        #expect(Backoff.interval(base: 20, failures: 1) == 40)
        #expect(Backoff.interval(base: 20, failures: 3) == 160)
        #expect(Backoff.interval(base: 20, failures: 30) == 300)
        #expect(Backoff.interval(base: 60, failures: 1) == 120)
        for f in 0..<20 { #expect(Backoff.interval(base: 20, failures: f) >= 20) }
    }

    @Test func nothingPollsFasterThanTwentySeconds() {
        #expect(ChartStore.quoteInterval >= 20)
        for tf in Timeframe.allCases { #expect(tf.refreshInterval >= 20) }
    }
}

@MainActor
@Suite(.serialized) struct QASessionCacheTests {
    /// Leave a chart and come back within a poll interval: no candle read.
    @Test func comingBackToAFreshChartReadsNothing() async {
        ChartSeriesCache.reset()
        let src = QASource()
        src.window = QAPrependTests.response(candles(180, from: 1_790_000_000 + 200 * 3600), warmup: candles(200))
        let first = ChartStore(symbol: "QA1", api: APIClient(base: URL(string: "http://127.0.0.1:9")!), history: src)
        first.keepsSeries = true
        await first.loadCandles(.h1)
        #expect(src.windowCalls == 1)
        let again = ChartStore(symbol: "QA1", api: APIClient(base: URL(string: "http://127.0.0.1:9")!), history: src)
        again.keepsSeries = true
        let run = Task { await again.run(timeframe: .h1) }
        try? await Task.sleep(for: .milliseconds(300))
        run.cancel()
        #expect(src.windowCalls == 1)
        #expect(again.candles.count == 380)
        #expect(ChartSeriesCache.fresh(symbol: "QA1", timeframe: .h1, now: Date().addingTimeInterval(61)) == nil)
        ChartSeriesCache.reset()
    }
}

/// A scripted source that counts its reads.
final class QASource: CandleHistorySource, @unchecked Sendable {
    private let lock = NSLock()
    private var _window: CandlesResponse?
    private var _page: OlderCandlesResponse?
    private var _windowCalls = 0
    var window: CandlesResponse? { get { lock.withLock { _window } } set { lock.withLock { _window = newValue } } }
    var page: OlderCandlesResponse? { get { lock.withLock { _page } } set { lock.withLock { _page = newValue } } }
    var windowCalls: Int { lock.withLock { _windowCalls } }

    func window(symbol: String, timeframe: Timeframe, warmup: Bool) async throws -> CandlesResponse {
        try lock.withLock {
            _windowCalls += 1
            guard let w = _window else { throw APIError.offline }
            return w
        }
    }

    func older(symbol: String, timeframe: Timeframe, before: Int) async throws -> OlderCandlesResponse {
        guard let p = page else { throw APIError.offline }
        return p
    }
}

// MARK: - Accessibility wiring (not looks)

@MainActor
@Suite struct QAAnnouncementTests {
    @Test func whatOpensUnderTheChartIsSaid() {
        let c = composer()
        #expect(c.announcement == nil)
        c.pressPrice(1650, index: 10, candles: candles(60), last: 1040)
        #expect(c.dock == .price)
        #expect(c.announcement?.contains("$") == true)
        c.levels.measureFromHere()
        c.sync()
        #expect(c.dock == .measure)
        #expect(c.announcement?.hasPrefix("Measuring from") == true)
        c.tapMark(ChartMark(id: CallMarkID.stack(["1", "2", "3"]), index: 20, price: 1650, kind: "stack"), candleCount: 60)
        #expect(c.dock == .stack)
        #expect(c.announcement == "3 calls on this candle, listed below the chart.")
        c.closeDock()
        #expect(c.announcement == nil)
    }

    /// A level can be kept, read and removed through the model the accessibility actions call,
    /// with no chart gesture.
    @Test func aLevelWithoutAGesture() {
        let c = composer()
        guard case .added(let level) = c.levels.store.add(1650, for: "ETH") else { Issue.record("not added"); return }
        #expect(c.levels.levels.map(\.price) == [1650])
        #expect(LevelMath.distanceSpoken(price: 1650, last: 1600).isEmpty == false)
        c.levels.remove(level.id)
        #expect(c.levels.levels.isEmpty)
    }
}

// MARK: - Politeness, counted at the URL layer

/// Counts every request a chart makes, answering from the saved fixtures.
final class QACountingSite: URLProtocol {
    nonisolated(unsafe) static var paths: [String] = []
    nonisolated(unsafe) static var failCandles = false
    private static let lock = NSLock()

    static func reset(failCandles: Bool = false) { lock.withLock { paths = []; self.failCandles = failCandles } }
    static func count(_ path: String) -> Int { lock.withLock { paths.filter { $0 == path }.count } }
    static var total: Int { lock.withLock { paths.count } }

    static func client() -> APIClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [QACountingSite.self]
        return APIClient(session: URLSession(configuration: config), base: URL(string: "https://count.test")!)
    }

    private static func fixture(_ name: String) -> Data {
        let base = (name as NSString).deletingPathExtension
        guard let url = Bundle(for: QACountingSite.self).url(forResource: base, withExtension: "json") else { return Data("{}".utf8) }
        return (try? Data(contentsOf: url)) ?? Data("{}".utf8)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let path = request.url?.path ?? ""
        let fail = Self.lock.withLock { Self.paths.append(path); return Self.failCandles && path.hasSuffix("candles") }
        let body: Data
        switch path {
        case "/api/charts/candles": body = Self.fixture("candles-btc-1h.json")
        case "/api/quotes": body = Self.fixture("quotes.json")
        case "/api/x/handles": body = Self.fixture("x-handles-eth.json")
        case "/api/x/record": body = Self.fixture("x-record-dcinvestor-eth.json")
        default: body = Data("{}".utf8)
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: fail ? 503 : 200, httpVersion: nil,
                                       headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: fail ? Data(#"{"error":"down"}"#.utf8) : body)
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor
@Suite(.serialized) struct QANetworkCountTests {
    /// One chart open: the candles (with warm-up), the quote, the accounts, up to three records.
    @Test func oneChartOpenMakesAtMostSixRequests() async {
        QACountingSite.reset()
        ChartSeriesCache.reset()
        let api = QACountingSite.client()
        let store = ChartStore(symbol: "BTC", api: api)
        store.keepsSeries = false
        let calls = ChartCallsStore(symbol: "ETH", fetchPlotted: { try await api.plotted(symbol: $0) },
                                    fetchRecord: { try await api.calledRecord(handle: $0, symbol: $1) })
        let run = Task { await store.run(timeframe: .h1) }
        await calls.open()
        try? await Task.sleep(for: .milliseconds(800))
        run.cancel()
        #expect(QACountingSite.count("/api/charts/candles") == 1)
        #expect(QACountingSite.count("/api/quotes") == 1)
        #expect(QACountingSite.count("/api/x/handles") == 1)
        #expect(QACountingSite.count("/api/x/record") <= 3)
        #expect(QACountingSite.total <= 6)
        // Open the same market's calls again in the session: nothing is read again.
        let before = QACountingSite.total
        await calls.open()
        #expect(QACountingSite.total == before)
    }

    /// Leave and come back inside a poll interval: the quote is read again, the candles are not.
    @Test func comingBackReadsTheQuoteNotTheCandles() async {
        QACountingSite.reset()
        ChartSeriesCache.reset()
        let api = QACountingSite.client()
        let first = ChartStore(symbol: "BTC", api: api)
        let r1 = Task { await first.run(timeframe: .h1) }
        try? await Task.sleep(for: .milliseconds(600))
        r1.cancel()
        let second = ChartStore(symbol: "BTC", api: api)
        let r2 = Task { await second.run(timeframe: .h1) }
        try? await Task.sleep(for: .milliseconds(600))
        r2.cancel()
        #expect(QACountingSite.count("/api/charts/candles") == 1)
        #expect(QACountingSite.count("/api/quotes") == 2)
        #expect(second.phase == .loaded)
        ChartSeriesCache.reset()
    }
}
