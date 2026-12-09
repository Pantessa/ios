import Foundation
import Observation

/// One market's candles and its live quote.
///
/// Lane history (squad ios-chart): `candles` is one ascending series that can reach back past
/// the route's 180-candle window. The first load of a timeframe asks for the 200 warm-up
/// candles before the window; polls merge only the newest candles in; `ensureHistory(for:)`
/// prepends older pages as the chart nears its oldest candle. See `History/CandleHistory.swift`.
@MainActor
@Observable
final class ChartStore {
    enum Phase: Equatable {
        case loading
        case loaded
        /// The feed has no candles for this market and frame right now.
        case empty
        case failed(String)
    }

    let symbol: String
    /// Ascending. May be longer than 180: older candles are at the FRONT.
    private(set) var candles: [Candle] = []
    private(set) var phase: Phase = .loading
    private(set) var quote: Quote?
    private(set) var feed: String?
    /// The route's label for the market ("SKY / USD"), used to name a market
    /// found by live search whose quote came with no name.
    private(set) var label: String?
    /// The frame `candles` belongs to, so a slow reply for an old frame is dropped.
    private(set) var loadedTimeframe: Timeframe?

    // BEGIN lane history (squad ios-chart)
    /// Nothing older will be loaded for this series: see `historyStop` for why.
    private(set) var historyExhausted = false
    /// An older page is on its way.
    private(set) var isLoadingOlder = false
    /// Why paging stopped (nil while more may exist).
    private(set) var historyStop: HistoryStop?

    /// What the chart's left edge shows: loading, why there is nothing older, or nothing.
    var historyEdge: HistoryEdge? {
        if isLoadingOlder { return .loadingOlder }
        return historyStop.map { .noOlder($0.sentence) }
    }

    @ObservationIgnored private let source: any CandleHistorySource
    /// Bumped whenever the series starts clean (a new timeframe, a reload): an answer that
    /// was asked for under an older generation is dropped.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var olderLoad: Task<OlderCandlesResponse, Error>?
    /// After a failed page, wait before asking again (the viewport writes up to 8 times a second).
    @ObservationIgnored private var olderRetryAfter = Date.distantPast
    /// Failed older pages in a row (lane qa: each retry waits longer).
    @ObservationIgnored private var olderFailures = 0
    /// The first load came without warm-up (the route's deep read missed): ask again on a poll.
    @ObservationIgnored private var needsWarmup = false
    @ObservationIgnored private let cap: Int
    // END lane history

    private let api: APIClient

    // BEGIN live price (2026-12-08)
    /// Trades are arriving from the venue's own stream right now: `quote.last` and the newest
    /// candle follow them, and a poll (an older price by the time it lands) does not undo them.
    private(set) var isLive = false
    /// The venue's trade stream. Nil (tests, the debug harnesses): the poll is all there is.
    @ObservationIgnored private let live: LiveSource?
    /// The newest trade taken, kept to fold into a series a poll has just replaced.
    @ObservationIgnored private var liveTick: LiveTick?
    @ObservationIgnored private var lastFold = Date.distantPast
    /// The price moves at most this often (seconds), the newest candle at most every `foldBeat`.
    nonisolated static let liveBeat: TimeInterval = 0.25
    nonisolated static let foldBeat: TimeInterval = 1
    // END live price

    init(symbol: String, quote: Quote? = nil, api: APIClient = .shared,
         history: (any CandleHistorySource)? = nil, cap: Int = CandleHistory.cap, live: LiveSource? = nil) {
        self.symbol = symbol
        self.quote = quote
        self.api = api
        self.source = history ?? api
        self.cap = cap
        self.keepsSeries = history == nil
        self.live = live
    }

    /// Lane qa: whether this store shares series through `ChartSeriesCache` (the app's stores
    /// do; a store on a scripted source, in tests, does not unless it asks).
    @ObservationIgnored var keepsSeries: Bool

    /// Reads candles and the quote until cancelled. Call from `.task(id: timeframe)`.
    ///
    /// Lane qa (politeness): a series read earlier in the session and still fresh is shown from
    /// memory, not read again; a failing route waits longer each time (`Backoff`), never less
    /// than the 20 s poll.
    func run(timeframe: Timeframe) async {
        // The venue's trades, beside the poll, for as long as this run lasts (the chart is on
        // screen and the app is in front).
        let following = Task { await followLive() }
        defer {
            following.cancel()
            isLive = false
        }
        var lastCandleRead = Date.distantPast
        if loadedTimeframe != timeframe {
            startClean()
            if keepsSeries, let kept = ChartSeriesCache.fresh(symbol: symbol, timeframe: timeframe) {
                restore(kept, timeframe: timeframe)
                lastCandleRead = kept.read
            }
        }
        var candleFailures = 0, quoteFailures = 0
        var nextQuote = Date.distantPast
        while !Task.isCancelled {
            let wait = Backoff.interval(base: timeframe.refreshInterval, failures: candleFailures)
            if Date().timeIntervalSince(lastCandleRead) >= wait {
                candleFailures = await loadCandles(timeframe) ? 0 : candleFailures + 1
                lastCandleRead = Date()
            }
            if Date() >= nextQuote {
                quoteFailures = await loadQuote() ? 0 : quoteFailures + 1
                nextQuote = Date().addingTimeInterval(Backoff.interval(base: Self.quoteInterval, failures: quoteFailures) - 0.5)
            }
            try? await Task.sleep(for: .seconds(Self.quoteInterval))
        }
    }

    /// The live price poll. Nothing on the chart polls faster. (Since 2026-12-08 the venue's
    /// own trade stream moves the price between polls: see `followLive`.)
    nonisolated static let quoteInterval: TimeInterval = 20

    // BEGIN live price (2026-12-08)

    /// Listens to the venue's trades for this market until cancelled. Waits for a quote (it
    /// names the feed), opens the stream, and takes each trade; when the socket drops it waits
    /// (longer each time, a minute at most) and opens another. A venue that does not list the
    /// market, or answers with another market's prices, ends it: the poll carries on alone.
    func followLive() async {
        guard let live else { return }
        var failures = 0
        while !Task.isCancelled {
            guard let quote else {
                // The quote names the feed: until one is here there is nothing to follow.
                try? await Task.sleep(for: .seconds(1))
                continue
            }
            // A feed with no stream (a stock, an index): the poll is all there is.
            guard let venue = LiveVenue.of(feed: quote.feed, symbol: symbol) else { return }
            do {
                for try await tick in live(venue) {
                    guard accepts(tick, from: venue) else { throw LiveRefused(reason: "another market's price") }
                    take(tick, from: venue)
                    failures = 0
                    try await Task.sleep(for: .seconds(Self.liveBeat))
                }
            } catch is LiveRefused {
                isLive = false
                return
            } catch {}
            isLive = false
            if Task.isCancelled { return }
            failures += 1
            try? await Task.sleep(for: .seconds(min(60, 2 * pow(2, Double(min(failures, 5))))))
        }
    }

    /// The first trade of a stream must be near the polled price where the venue's spelling of
    /// the market is a guess (`LiveVenue.firstTickTolerance`).
    private func accepts(_ tick: LiveTick, from venue: LiveVenue) -> Bool {
        guard !isLive, let tolerance = venue.firstTickTolerance, let polled = quote?.last, polled > 0 else { return true }
        return abs(tick.price - polled) / polled <= tolerance
    }

    /// One trade: the price now, and the newest candle at most once a `foldBeat`.
    /// Internal (not private) for the tests.
    func take(_ tick: LiveTick, from venue: LiveVenue, now: Date = Date()) {
        isLive = true
        liveTick = tick
        if let held = quote, held.last != tick.price { quote = held.with(last: tick.price, at: tick.time) }
        if now.timeIntervalSince(lastFold) >= Self.foldBeat, foldLive(venue: venue) { lastFold = now }
    }

    /// Puts the newest trade into the newest candle, when the candles come from the same
    /// venue as the trades (a fallback tape is another market's worth of prices).
    @discardableResult
    private func foldLive(venue: LiveVenue? = nil) -> Bool {
        guard isLive, phase == .loaded, let tick = liveTick, let timeframe = loadedTimeframe,
              let venue = venue ?? LiveVenue.of(feed: quote?.feed, symbol: symbol), feed == venue.feed,
              let folded = LiveCandle.fold(tick, into: candles, timeframe: timeframe)
        else { return false }
        candles = folded
        return true
    }
    // END live price

    /// Bumped whenever `candles` is replaced by a new series (a new timeframe, a reload after
    /// the app slept, another feed), not when a poll merges or a page prepends. Candle indices
    /// held elsewhere (a measure, the crosshair, a selected call's place) mean nothing after it.
    private(set) var seriesVersion = 0

    func reload(timeframe: Timeframe) async {
        await loadCandles(timeframe)
        await loadQuote()
    }

    // BEGIN lane history (squad ios-chart)

    /// Call when the viewport changes. If the left edge is within a screenful of the oldest candle
    /// held and more exists, loads ONE older page and prepends it. Returns how many candles were
    /// prepended (0 if none), so the caller can add that to `viewport.firstIndex` in the same
    /// update and the chart does not jump. Never runs two loads at once; safe to call often.
    @discardableResult
    func ensureHistory(for viewport: ChartViewport) async -> Int {
        guard CandleHistory.shouldLoadOlder(firstIndex: viewport.firstIndex, visibleCount: viewport.visibleCount) else { return 0 }
        return await loadOlderPage()
    }

    /// One older page, whatever the viewport (the debug `-chartHistoryPages` and tests).
    @discardableResult
    func loadOlderPage() async -> Int {
        guard !isLoadingOlder, !historyExhausted, phase == .loaded,
              let timeframe = loadedTimeframe, let before = CandleHistory.before(candles),
              Date() >= olderRetryAfter
        else { return 0 }
        if candles.count >= cap {
            stopHistory(.cap(cap))
            return 0
        }
        let gen = generation
        let source = self.source, symbol = self.symbol
        let task = Task { try await source.older(symbol: symbol, timeframe: timeframe, before: before) }
        olderLoad = task
        isLoadingOlder = true
        let page: OlderCandlesResponse
        do {
            page = try await task.value
        } catch {
            // Cancelled by a new timeframe (dropped below), or the request failed: try later.
            if gen == generation {
                isLoadingOlder = false
                olderLoad = nil
                    olderFailures += 1
                olderRetryAfter = Date().addingTimeInterval(Backoff.interval(base: 20, failures: olderFailures - 1))
            }
            return 0
        }
        // A late answer for a series that has since started clean.
        guard gen == generation, loadedTimeframe == timeframe else { return 0 }
        isLoadingOlder = false
        olderLoad = nil
        if page.exhausted == nil {
            // The feed was down (`error`, no `exhausted`): retryable, later each time (lane qa).
            olderFailures += 1
            olderRetryAfter = Date().addingTimeInterval(Backoff.interval(base: 20, failures: olderFailures - 1))
            return 0
        }
        olderFailures = 0
        let pageFeed = page.feed ?? page.source
        if !page.older.isEmpty, pageFeed != feed {
            stopHistory(.otherFeed(series: feed, page: pageFeed))
            return 0
        }
        let result = CandleHistory.prepend(page.older, to: candles, cap: cap)
        if result.added > 0 { candles = result.series }
        defer { remember(read: false) }
        if result.capped {
            stopHistory(.cap(cap))
        } else if page.exhausted == true || result.added == 0 {
            stopHistory(.exhausted)
        }
        #if DEBUG
        HistoryLog.line("\(symbol) \(timeframe.rawValue) +\(result.added) older · \(CandleHistory.describe(candles))")
        #endif
        return result.added
    }

    private func stopHistory(_ stop: HistoryStop) {
        historyStop = stop
        historyExhausted = true
    }

    /// Forget paging state and drop anything in flight (a new series is coming or has come).
    private func resetHistory() {
        generation &+= 1
        olderLoad?.cancel()
        olderLoad = nil
        isLoadingOlder = false
        historyStop = nil
        historyExhausted = false
        olderRetryAfter = .distantPast
        olderFailures = 0
    }

    /// A new timeframe: drop the series and anything in flight.
    private func startClean() {
        resetHistory()
        needsWarmup = false
        candles = []
        phase = .loading
        loadedTimeframe = nil
        seriesVersion &+= 1
    }

    /// Lane qa: puts a series kept earlier in the session back, as it was.
    private func restore(_ kept: ChartSeriesCache.Entry, timeframe: Timeframe) {
        feed = kept.feed
        label = kept.label ?? label
        candles = kept.candles
        needsWarmup = kept.needsWarmup
        loadedTimeframe = timeframe
        phase = .loaded
        if let stop = kept.stop { stopHistory(stop) }
        seriesVersion &+= 1
    }

    /// Lane qa: keeps the series for the session, so leaving the chart and coming back does not
    /// read it again while it is fresh.
    /// `read`: the newest candles were just read from the route (a page of older ones is not).
    private func remember(read: Bool) {
        guard keepsSeries, phase == .loaded, let timeframe = loadedTimeframe, !candles.isEmpty else { return }
        let when = read ? Date() : (ChartSeriesCache.lastRead(symbol: symbol, timeframe: timeframe) ?? .distantPast)
        ChartSeriesCache.keep(.init(candles: candles, feed: feed, label: label, needsWarmup: needsWarmup,
                                    stop: historyStop, read: when),
                              symbol: symbol, timeframe: timeframe)
    }

    /// Takes a first load (window + warm-up) as the series.
    /// `deeper`: older candles already read for it (debug preload), with why paging stopped.
    private func adopt(_ response: CandlesResponse, timeframe: Timeframe,
                       deeper: (older: [Candle], stop: HistoryStop?) = ([], nil)) {
        resetHistory()
        feed = response.feed ?? response.source
        candles = CandleHistory.initial(warmup: deeper.older + (response.warmup ?? []), window: response.candles)
        needsWarmup = response.warmup == nil
        loadedTimeframe = timeframe
        phase = .loaded
        if let stop = deeper.stop { stopHistory(stop) }
        seriesVersion &+= 1
        #if DEBUG
        HistoryLog.line("\(symbol) \(timeframe.rawValue) first load (warm-up \(response.warmup?.count ?? 0), preloaded \(deeper.older.count)) · \(CandleHistory.describe(candles))")
        #endif
    }
    // END lane history

    /// Internal (not private) for the history tests. False when the read failed (lane qa: the
    /// poll backs off); a feed with no candles right now is an answer, not a failure.
    @discardableResult
    func loadCandles(_ timeframe: Timeframe) async -> Bool {
        let ok = await readCandles(timeframe)
        // The poll's newest candle is seconds old: put the live trade back on top of it.
        if ok { foldLive() }
        if ok { remember(read: true) }
        return ok
    }

    private func readCandles(_ timeframe: Timeframe) async -> Bool {
        // BEGIN lane history (squad ios-chart): first load with warm-up, polls merged in.
        let gen = generation
        let first = candles.isEmpty || loadedTimeframe != timeframe
        do {
            let response = try await source.window(symbol: symbol, timeframe: timeframe, warmup: first || needsWarmup)
            guard !Task.isCancelled, gen == generation else { return true }
            if let label = response.label?.trimmingCharacters(in: .whitespaces), !label.isEmpty {
                self.label = label
            }
            if response.candles.isEmpty {
                // Keep showing the last good candles through a feed hiccup.
                if candles.isEmpty || loadedTimeframe != timeframe {
                    feed = response.feed ?? response.source
                    candles = []
                    phase = .empty
                }
                return true
            }
            if first {
                #if DEBUG
                if DebugLaunch.chartHistoryPages > 0 {
                    let deeper = await debugPreload(response, timeframe)
                    guard !Task.isCancelled, gen == generation else { return true }
                    adopt(response, timeframe: timeframe, deeper: deeper)
                    return true
                }
                #endif
                adopt(response, timeframe: timeframe)
                return true
            }
            // Another feed now answers the window (a fallback): start clean on it, never splice.
            if (response.feed ?? response.source) != feed {
                await reloadClean(timeframe, gen: gen)
                return true
            }
            var series = candles
            if let warmup = response.warmup, needsWarmup {
                series = CandleHistory.prepend(warmup, to: series, cap: cap).series
                needsWarmup = false
            }
            switch CandleHistory.refresh(series, with: response.candles) {
            case .unchanged:
                if series != candles { candles = series }
            case .merged(let merged):
                candles = merged
            case .reload:
                await reloadClean(timeframe, gen: gen)
            }
        } catch is CancellationError {
            return true
        } catch let error as APIError {
            if candles.isEmpty { phase = .failed(error.message) }
            return false
        } catch {
            if candles.isEmpty { phase = .failed(APIError.offline.message) }
            return false
        }
        return true
        // END lane history
    }

    // BEGIN lane history (squad ios-chart)
    /// A gap or a new feed: read the window with warm-up again and take it as a new series.
    /// The old candles stay on screen until the new ones arrive.
    private func reloadClean(_ timeframe: Timeframe, gen: Int) async {
        guard let response = try? await source.window(symbol: symbol, timeframe: timeframe, warmup: true),
              !Task.isCancelled, gen == generation, !response.candles.isEmpty
        else { return }
        adopt(response, timeframe: timeframe)
    }

    #if DEBUG
    /// `-chartHistoryPages <n>`: read that many older pages BEFORE the first load is shown, so
    /// the engine's `-chartScrollTo 0` lands on the oldest of them. Same rules as paging.
    private func debugPreload(_ response: CandlesResponse, _ timeframe: Timeframe) async -> (older: [Candle], stop: HistoryStop?) {
        let feed = response.feed ?? response.source
        var series = CandleHistory.initial(warmup: response.warmup, window: response.candles)
        var older: [Candle] = []
        for _ in 0..<DebugLaunch.chartHistoryPages {
            guard let before = CandleHistory.before(series),
                  let page = try? await source.older(symbol: symbol, timeframe: timeframe, before: before),
                  page.exhausted != nil
            else { return (older, nil) }
            if !page.older.isEmpty, (page.feed ?? page.source) != feed {
                return (older, .otherFeed(series: feed, page: page.feed ?? page.source))
            }
            let r = CandleHistory.prepend(page.older, to: series, cap: cap)
            series = r.series
            older = Array(series.prefix(r.added)) + older
            if r.capped { return (older, .cap(cap)) }
            if page.exhausted == true || r.added == 0 { return (older, .exhausted) }
        }
        return (older, nil)
    }
    #endif
    // END lane history

    /// False when the route failed (an answer without this symbol is not a failure).
    @discardableResult
    private func loadQuote() async -> Bool {
        do {
            if let fresh = try await api.quotes(for: [symbol])[symbol] {
                // While trades stream in, the polled price is the older one: take the poll's
                // reference for the day's change and keep the live price.
                if isLive, let tick = liveTick { quote = fresh.with(last: tick.price, at: tick.time) } else { quote = fresh }
            }
            return true
        } catch {
            return false
        }
    }
}

// BEGIN lane history (squad ios-chart)
#if DEBUG
/// One line per series change, to the console and `tmp/chart-history.log` in the app's data
/// container, so screenshots and UI tests can state how deep the chart is.
enum HistoryLog {
    static func line(_ text: String) {
        let stamped = "[history] " + text
        print(stamped)
        let url = FileManager.default.temporaryDirectory.appending(path: "chart-history.log")
        let data = Data((stamped + "\n").utf8)
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: url)
        }
    }
}
#endif
// END lane history

// BEGIN lane qa (squad ios-chart round 3)

/// How long to wait before asking a failing route again: the base interval, doubled for each
/// failure in a row, at most five minutes. Never shorter than the base.
enum Backoff {
    static let ceiling: TimeInterval = 300

    static func interval(base: TimeInterval, failures: Int) -> TimeInterval {
        guard failures > 0 else { return base }
        return min(ceiling, max(base, base * pow(2, Double(min(failures, 10)))))
    }
}

/// The candle series read in this session, per symbol and timeframe, so leaving a chart and
/// coming back shows what is in memory instead of reading it again. An entry is fresh for one
/// poll interval of its timeframe; after that the chart reads the window as on a first open.
@MainActor
enum ChartSeriesCache {
    struct Entry {
        let candles: [Candle]
        let feed: String?
        let label: String?
        let needsWarmup: Bool
        let stop: HistoryStop?
        /// When the newest candles were last read from the route.
        let read: Date
    }

    /// At most this many series are kept (about 150 KB each at the 3,000 cap).
    static let limit = 12
    private static var entries: [String: Entry] = [:]
    private static var order: [String] = []

    private static func key(_ symbol: String, _ timeframe: Timeframe) -> String { "\(symbol.uppercased())|\(timeframe.rawValue)" }

    static func keep(_ entry: Entry, symbol: String, timeframe: Timeframe) {
        let k = key(symbol, timeframe)
        entries[k] = entry
        order.removeAll { $0 == k }
        order.append(k)
        while order.count > limit { entries[order.removeFirst()] = nil }
    }

    /// When the route was last read for this series (nil if never this session).
    static func lastRead(symbol: String, timeframe: Timeframe) -> Date? { entries[key(symbol, timeframe)]?.read }

    static func fresh(symbol: String, timeframe: Timeframe, now: Date = Date()) -> Entry? {
        guard let e = entries[key(symbol, timeframe)], now.timeIntervalSince(e.read) < timeframe.refreshInterval else { return nil }
        return e
    }

    static func reset() { entries = [:]; order = [] }
}
// END lane qa
