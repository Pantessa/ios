import Foundation

// Week and month candles (2026-12-16, Nate: "add in charts week and month"). The candles
// route serves nothing longer than a day (website `lib/charts` CHART_TFS), and the website's
// own chart builds its week and month from daily bars. The phone does the same, here, at the
// edge where candles arrive (`APIClient`), so the store, its paging, its polls, the live
// candle and the cache all see an ordinary series of weekly or monthly candles.

enum CandleFold {
    /// Weeks start on Monday, months on the 1st, both at midnight UTC: a daily candle opens at
    /// midnight UTC (crypto), or on its trading day (a stock), so its UTC date says which
    /// week or month it belongs to.
    static let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 2
        c.minimumDaysInFirstWeek = 4
        c.locale = Locale(identifier: "en_US_POSIX")
        return c
    }()

    /// The open time of the week or month that `t` falls in (unix seconds).
    static func start(of t: Double, _ tf: Timeframe) -> Double {
        let date = Date(timeIntervalSince1970: t)
        let unit: Calendar.Component = tf == .mo1 ? .month : .weekOfYear
        return utc.dateInterval(of: unit, for: date)?.start.timeIntervalSince1970 ?? t
    }

    /// The first day of the month after the one `t` falls in.
    static func nextMonth(after t: Double) -> Double {
        let start = Date(timeIntervalSince1970: start(of: t, .mo1))
        return utc.date(byAdding: .month, value: 1, to: start)?.timeIntervalSince1970 ?? t + 31 * 86_400
    }

    /// Daily candles folded into weeks or months: the first open, the highest high, the lowest
    /// low, the last close, the summed volume; each opens at its week's or month's start.
    ///
    /// The oldest bucket is dropped when its first day is missing (the days before it were not
    /// read), unless `keepOldest` (the feed holds nothing older) or it is the only one. Then the
    /// next older page, asked for before the bucket that is kept, reads that week or month
    /// whole instead of leaving a stub that never fills.
    static func fold(_ daily: [Candle], into tf: Timeframe, keepOldest: Bool = false) -> [Candle] {
        guard tf.isCalendarFold else { return daily }
        var out: [Candle] = []
        var firstDayOfOldest: Double?
        for d in CandleHistory.normalized(daily) {
            let s = start(of: d.t, tf)
            if let last = out.last, last.t == s {
                out[out.count - 1] = Candle(t: s, o: last.o, h: max(last.h, d.h), l: min(last.l, d.l), c: d.c, v: last.v + d.v)
            } else {
                if out.isEmpty { firstDayOfOldest = utc.startOfDay(for: d.date).timeIntervalSince1970 }
                out.append(Candle(t: s, o: d.o, h: d.h, l: d.l, c: d.c, v: d.v))
            }
        }
        if !keepOldest, out.count > 1, let first = out.first, let day = firstDayOfOldest, day > first.t {
            out.removeFirst()
        }
        return out
    }

    /// A window read as days, as weeks or months. The warm-up days are folded in with the
    /// window (a 200-week average still wants every week there is), and `warmup` says only
    /// whether the deep read came: empty when it did, nil when it missed (the store asks again).
    static func window(_ r: CandlesResponse, as tf: Timeframe) -> CandlesResponse {
        guard tf.isCalendarFold else { return r }
        let folded = fold((r.warmup ?? []) + r.candles, into: tf)
        return CandlesResponse(symbol: r.symbol, label: r.label, source: r.source, feed: r.feed, tf: tf.rawValue,
                               candles: folded, last: r.last, changePct24h: r.changePct24h, error: r.error,
                               warmup: r.warmup == nil ? nil : [])
    }

    /// An older page read as days, as weeks or months.
    static func older(_ r: OlderCandlesResponse, as tf: Timeframe) -> OlderCandlesResponse {
        guard tf.isCalendarFold else { return r }
        return OlderCandlesResponse(source: r.source, feed: r.feed,
                                    older: fold(r.older, into: tf, keepOldest: r.exhausted == true),
                                    exhausted: r.exhausted, error: r.error)
    }
}
