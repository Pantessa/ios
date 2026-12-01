import Foundation

// Lane history (squad ios-chart, 2026-11-30). The pure half of a chart that reaches back in
// time: how a first load, a poll and an older page become one ascending series. No I/O here;
// `ChartStore` does the reading and calls these.

/// Why the chart stops reaching back. Shown at the chart's left edge in one plain sentence.
enum HistoryStop: Equatable {
    /// The feed has nothing older.
    case exhausted
    /// The next older page came from another feed than the series (a fallback tape). Splicing
    /// two feeds' candles would draw a false chart, so paging stops.
    case otherFeed(series: String?, page: String?)
    /// The series holds `CandleHistory.cap` candles.
    case cap(Int)

    var sentence: String {
        switch self {
        case .exhausted:
            return "That is all the history this feed has."
        case .otherFeed:
            return "Older candles come from a different feed, so the chart stops here."
        case .cap(let n):
            return "The chart holds \(n.formatted(.number.locale(Locale(identifier: "en_US")))) candles; zoom to a longer timeframe to go further back."
        }
    }
}

/// What the chart's left edge shows (the screen lane draws it): nothing, a quiet loading
/// marker while an older page is on its way, or why there is nothing older.
enum HistoryEdge: Equatable {
    case loadingOlder
    case noOlder(String)
}

enum CandleHistory {
    /// The most candles one series holds.
    ///
    /// Why 3,000: memory is not the limit (a `Candle` is six doubles, 48 bytes: 3,000 is 144 KB,
    /// and each study series another ~48 KB). The engine draws only the visible slice (at most
    /// 240 candles), so drawing cost does not grow with the series either. What grows is the work
    /// redone on every series change (each poll, every 20 to 60 s, and each page): the studies
    /// recompute over the whole array (an MA 200 sums 200 closes per candle, 600,000 additions at
    /// 3,000), the engine re-ranks its time labels and axis width over all of it, and call pins
    /// are placed by binary search over it. At 3,000 that stays around a millisecond or two on a
    /// phone; at 30,000 it would be a dropped frame per poll. And 3,000 is 12 screens at the
    /// widest zoom (240): 125 days of 1h candles, 500 days of 4h, 8 years of 1d. Past that a
    /// longer timeframe shows the same stretch better than panning does.
    static let cap = 3_000

    /// Ascending by time, one candle per open time (a later duplicate wins).
    static func normalized(_ candles: [Candle]) -> [Candle] {
        var byTime: [Double: Candle] = [:]
        byTime.reserveCapacity(candles.count)
        for c in candles where c.t.isFinite { byTime[c.t] = c }
        return byTime.values.sorted { $0.t < $1.t }
    }

    /// The first load of a symbol and timeframe: the warm-up candles before the window, then the
    /// window, as one series. A warm-up candle at a window candle's time loses to the window's.
    static func initial(warmup: [Candle]?, window: [Candle]) -> [Candle] {
        normalized((warmup ?? []) + window)
    }

    enum Refresh: Equatable {
        /// Nothing new (an identical poll, or a stale one older than what is held).
        case unchanged
        /// The poll's newest candles merged in; the older part kept as it was.
        case merged([Candle])
        /// The poll does not overlap what is held (the app slept longer than the window): the
        /// series would have a hole. Load afresh instead of splicing.
        case reload
    }

    /// A poll (the latest window, no warm-up) merged into a held series. The poll replaces the
    /// candles at its own times (the in-progress candle, and any closed one the feed revised)
    /// and appends newer ones. Nothing older than the poll's first candle is touched or dropped;
    /// the result stays ascending with one candle per time.
    static func refresh(_ series: [Candle], with latest: [Candle]) -> Refresh {
        let fresh = normalized(latest)
        guard let freshFirst = fresh.first, let freshLast = fresh.last else { return .unchanged }
        guard let held = series.last else { return .merged(fresh) }
        // A stale answer (a slow request overtaken by a newer one): keep what is held.
        if freshLast.t < held.t { return .unchanged }
        // No overlap: a gap of unknown size between the held series and the poll.
        if freshFirst.t > held.t { return .reload }
        let cut = firstIndex(atOrAfter: freshFirst.t, in: series)
        var byTime: [Double: Candle] = [:]
        for c in series[cut...] { byTime[c.t] = c }
        for c in fresh { byTime[c.t] = c }
        let merged = Array(series[..<cut]) + byTime.values.sorted { $0.t < $1.t }
        return merged == series ? .unchanged : .merged(merged)
    }

    /// An older page put in front of a series. Only candles strictly older than the series'
    /// first are taken (de-duplicated, ascending). If the series would pass `cap`, only the
    /// newest of the page's candles that fit are taken and `capped` is true.
    static func prepend(_ older: [Candle], to series: [Candle], cap: Int = cap) -> (series: [Candle], added: Int, capped: Bool) {
        let first = series.first?.t ?? .infinity
        var page = normalized(older.filter { $0.t < first })
        let room = max(0, cap - series.count)
        var capped = false
        if page.count > room {
            page = Array(page.suffix(room))
            capped = true
        }
        if !capped && series.count + page.count >= cap { capped = true }
        return (page + series, page.count, capped)
    }

    /// Ask for an older page when the viewport's left edge is within one screenful of the
    /// oldest candle held.
    static func shouldLoadOlder(firstIndex: Double, visibleCount: Double) -> Bool {
        firstIndex < max(visibleCount, 1)
    }

    /// The `before` for the next older page: the oldest candle's open time, in whole seconds.
    static func before(_ series: [Candle]) -> Int? {
        series.first.map { Int($0.t.rounded(.down)) }
    }

    /// One line for logs and the harness: "780 candles · 2026-10-13 00:00 → 2026-11-30 20:00 UTC (48.8 days)".
    static func describe(_ series: [Candle]) -> String {
        guard let a = series.first, let b = series.last else { return "0 candles" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        let days = (b.t - a.t) / 86_400
        return "\(series.count) candles · \(f.string(from: a.date)) → \(f.string(from: b.date)) UTC (\(String(format: "%.1f", days)) days)"
    }

    private static func firstIndex(atOrAfter t: Double, in series: [Candle]) -> Int {
        var lo = 0, hi = series.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if series[mid].t < t { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }
}

/// Where a chart's candles come from. `APIClient` in the app; a fake in tests.
protocol CandleHistorySource: Sendable {
    func window(symbol: String, timeframe: Timeframe, warmup: Bool) async throws -> CandlesResponse
    func older(symbol: String, timeframe: Timeframe, before: Int) async throws -> OlderCandlesResponse
}

extension APIClient: CandleHistorySource {
    func window(symbol: String, timeframe: Timeframe, warmup: Bool) async throws -> CandlesResponse {
        try await candles(symbol: symbol, timeframe: timeframe, warmup: warmup)
    }

    func older(symbol: String, timeframe: Timeframe, before: Int) async throws -> OlderCandlesResponse {
        try await olderCandles(symbol: symbol, timeframe: timeframe, before: before)
    }
}
