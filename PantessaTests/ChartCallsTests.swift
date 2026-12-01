import Foundation
import Testing
@testable import Pantessa

// Lane calls (squad ios-chart, 2026-11-30): placing calls on candles, stacking, the store's
// statuses and politeness. Fixtures are real responses saved from www.pantessa.com.

private final class CallsBundleMarker {}

private func callsFixture(_ name: String) throws -> Data {
    let url = try #require(Bundle(for: CallsBundleMarker.self).url(forResource: name, withExtension: "json"), "missing \(name).json")
    return try Data(contentsOf: url)
}

private func realRecord() throws -> CalledRecord {
    guard case .ready(let record) = try JSONDecoder().decode(RecordResponse.self, from: callsFixture("x-record-dcinvestor-eth")) else {
        Issue.record("fixture is not ready"); throw CancellationError()
    }
    return record
}

private func call(_ id: String, at ms: Double, stance: String = "bull", verdict: String = "right", pct: Double = 0.1, priceAt: Double? = nil) -> CalledCall {
    let price = priceAt.map { ",\"priceAt\":\($0)" } ?? ""
    let json = #"{"postId":"\#(id)","url":"https://x.com/a/status/\#(id)","text":"t","postedAt":\#(ms),"stance":"\#(stance)","verdict":"\#(verdict)","judgedPct":\#(pct),"origin":"scan","target":null\#(price)}"#
    return try! JSONDecoder().decode(CalledCall.self, from: Data(json.utf8))
}

/// Hourly candles from t0, every hour, `n` of them, close = 100 + i.
private func hourly(_ n: Int, from t0: Double = 1_700_000_000) -> [Candle] {
    (0..<n).map { i in Candle(t: t0 + Double(i) * 3600, o: 100, h: 110 + Double(i), l: 90 - Double(i) * 0.1, c: 100 + Double(i), v: 1) }
}

struct CallPlacementTests {
    @Test func aPostBelongsToTheCandleWhoseIntervalHoldsIt() {
        let c = hourly(10)
        let t0 = c[0].t * 1000
        #expect(CallPlacement.candleIndex(postedAtMs: t0, candles: c, timeframe: .h1)?.index == 0)
        #expect(CallPlacement.candleIndex(postedAtMs: t0 + 3_599_999, candles: c, timeframe: .h1)?.index == 0)
        #expect(CallPlacement.candleIndex(postedAtMs: t0 + 3_600_000, candles: c, timeframe: .h1)?.index == 1)
        #expect(CallPlacement.candleIndex(postedAtMs: t0 + 9.5 * 3_600_000, candles: c, timeframe: .h1)?.index == 9)
    }

    @Test func beforeTheFirstOrAfterTheLastIsNotOnThisChart() {
        let c = hourly(10)
        let t0 = c[0].t * 1000
        #expect(CallPlacement.candleIndex(postedAtMs: t0 - 1, candles: c, timeframe: .h1) == nil)
        #expect(CallPlacement.candleIndex(postedAtMs: t0 + 10 * 3_600_000, candles: c, timeframe: .h1) == nil)
        #expect(CallPlacement.candleIndex(postedAtMs: t0, candles: [], timeframe: .h1) == nil)
    }

    @Test func aPostWhileTheMarketWasClosedGoesToTheNextCandleThatOpens() {
        // Two sessions: candles at 0..2h, then a gap, then 20h..22h.
        let t0 = 1_700_000_000.0
        let c = [0, 1, 2, 20, 21, 22].map { Candle(t: t0 + Double($0) * 3600, o: 1, h: 2, l: 0.5, c: 1, v: 1) }
        let night = (t0 + 10 * 3600) * 1000
        let spot = CallPlacement.candleIndex(postedAtMs: night, candles: c, timeframe: .h1)
        #expect(spot?.index == 3)
        #expect(spot?.closed == true)
        #expect(CallPlacement.candleIndex(postedAtMs: (t0 + 1.5 * 3600) * 1000, candles: c, timeframe: .h1)?.closed == false)
    }

    @Test func realStockCandlesSkipWeekends() throws {
        let response = try JSONDecoder().decode(CandlesResponse.self, from: callsFixture("candles-aapl-1d"))
        let c = response.candles
        // Find a gap longer than a day (a weekend) and post in the middle of it.
        let gap = try #require(zip(c, c.dropFirst()).enumerated().first { $0.element.1.t - $0.element.0.t > 86_400 * 1.5 })
        let mid = (gap.element.0.t + 86_400 + gap.element.1.t) / 2
        let spot = try #require(CallPlacement.candleIndex(postedAtMs: mid * 1000, candles: c, timeframe: .d1))
        #expect(spot.index == gap.offset + 1)
        #expect(spot.closed)
    }

    @Test func bearsHangAboveTheHighBullsBelowTheLow() {
        let c = hourly(5)
        let t0 = c[0].t * 1000
        let placed = CallPlacement.place([("a", [call("1", at: t0 + 1, stance: "bear"), call("2", at: t0 + 3_600_001)])], candles: c, timeframe: .h1)
        #expect(placed.count == 2)
        #expect(placed[0].above && placed[0].pinPrice == c[0].h)
        #expect(!placed[1].above && placed[1].pinPrice == c[1].l)
        // No priceAt: the candle's close is the posted price.
        #expect(placed[1].postedPrice == c[1].c)
    }

    @Test func callsOnOneCandleShareOnePinWithACount() {
        let c = hourly(20)
        let t0 = c[0].t * 1000
        let calls = [call("1", at: t0 + 10), call("2", at: t0 + 20, verdict: "wrong"), call("3", at: t0 + 5 * 3_600_000)]
        let placed = CallPlacement.place([("a", calls)], candles: c, timeframe: .h1)
        let pins = CallPlacement.cluster(placed, slotWidth: 40)
        #expect(pins.count == 2)
        #expect(pins[0].count == 2 && pins[0].kind == "stack")
        #expect(pins[1].kind == "hit")
        #expect(CallMarkID.parse(pins[0].id) == .stack(["1", "2"]))
        #expect(CallMarkID.parse(pins[1].id) == .call(handle: "a", postId: "3"))
    }

    @Test func narrowCandlesClusterSoPinsNeverOverlap() {
        #expect(CallPlacement.bucketSize(slotWidth: 40) == 1)
        #expect(CallPlacement.bucketSize(slotWidth: 28) == 1)
        #expect(CallPlacement.bucketSize(slotWidth: 20) == 2)
        #expect(CallPlacement.bucketSize(slotWidth: 3.3) == 9)
        let c = hourly(40)
        let t0 = c[0].t * 1000
        let calls = (0..<40).map { call("\($0)", at: t0 + Double($0) * 3_600_000 + 1) }
        let placed = CallPlacement.place([("a", calls)], candles: c, timeframe: .h1)
        let pins = CallPlacement.cluster(placed, slotWidth: 7)   // 4 candles a pin
        #expect(pins.count == 10)
        #expect(pins.allSatisfy { $0.count == 4 })
        // Pin centres are at least a pin apart.
        let xs = pins.map { Double($0.index) * 7 }
        #expect(zip(xs, xs.dropFirst()).allSatisfy { $1 - $0 >= Double(CallRules.pinWidth) })
    }

    @Test func theSelectedCallKeepsItsOwnPin() {
        let c = hourly(4)
        let t0 = c[0].t * 1000
        let placed = CallPlacement.place([("a", [call("1", at: t0 + 1), call("2", at: t0 + 2)])], candles: c, timeframe: .h1)
        let pins = CallPlacement.cluster(placed, slotWidth: 40, selected: "2")
        #expect(pins.count == 2)
        #expect(pins.contains { $0.id == "call:a:2" })
    }

    @Test func verdictsMapToMarkKinds() {
        #expect(CallMarkID.kind(.right) == "hit")
        #expect(CallMarkID.kind(.wrong) == "miss")
        #expect(CallMarkID.kind(.flat) == "flat")
        #expect(CallMarkID.kind(.open) == "open")
        #expect(CallMarkID.parse("level:1") == nil)
    }

    @Test func theOutcomeRunsThirtyDaysOrToTheLatestCandle() {
        let c = (0..<60).map { Candle(t: 1_700_006_400 + Double($0) * 86_400, o: 1, h: 2, l: 0.5, c: 1, v: 1) }
        let t0 = c[0].t * 1000
        let judged = CallPlacement.place([("a", [call("1", at: t0 + 1000, pct: 0.2, priceAt: 50)])], candles: c, timeframe: .d1)[0]
        let o = try! #require(CallOutcome.make(for: judged, candles: c, timeframe: .d1))
        #expect(o.startIndex == 0 && o.endIndex == 30 && !o.reachesLatest)
        #expect(o.startPrice == 50 && abs(o.endPrice - 60) < 1e-9)
        let open = CallPlacement.place([("a", [call("2", at: t0 + 50 * 86_400_000, verdict: "open", pct: -0.05)])], candles: c, timeframe: .d1)[0]
        let o2 = try! #require(CallOutcome.make(for: open, candles: c, timeframe: .d1))
        #expect(o2.endIndex == 59 && o2.reachesLatest)
    }

    @Test func movesAreWrittenLikeTheSite() {
        #expect(CallWords.move(0.0859) == "+8.6%")
        #expect(CallWords.move(-0.03) == "\u{2212}3.0%")
        #expect(CallWords.move(0.0001) == "0.0%")
    }

    @Test func theRealRecordCarriesThePostedPrice() throws {
        let record = try realRecord()
        #expect(record.calls.count == 63)
        #expect(record.calls.allSatisfy { $0.priceAt != nil })
    }
}

@MainActor
struct ChartCallsStoreTests {
    private final class Counter: @unchecked Sendable {
        let lock = NSLock()
        var plotted = 0
        var records: [String] = []
    }

    private func rows(_ pairs: [(String, Int)]) -> [PlottedRow] {
        pairs.map { PlottedRow(handle: $0.0, symbol: "ETH", name: nil, verified: false, calls: $0.1) }
    }

    @Test func oneHandlesReadAndAtMostThreeRecordsPerOpen() async throws {
        let counter = Counter()
        let record = try realRecord()
        let list = rows([("a", 5), ("b", 50), ("c", 20), ("d", 9), ("e", 1)])
        let store = ChartCallsStore(symbol: "eth",
            fetchPlotted: { _ in counter.lock.withLock { counter.plotted += 1 }; return list },
            fetchRecord: { h, _ in counter.lock.withLock { counter.records.append(h) }; return .ready(record) })
        await store.open()
        await store.open()
        #expect(counter.plotted == 1)
        #expect(Set(counter.records) == ["b", "c", "d"])
        #expect(store.chosen == ["b"])
        // Chips are by handle, not by record.
        #expect(store.chips.map(\.handle) == ["a", "b", "c", "d", "e"])
        await store.choose("e")
        await store.choose("b")
        #expect(counter.records.count == 4)
    }

    @Test func aPreferredAccountIsPinnedFirst() async throws {
        let record = try realRecord()
        let store = ChartCallsStore(symbol: "ETH", fetchPlotted: { _ in [PlottedRow(handle: "x", symbol: "ETH", name: nil, verified: false, calls: 99), PlottedRow(handle: "dcinvestor", symbol: "ETH", name: nil, verified: false, calls: 1)] },
                                    fetchRecord: { _, _ in .ready(record) })
        await store.open(prefer: "DCinvestor")
        #expect(store.chosen == ["dcinvestor"])
    }

    @Test func everyStatusIsAPlainNoteNeverAnError() async throws {
        let c = hourly(10)
        func store(_ answer: RecordResponse?, plotted: [PlottedRow]? = nil) async -> ChartCallsStore {
            let s = ChartCallsStore(symbol: "ETH",
                fetchPlotted: { _ in if let plotted { return plotted }; return [PlottedRow(handle: "a", symbol: "ETH", name: nil, verified: false, calls: 3)] },
                fetchRecord: { _, _ in if let answer { return answer }; throw APIError.offline })
            await s.open()
            return s
        }
        #expect(await store(nil, plotted: []).note(candles: c, timeframe: .h1) == CallsNote(text: "Nobody's calls are plotted on ETH yet.", howItWorks: true))
        #expect(await store(.scanning(progress: "Reading")).note(candles: c, timeframe: .h1)?.text.contains("still being read") == true)
        #expect(await store(.unscanned(reason: nil)).note(candles: c, timeframe: .h1)?.text == "@a has no record on ETH yet.")
        #expect(await store(.refused(reason: "No chart for this market.")).note(candles: c, timeframe: .h1)?.text == "No chart for this market.")
        #expect(await store(nil).note(candles: c, timeframe: .h1)?.text == "@a's record did not load.")
        // The handles list failing: no note, no pins.
        let failing = ChartCallsStore(symbol: "ETH", fetchPlotted: { _ in throw APIError.offline }, fetchRecord: { _, _ in throw APIError.offline })
        await failing.open()
        #expect(failing.accounts == .unavailable)
        #expect(failing.note(candles: c, timeframe: .h1) == nil)
    }

    @Test func callsOutsideTheWindowSaySoAndSuggestOneDay() async throws {
        let record = try realRecord()
        let store = ChartCallsStore(symbol: "ETH", fetchPlotted: { _ in [PlottedRow(handle: "dcinvestor", symbol: "ETH", name: nil, verified: false, calls: 98)] },
                                    fetchRecord: { _, _ in .ready(record) })
        await store.open()
        // Candles long before any call.
        let early = hourly(10, from: 1_500_000_000)
        #expect(store.note(candles: early, timeframe: .h4)?.text == "@dcinvestor has 63 calls on ETH. None are in this window. Try 1D.")
        #expect(store.note(candles: early, timeframe: .d1)?.text == "@dcinvestor has 63 calls on ETH. None are in this window.")
    }

    @Test func tappingAMarkSelectsAndStepsThroughTheAccountsCalls() async throws {
        let c = hourly(10)
        let t0 = c[0].t * 1000
        let calls = [call("1", at: t0 + 1), call("2", at: t0 + 3_600_001), call("3", at: t0 + 7_200_001)]
        let record = try realRecord()
        let custom = CalledRecord(handle: "a", symbol: "ETH", profile: .init(handle: "a", name: "A"), verified: nil,
                                  calls: calls, tally: record.tally, scanned: true, words: record.words)
        let store = ChartCallsStore(symbol: "ETH", fetchPlotted: { _ in [PlottedRow(handle: "a", symbol: "ETH", name: nil, verified: false, calls: 3)] },
                                    fetchRecord: { _, _ in .ready(custom) })
        await store.open()
        #expect(store.tap(ChartMark(id: "call:a:2", index: 1, price: 1, kind: "hit")))
        #expect(store.position(candles: c, timeframe: .h1)! == (2, 3))
        store.step(1, candles: c, timeframe: .h1)
        #expect(store.selectedPostId == "3")
        store.step(1, candles: c, timeframe: .h1)
        #expect(store.selectedPostId == "3")
        #expect(!store.tap(ChartMark(id: "level:9", index: 1, price: 1, kind: "level")))
        #expect(store.tap(ChartMark(id: "calls:1,2", index: 0, price: 1, kind: "stack")))
        #expect(store.stackMembers(["1", "2"], candles: c, timeframe: .h1).map(\.call.postId) == ["1", "2"])
    }
}
