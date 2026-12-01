import Foundation
import SwiftUI
import Testing
@testable import Pantessa

// Lane history (squad ios-chart, round 2): warm-up, poll merging, older pages, the cap, feeds,
// a late answer for an old timeframe, and what a prepend does to studies, calls and the engine.

/// `n` candles every `step` seconds from `t0`; close = base + i.
private func series(_ n: Int, from t0: Double = 1_790_000_000, step: Double = 3600, base: Double = 1000) -> [Candle] {
    (0..<n).map { i in
        let c = base + Double(i)
        return Candle(t: t0 + Double(i) * step, o: c - 0.5, h: c + 2, l: c - 2, c: c, v: 10 + Double(i % 7))
    }
}

private func window(_ candles: [Candle], warmup: [Candle]? = nil, feed: String = "coinbase") -> CandlesResponse {
    var r = CandlesResponse(symbol: "ETH", label: "ETH / USD", source: feed, feed: feed, tf: "1h",
                            candles: candles, last: candles.last?.c, changePct24h: nil, error: nil)
    r.warmup = warmup
    return r
}

/// Opens once; anyone waiting before that waits.
private actor Gate {
    private var open = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    func wait() async {
        if open { return }
        await withCheckedContinuation { waiters.append($0) }
    }
    func release() {
        open = true
        waiters.forEach { $0.resume() }
        waiters = []
    }
}

/// A scripted candle source. Windows and pages are served in order (the last one repeats).
private final class FakeSource: CandleHistorySource, @unchecked Sendable {
    private let lock = NSLock()
    private var windows: [Timeframe: [CandlesResponse]] = [:]
    private var pages: [OlderCandlesResponse] = []
    private(set) var windowCalls: [(Timeframe, Bool)] = []
    private(set) var olderCalls: [(Timeframe, Int)] = []
    var olderGate: Gate?

    func serve(_ tf: Timeframe, _ responses: CandlesResponse...) { lock.withLock { windows[tf, default: []] += responses } }
    func page(_ p: OlderCandlesResponse...) { lock.withLock { pages += p } }
    var olderCount: Int { lock.withLock { olderCalls.count } }
    var windowLog: [(Timeframe, Bool)] { lock.withLock { windowCalls } }

    func window(symbol: String, timeframe: Timeframe, warmup: Bool) async throws -> CandlesResponse {
        try lock.withLock {
            windowCalls.append((timeframe, warmup))
            guard var queue = windows[timeframe], let next = queue.first else { throw APIError.offline }
            if queue.count > 1 { queue.removeFirst(); windows[timeframe] = queue }
            return next
        }
    }

    func older(symbol: String, timeframe: Timeframe, before: Int) async throws -> OlderCandlesResponse {
        let next: OlderCandlesResponse? = lock.withLock {
            olderCalls.append((timeframe, before))
            guard let p = pages.first else { return nil }
            if pages.count > 1 { pages.removeFirst() }
            return p
        }
        if let olderGate { await olderGate.wait() }
        guard let next else { throw APIError.offline }
        return next
    }
}

/// A store that never reaches the network (quotes go to a closed local port).
@MainActor
private func store(_ source: FakeSource, cap: Int = CandleHistory.cap) -> ChartStore {
    ChartStore(symbol: "ETH", api: APIClient(base: URL(string: "http://127.0.0.1:9")!), history: source, cap: cap)
}

private func viewport(first: Double, count: Double = 60, candles: Int) -> ChartViewport {
    ChartViewport(firstIndex: first, visibleCount: count, priceRange: 0...1, plot: CGRect(x: 0, y: 0, width: 300, height: 300),
                  scale: .linear, candleCount: candles)
}

// MARK: - Pure merging

struct CandleHistoryMergeTests {
    @Test func firstLoadHoldsWarmupThenWindowAsOneAscendingSeries() {
        let all = series(380)
        // The route's warm-up ends just before the window; one overlapping candle loses to the window's.
        var warm = Array(all[0..<201])
        warm[200] = Candle(t: warm[200].t, o: 1, h: 1, l: 1, c: 1, v: 1)
        let s = CandleHistory.initial(warmup: warm, window: Array(all[200...]))
        #expect(s.count == 380)
        #expect(s == all)
        #expect(zip(s, s.dropFirst()).allSatisfy { $0.t < $1.t })
    }

    @Test func pollThatOverlapsReplacesTheLiveCandleAndAppendsTheNewOne() {
        let held = series(1_000)
        var poll = Array(series(1_001).suffix(180))
        poll[178] = Candle(t: poll[178].t, o: 1, h: 5_000, l: 1, c: 4_999, v: 99)   // the in-progress candle, now closed
        guard case .merged(let merged) = CandleHistory.refresh(held, with: poll) else { Issue.record("not merged"); return }
        #expect(merged.count == 1_001)
        #expect(Array(merged.prefix(821)) == Array(held.prefix(821)))   // the older part, untouched
        #expect(merged[999].c == 4_999)
        #expect(merged.last?.t == held.last!.t + 3600)
    }

    @Test func pollWithAGapAsksForAReloadNotASplice() {
        let held = series(400)
        // The app slept: the poll's first candle opens after the last one held.
        let poll = series(180, from: held.last!.t + 3600 * 200)
        #expect(CandleHistory.refresh(held, with: poll) == .reload)
    }

    @Test func duplicateTimesInAPollCollapseToOneCandleTheLaterWins() {
        let held = series(300)
        var poll = Array(held.suffix(180))
        let dup = Candle(t: poll[100].t, o: 0, h: 0, l: 0, c: 7, v: 0)
        poll.insert(dup, at: 101)
        guard case .merged(let merged) = CandleHistory.refresh(held, with: poll) else { Issue.record("not merged"); return }
        #expect(merged.count == 300)
        #expect(Set(merged.map(\.t)).count == 300)
        #expect(merged[220].c == 7)
    }

    @Test func outOfOrderPollStillMergesAscending() {
        let held = series(300)
        let poll = Array(series(302).suffix(180)).shuffled()
        guard case .merged(let merged) = CandleHistory.refresh(held, with: poll) else { Issue.record("not merged"); return }
        #expect(merged == series(302))
    }

    @Test func identicalOrStalePollChangesNothing() {
        let held = series(300)
        #expect(CandleHistory.refresh(held, with: Array(held.suffix(180))) == .unchanged)
        #expect(CandleHistory.refresh(held, with: Array(held.dropLast(5).suffix(180))) == .unchanged)
        #expect(CandleHistory.refresh(held, with: []) == .unchanged)
    }

    @Test func prependTakesOnlyOlderCandlesDeduplicatedAndAscending() {
        let all = series(1_000)
        let held = Array(all[600...])
        // The page overlaps the held series by 20 and repeats one candle; it arrives reversed.
        var page = Array(all[0..<620])
        page.append(all[10])
        let r = CandleHistory.prepend(page.reversed(), to: held)
        #expect(r.added == 600)
        #expect(r.series == all)
        #expect(!r.capped)
    }

    @Test func prependStopsAtTheCapKeepingTheNewestOfThePage() {
        let all = series(1_200)
        let held = Array(all[600...])
        let r = CandleHistory.prepend(Array(all[..<600]), to: held, cap: 1_000)
        #expect(r.capped)
        #expect(r.added == 400)
        #expect(r.series == Array(all[200...]))
    }

    @Test func loadsOlderWithinOneScreenfulOfTheOldestCandle() {
        #expect(CandleHistory.shouldLoadOlder(firstIndex: 0, visibleCount: 60))
        #expect(CandleHistory.shouldLoadOlder(firstIndex: 59.5, visibleCount: 60))
        #expect(!CandleHistory.shouldLoadOlder(firstIndex: 60, visibleCount: 60))
        #expect(!CandleHistory.shouldLoadOlder(firstIndex: 320, visibleCount: 60))
        #expect(CandleHistory.shouldLoadOlder(firstIndex: 200, visibleCount: 240))
    }

    @Test func reasonsArePlainSentences() {
        #expect(HistoryStop.exhausted.sentence == "That is all the history this feed has.")
        #expect(HistoryStop.otherFeed(series: "robinhood", page: "yahoo").sentence
                == "Older candles come from a different feed, so the chart stops here.")
        #expect(HistoryStop.cap(3_000).sentence
                == "The chart holds 3,000 candles; zoom to a longer timeframe to go further back.")
    }

    @Test func routeShapesDecode() throws {
        let w = try JSONDecoder().decode(CandlesResponse.self, from: Data(#"{"symbol":"ETH","feed":"coinbase","tf":"1h","candles":[{"t":2,"o":1,"h":1,"l":1,"c":1,"v":1}],"warmup":[{"t":1,"o":1,"h":1,"l":1,"c":1,"v":1}]}"#.utf8))
        #expect(w.warmup?.count == 1)
        let plain = try JSONDecoder().decode(CandlesResponse.self, from: Data(#"{"symbol":"ETH","tf":"1h","candles":[]}"#.utf8))
        #expect(plain.warmup == nil)
        let page = try JSONDecoder().decode(OlderCandlesResponse.self, from: Data(#"{"symbol":"ETH","feed":"coinbase","tf":"1h","before":9,"older":[{"t":1,"o":1,"h":1,"l":1,"c":1,"v":1}],"exhausted":false}"#.utf8))
        #expect(page.older.count == 1 && page.exhausted == false && page.feed == "coinbase")
        let down = try JSONDecoder().decode(OlderCandlesResponse.self, from: Data(#"{"symbol":"ETH","tf":"1h","before":9,"older":[],"error":"feed unavailable"}"#.utf8))
        #expect(down.exhausted == nil && down.error != nil)
    }
}

// MARK: - The store

@MainActor
@Suite(.serialized) struct ChartStoreHistoryTests {
    private let all = series(1_580)   // 1,000 older + 200 warm-up + 380 (window and the next polls)

    private var warm: [Candle] { Array(all[1_000..<1_200]) }
    private var win: [Candle] { Array(all[1_200..<1_380]) }

    @Test func firstLoadAsksWarmupAndPollsMergeWithoutIt() async {
        let src = FakeSource()
        src.serve(.h1, window(win, warmup: warm), window(Array(all[1_201..<1_381])))
        let s = store(src)
        await s.loadCandles(.h1)
        #expect(s.candles.count == 380)
        #expect(s.candles.first == all[1_000])
        await s.loadCandles(.h1)
        #expect(s.candles.count == 381)
        #expect(s.candles.first == all[1_000])                 // the warm-up is never dropped by a poll
        #expect(src.windowLog.map(\.1) == [true, false])
        #expect(!s.historyExhausted && s.historyEdge == nil)
    }

    @Test func pollAfterALongSleepReloadsWithWarmup() async {
        let src = FakeSource()
        let later = series(380, from: all[1_379].t + 3600 * 500)
        src.serve(.h1, window(win, warmup: warm), window(Array(later.suffix(180))), window(Array(later.suffix(180)), warmup: Array(later.prefix(200))))
        let s = store(src)
        await s.loadCandles(.h1)
        await s.loadCandles(.h1)
        #expect(s.candles == later)
        #expect(src.windowLog.map(\.1) == [true, false, true])
    }

    @Test func pollFromAnotherFeedStartsCleanInsteadOfSplicing() async {
        let src = FakeSource()
        src.serve(.h1, window(win, warmup: warm, feed: "robinhood"), window(win, feed: "yahoo"), window(win, warmup: warm, feed: "yahoo"))
        let s = store(src)
        await s.loadCandles(.h1)
        await s.loadCandles(.h1)
        #expect(s.feed == "yahoo")
        #expect(s.candles.count == 380)
        #expect(src.windowLog.map(\.1) == [true, false, true])
    }

    @Test func ensureHistoryLoadsOnePageOnlyNearTheOldestCandle() async {
        let src = FakeSource()
        src.serve(.h1, window(win, warmup: warm))
        src.page(OlderCandlesResponse(source: "coinbase", feed: "coinbase", older: Array(all[400..<1_000]), exhausted: false))
        let s = store(src)
        await s.loadCandles(.h1)
        #expect(await s.ensureHistory(for: viewport(first: 320, candles: 380)) == 0)
        #expect(src.olderCount == 0)
        let added = await s.ensureHistory(for: viewport(first: 30, candles: 380))
        #expect(added == 600)
        #expect(src.olderCalls.first?.1 == Int(all[1_000].t))        // before = the oldest candle's open
        #expect(s.candles == Array(all[400..<1_380]))
        #expect(!s.isLoadingOlder && !s.historyExhausted)
    }

    @Test func neverTwoLoadsAtOnce() async {
        let src = FakeSource()
        src.serve(.h1, window(win, warmup: warm))
        src.page(OlderCandlesResponse(feed: "coinbase", older: Array(all[400..<1_000]), exhausted: false))
        let gate = Gate()
        src.olderGate = gate
        let s = store(src)
        await s.loadCandles(.h1)
        let first = Task { await s.ensureHistory(for: viewport(first: 0, candles: 380)) }
        while !s.isLoadingOlder { await Task.yield() }
        #expect(s.historyEdge == .loadingOlder)
        #expect(await s.ensureHistory(for: viewport(first: 0, candles: 380)) == 0)
        #expect(await s.ensureHistory(for: viewport(first: 0, candles: 380)) == 0)
        await gate.release()
        #expect(await first.value == 600)
        #expect(src.olderCount == 1)
    }

    @Test func stopsAtExhaustedAndSaysSo() async {
        let src = FakeSource()
        src.serve(.h1, window(win, warmup: warm))
        src.page(OlderCandlesResponse(feed: "coinbase", older: Array(all[900..<1_000]), exhausted: true))
        let s = store(src)
        await s.loadCandles(.h1)
        #expect(await s.loadOlderPage() == 100)
        #expect(s.historyExhausted)
        #expect(s.historyStop == .exhausted)
        #expect(s.historyEdge == .noOlder("That is all the history this feed has."))
        #expect(await s.loadOlderPage() == 0)
        #expect(src.olderCount == 1)
    }

    @Test func refusesAPageFromAnotherFeed() async {
        let src = FakeSource()
        src.serve(.h1, window(win, warmup: warm, feed: "robinhood"))
        src.page(OlderCandlesResponse(feed: "yahoo", older: Array(all[400..<1_000]), exhausted: false))
        let s = store(src)
        await s.loadCandles(.h1)
        #expect(await s.loadOlderPage() == 0)
        #expect(s.candles.count == 380)
        #expect(s.historyStop == .otherFeed(series: "robinhood", page: "yahoo"))
        #expect(s.historyExhausted)
        #expect(await s.loadOlderPage() == 0)
        #expect(src.olderCount == 1)
    }

    @Test func stopsAtTheCapWithItsOwnReason() async {
        let src = FakeSource()
        src.serve(.h1, window(win, warmup: warm))
        src.page(OlderCandlesResponse(feed: "coinbase", older: Array(all[400..<1_000]), exhausted: false),
                 OlderCandlesResponse(feed: "coinbase", older: Array(all[0..<400]), exhausted: false))
        let s = store(src, cap: 1_200)
        await s.loadCandles(.h1)
        #expect(await s.loadOlderPage() == 600)
        #expect(await s.loadOlderPage() == 220)
        #expect(s.candles.count == 1_200)
        #expect(s.historyStop == .cap(1_200))
        #expect(s.historyExhausted)
        #expect(await s.loadOlderPage() == 0)
        #expect(src.olderCount == 2)
    }

    @Test func aFeedHiccupIsRetriedLaterNotTakenAsTheEnd() async {
        let src = FakeSource()
        src.serve(.h1, window(win, warmup: warm))
        src.page(OlderCandlesResponse(feed: "coinbase", older: [], exhausted: nil, error: "feed unavailable"))
        let s = store(src)
        await s.loadCandles(.h1)
        #expect(await s.loadOlderPage() == 0)
        #expect(!s.historyExhausted && s.historyStop == nil)
        #expect(await s.loadOlderPage() == 0)       // waits 15 s before asking again
        #expect(src.olderCount == 1)
    }

    @Test func aLateOlderPageForThePreviousTimeframeIsDropped() async {
        let src = FakeSource()
        src.serve(.h1, window(win, warmup: warm))
        let h4 = series(380, step: 14_400, base: 3000)
        src.serve(.h4, window(Array(h4.suffix(180)), warmup: Array(h4.prefix(200))))
        src.page(OlderCandlesResponse(feed: "coinbase", older: Array(all[400..<1_000]), exhausted: false))
        let gate = Gate()
        src.olderGate = gate
        let s = store(src)
        await s.loadCandles(.h1)
        let late = Task { await s.ensureHistory(for: viewport(first: 0, candles: 380)) }
        while !s.isLoadingOlder { await Task.yield() }
        // The person switches to 4h while the 1h page is on its way.
        let run = Task { await s.run(timeframe: .h4) }
        for _ in 0..<200 where s.loadedTimeframe != .h4 { try? await Task.sleep(for: .milliseconds(10)) }
        run.cancel()
        #expect(s.loadedTimeframe == .h4)
        #expect(!s.isLoadingOlder)
        await gate.release()
        #expect(await late.value == 0)
        #expect(s.candles == h4)
        #expect(!s.historyExhausted && s.historyStop == nil)
    }
}

// MARK: - What a prepend does to studies, calls and the engine

@MainActor
struct HistoryPrependEffectsTests {
    @Test func studyCacheRecomputesOnAPrependNotStaleAtShiftedIndices() {
        let all = series(980)
        let held = Array(all[600...])
        let ma = MovingAverageLayer(period: 20)
        let before = ma.series(held)
        #expect(before == StudyMath.sma(held, period: 20))
        let after = ma.series(all)                            // same layer object, so same cache
        #expect(after == StudyMath.sma(all, period: 20))
        #expect(after.count == 980)
        #expect(after[600 + 19] == before[19])                 // the same candle, shifted by the page
        #expect(after[19] != nil)                              // and the older part now has values
    }

    @Test func ma200DrawsFromTheFirstVisibleCandleWithWarmup() {
        let s = CandleHistory.initial(warmup: series(200), window: series(180, from: 1_790_000_000 + 200 * 3600, base: 1200))
        let ma = StudyMath.sma(s, period: 200)
        #expect(ma[200] != nil)                                // the first candle of the 180 window
        #expect(ma[199] != nil && ma[198] == nil)
    }

    @Test func studiesOverThreeThousandCandlesComputeOncePerChange() {
        let s = series(3_000)
        let layers = [MovingAverageLayer(period: 20), MovingAverageLayer(period: 50), MovingAverageLayer(period: 200)]
        let clock = ContinuousClock()
        let first = clock.measure { for l in layers { _ = l.series(s) } }
        let frames = clock.measure { for _ in 0..<120 { for l in layers { _ = l.series(s) } } }
        // 120 "frames" of cache hits cost less than one computation: nothing is redone per frame.
        #expect(frames < first)
        #expect(first < .milliseconds(250))                    // simulator, Debug build
    }

    @Test func aCallOlderThanTheWindowLandsAfterAPage() {
        let all = series(780)
        let window = Array(all[400...])                         // 380 = warm-up + window
        let postedMs = all[150].t * 1000 + 600_000             // ten minutes into candle 150
        let json = #"{"postId":"p1","url":null,"text":"t","postedAt":\#(postedMs),"stance":"bull","verdict":"right","judgedPct":0.1,"origin":"scan","target":null}"#
        let call = try! JSONDecoder().decode(CalledCall.self, from: Data(json.utf8))
        #expect(CallPlacement.place([(handle: "a", calls: [call])], candles: window, timeframe: .h1).isEmpty)
        let paged = CandleHistory.prepend(Array(all[..<400]), to: window).series
        let placed = CallPlacement.place([(handle: "a", calls: [call])], candles: paged, timeframe: .h1)
        #expect(placed.count == 1)
        #expect(placed.first?.index == 150)
        #expect(paged[placed[0].index].t == all[150].t)
    }

    @Test func engineKeepsTheSameCandlesInViewAcrossAPrepend() {
        let all = series(980)
        let held = Array(all[600...])
        let engine = ChartEngine()
        engine.update(candles: held, timeframe: .h1, requested: nil)
        engine.adopt(viewport(first: 10, candles: held.count))
        #expect(engine.firstIndex == 10)
        engine.update(candles: all, timeframe: .h1, requested: nil)
        // Anchored by time: the candle at the left edge is the same one, now at 610.
        #expect(engine.firstIndex == 610)
        // A screen that also adds the returned count to its (stale) binding lands on the same spot.
        engine.adopt(viewport(first: 10 + 600, candles: all.count))
        #expect(engine.firstIndex == 610)
    }
}
