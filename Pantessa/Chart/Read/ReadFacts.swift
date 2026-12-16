import Foundation

// THE READ for the chart (squad ios-chart, lane read, 2026-11-30).
//
// The chart says, in one plain sentence, what the candles on screen show. Arithmetic in
// words: no model, no opinion, no forecast, no advice. This file finds the FACTS (pure,
// every one with the numbers behind it); `ReadWriter` picks one or two and words them.

/// The thresholds. Each one is named here with the reason it has that value, so a change
/// is a decision someone can read.
enum ReadRules {
    /// Below this many candles in the window there is no "range" or "run" worth stating.
    static let minCandlesForRange = 8
    /// The window's range position: within this share of the range from the top is "near the high".
    static let nearExtremeShare = 0.15
    /// Within this percent of the window's high (or low) the price IS at it, not near it.
    static let atExtremePct = 0.15
    /// A candle is "the biggest move" worth naming only when it is this many times the window's
    /// median candle move. Not 3: in 60 ordinary candles the largest is already about 3.6 times
    /// the median, so 3 would name a "biggest move" in almost every window. Five is unusual.
    static let bigCandleMultiple = 5.0
    /// ...and moved at least this much: a 0.2% candle is not news even in a still market.
    static let bigCandleMinPct = 0.5
    /// Candles needed before a "biggest candle" or "volume" claim means anything.
    static let minCandlesForStats = 20
    /// The latest candles whose volume is compared with the window's median.
    static let volumeRecent = 3
    /// "About twice the usual" only from here up: anything less is not clearly unusual.
    static let volumeUnusualRatio = 2.0
    /// The feed "has volume" when at least this share of the window's candles carry some.
    static let volumePresentShare = 0.8
    /// A run of same-direction closes is worth a clause from this length: six in a row has
    /// odds under 2 in 100 for a fair coin, so it is unusual without being rare.
    static let minRun = 6
    /// Quiet: the latest stretch's range is under this share of the usual stretch's range.
    static let quietRatio = 0.5
    /// Earlier stretches needed to know what "usual" is.
    static let quietMinBlocks = 3
    /// A stock "gapped" when it opened at least this far from the prior close.
    static let gapPct = 1.5
    /// An open market's latest daily candle counts as "today" only when it began this recently.
    static let gapFreshness: TimeInterval = 86_400
    /// The window change is not repeated when the window is this close to the day change's 24 hours.
    static let sameAsDayTolerance = 0.25

    /// The stretch "quiet" compares, by timeframe: about a day of crypto at 1h, an hour at 1m.
    static func quietCandles(_ tf: Timeframe) -> Int {
        switch tf {
        case .m1: return 30     // half an hour
        case .m15: return 16    // four hours
        case .h1: return 24     // a day
        case .h4: return 18     // three days
        case .d1: return 10     // two trading weeks, or ten crypto days
        case .w1: return 8      // two months
        case .mo1: return 6     // half a year
        }
    }
}

extension Timeframe {
    /// One candle's width in seconds. A month is counted as 30 days here; where a month's own
    /// length matters (the live candle, a call's place), use `end(ofCandleAt:)`.
    var seconds: TimeInterval {
        switch self {
        case .m1: return 60
        case .m15: return 900
        case .h1: return 3600
        case .h4: return 14_400
        case .d1: return 86_400
        case .w1: return 604_800
        case .mo1: return 2_592_000
        }
    }

    /// When the candle that opened at `t` closes: `t + seconds`, or the next month's first day.
    func end(ofCandleAt t: Double) -> Double {
        guard self == .mo1 else { return t + seconds }
        return CandleFold.nextMonth(after: t)
    }

    /// The calendar the time axis reads candles in. A week or a month opens at midnight UTC
    /// (the daily candles it is made of do), so it is labelled in UTC: December's candle reads
    /// "Dec" in New York too, not "Nov 30".
    var axisCalendar: Calendar { isCalendarFold ? CandleFold.utc : .current }
}

/// What the read needs from the live quote. A plain struct so tests can make one.
struct ReadQuote: Equatable {
    var last: Double
    var chgPct: Double
    /// "open", "closed" or "24/7" (anything else is treated as open).
    var session: String

    init(last: Double, chgPct: Double, session: String) {
        self.last = last; self.chgPct = chgPct; self.session = session
    }

    init(_ quote: Quote) {
        self.init(last: quote.last, chgPct: quote.chgPct, session: quote.session)
    }
}

enum ReadSession: Equatable {
    /// Crypto: the day change is a rolling 24 hours (the price block says "24h").
    case always
    /// A stock market that is open now (the price block says "today").
    case open
    /// Closed now: the read speaks in the past tense.
    case closed
    /// No quote: no day change, present tense, no "today".
    case unknown

    init(_ quote: ReadQuote?) {
        switch quote?.session {
        case nil: self = .unknown
        case "24/7": self = .always
        case "closed": self = .closed
        default: self = .open
        }
    }
}

/// What a tapped fact points at on the chart. Indices are in the full candle series.
enum ReadHighlight: Equatable, Hashable {
    case candle(index: Int)
    case level(price: Double, label: String)
    case span(ClosedRange<Int>)
}

struct ReadInput {
    var symbol: String
    var timeframe: Timeframe
    /// The full series, oldest first.
    var candles: [Candle]
    /// The slice on screen (nil = all of `candles`).
    var visible: ClosedRange<Int>?
    var quote: ReadQuote?
    var now: Date

    init(symbol: String, timeframe: Timeframe, candles: [Candle], visible: ClosedRange<Int>? = nil, quote: ReadQuote?, now: Date = Date()) {
        self.symbol = symbol; self.timeframe = timeframe; self.candles = candles
        self.visible = visible; self.quote = quote; self.now = now
    }
}

/// One true thing about the window, with its numbers.
struct ReadFact: Equatable, Identifiable {
    enum Kind: Equatable {
        /// The quote's own day change, so the read agrees with the price block.
        case dayChange(pct: Double)
        /// First candle's open to the last price.
        case windowChange(pct: Double)
        /// The last price is at the window's high (or low).
        case atExtreme(high: Bool, price: Double)
        /// Near the high (or low): this far from it, in percent of the price.
        case nearExtreme(high: Bool, distancePct: Double, price: Double)
        /// The window's high or low as a plain reference line (the "more" list).
        case extreme(high: Bool, price: Double, distancePct: Double)
        /// The largest close-to-close candle move, `multiple` times the median.
        case biggestCandle(pct: Double, index: Int, multiple: Double, date: Date)
        /// The latest candles' volume against the window's median.
        case volume(ratio: Double, recent: Int)
        /// Same-direction closes at the end of the window.
        case run(count: Int, up: Bool)
        /// The latest stretch's range as a share of the usual stretch's range.
        case quiet(ratio: Double, candles: Int)
        /// A stock's latest session opened this far from the prior close.
        case gap(pct: Double, index: Int)
        /// How far the window's high is above its low, in percent of the low (the "more" list).
        case rangeWidth(pct: Double)
        /// The market is closed now.
        case closed
    }

    let kind: Kind
    /// How unusual it is, 0...1. An unusual thing beats a usual thing.
    let salience: Double
    let highlight: ReadHighlight?

    var id: String {
        switch kind {
        case .dayChange: return "day"
        case .windowChange: return "window"
        case .atExtreme(let high, _): return high ? "at-high" : "at-low"
        case .nearExtreme(let high, _, _): return high ? "near-high" : "near-low"
        case .extreme(let high, _, _): return high ? "high" : "low"
        case .biggestCandle: return "biggest"
        case .volume: return "volume"
        case .run: return "run"
        case .quiet: return "quiet"
        case .gap: return "gap"
        case .rangeWidth: return "width"
        case .closed: return "closed"
        }
    }

    /// The window's range family (change, high, low): the sentence states at most one of them.
    var isRangeFamily: Bool {
        switch kind {
        case .windowChange, .atExtreme, .nearExtreme, .extreme: return true
        default: return false
        }
    }
}

/// Everything the read knows about one window.
struct ReadFacts: Equatable {
    var symbol: String
    var timeframe: Timeframe
    var session: ReadSession
    /// Wall-clock seconds the window covers (first candle's open to the last candle's end).
    var windowSeconds: TimeInterval
    /// Seconds the quiet stretch covers.
    var quietSeconds: TimeInterval
    var lastPrice: Double?
    var facts: [ReadFact]

    func fact(_ id: String) -> ReadFact? { facts.first { $0.id == id } }

    /// Finds every fact the window supports. Too few candles give fewer facts, never nonsense.
    static func compute(_ input: ReadInput) -> ReadFacts {
        let all = input.candles
        let session = ReadSession(input.quote)
        var out = ReadFacts(symbol: input.symbol, timeframe: input.timeframe, session: session,
                            windowSeconds: 0, quietSeconds: 0, lastPrice: nil, facts: [])

        if let q = input.quote, q.chgPct.isFinite {
            out.facts.append(ReadFact(kind: .dayChange(pct: q.chgPct), salience: 0.2, highlight: nil))
        }
        if session == .closed {
            out.facts.append(ReadFact(kind: .closed, salience: 0, highlight: nil))
        }

        // The window, clamped to the data, with only sane candles.
        guard !all.isEmpty else { return out }
        let lo = max(0, min(all.count - 1, input.visible?.lowerBound ?? 0))
        let hi = max(lo, min(all.count - 1, input.visible?.upperBound ?? all.count - 1))
        let window = Array(lo...hi).filter { valid(all[$0]) }
        guard let firstI = window.first, let lastI = window.last else { return out }

        let tfSec = input.timeframe.seconds
        out.windowSeconds = max(0, all[lastI].t + tfSec - all[firstI].t)
        let quoteLast = input.quote.map(\.last).flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        let last = quoteLast ?? all[lastI].c
        out.lastPrice = last
        // The newest candle is still forming while the market trades.
        let lastInProgress = session != .closed && all[lastI].t + tfSec > input.now.timeIntervalSince1970
        let completed = lastInProgress ? Array(window.dropLast()) : window

        // Change over the window.
        if window.count >= 2, all[firstI].o > 0 {
            let pct = (last - all[firstI].o) / all[firstI].o * 100
            if pct.isFinite {
                out.facts.append(ReadFact(kind: .windowChange(pct: pct),
                                          salience: 0.3 + min(abs(pct) / 40, 0.4),
                                          highlight: .span(firstI...lastI)))
            }
        }

        // Where the price sits in the window's range.
        if window.count >= ReadRules.minCandlesForRange {
            let wHigh = max(window.map { all[$0].h }.max() ?? last, last)
            let wLow = min(window.map { all[$0].l }.min() ?? last, last)
            if wHigh > wLow, wLow > 0 {
                let fromHigh = (wHigh - last) / last * 100
                let fromLow = (last - wLow) / last * 100
                let share = (last - wLow) / (wHigh - wLow)
                if fromHigh <= ReadRules.atExtremePct {
                    out.facts.append(ReadFact(kind: .atExtreme(high: true, price: wHigh), salience: 0.8,
                                              highlight: .level(price: wHigh, label: "High")))
                } else if fromLow <= ReadRules.atExtremePct {
                    out.facts.append(ReadFact(kind: .atExtreme(high: false, price: wLow), salience: 0.8,
                                              highlight: .level(price: wLow, label: "Low")))
                } else if share >= 1 - ReadRules.nearExtremeShare {
                    out.facts.append(ReadFact(kind: .nearExtreme(high: true, distancePct: fromHigh, price: wHigh), salience: 0.4,
                                              highlight: .level(price: wHigh, label: "High")))
                } else if share <= ReadRules.nearExtremeShare {
                    out.facts.append(ReadFact(kind: .nearExtreme(high: false, distancePct: fromLow, price: wLow), salience: 0.4,
                                              highlight: .level(price: wLow, label: "Low")))
                }
                out.facts.append(ReadFact(kind: .extreme(high: true, price: wHigh, distancePct: fromHigh), salience: 0.05,
                                          highlight: .level(price: wHigh, label: "High")))
                out.facts.append(ReadFact(kind: .extreme(high: false, price: wLow, distancePct: fromLow), salience: 0.04,
                                          highlight: .level(price: wLow, label: "Low")))
                out.facts.append(ReadFact(kind: .rangeWidth(pct: (wHigh - wLow) / wLow * 100), salience: 0.03,
                                          highlight: .span(firstI...lastI)))
            }
        }

        // The biggest single-candle move (close to close; the first candle uses its open).
        if window.count >= ReadRules.minCandlesForStats {
            var moves: [(i: Int, pct: Double)] = []
            for i in window {
                // After a pause (a stock's night, a feed gap) the move is the candle's own body:
                // the jump across the pause did not happen "in one hour".
                let continuous = i > 0 && valid(all[i - 1]) && all[i].t - all[i - 1].t <= tfSec * 1.5
                let base = continuous ? all[i - 1].c : all[i].o
                guard base > 0 else { continue }
                let pct = (all[i].c - base) / base * 100
                if pct.isFinite { moves.append((i, pct)) }
            }
            let med = median(moves.map { abs($0.pct) })
            if let top = moves.max(by: { abs($0.pct) < abs($1.pct) }), med > 0 {
                let multiple = abs(top.pct) / med
                if multiple >= ReadRules.bigCandleMultiple, abs(top.pct) >= ReadRules.bigCandleMinPct {
                    // Recent beats old: the last five candles gain, the older three quarters lose.
                    let pos = window.firstIndex(of: top.i) ?? 0
                    let age = top.i >= lastI - 4 ? 0.1 : (Double(pos) < Double(window.count) * 0.75 ? -0.1 : 0)
                    out.facts.append(ReadFact(kind: .biggestCandle(pct: top.pct, index: top.i, multiple: multiple, date: all[top.i].date),
                                              salience: 0.45 + min((multiple - ReadRules.bigCandleMultiple) / 20, 0.25) + age,
                                              highlight: .candle(index: top.i)))
                }
            }
        }

        // Unusual volume: the latest completed candles against the window's median. Only while
        // the market trades (a closed market's last candles are yesterday's close), and for a
        // stock only on daily candles: intraday stock candles mix in thin pre- and after-hours
        // trading, so any regular-hours candle looks like "ten times the usual".
        if session != .closed, session != .open || input.timeframe == .d1, completed.count >= ReadRules.minCandlesForStats {
            let vols = completed.map { all[$0].v }
            let withVolume = vols.filter { $0 > 0 }.count
            if Double(withVolume) >= Double(vols.count) * ReadRules.volumePresentShare {
                let n = ReadRules.volumeRecent
                let recent = Array(completed.suffix(n))
                let earlier = vols.dropLast(n)
                let usual = median(Array(earlier))
                let recentMean = recent.map { all[$0].v }.reduce(0, +) / Double(n)
                if usual > 0 {
                    let ratio = recentMean / usual
                    if ratio.isFinite, ratio >= ReadRules.volumeUnusualRatio, let a = recent.first, let b = recent.last {
                        out.facts.append(ReadFact(kind: .volume(ratio: ratio, recent: n),
                                                  salience: 0.5 + min((ratio - 2) / 8, 0.35),
                                                  highlight: .span(a...b)))
                    }
                }
            }
        }

        // The run of same-direction closes at the end of the window (completed candles only).
        if completed.count >= ReadRules.minRun + 1 {
            var count = 0
            var up: Bool?
            var k = completed.count - 1
            while k >= 1 {
                let cur = all[completed[k]].c, prev = all[completed[k - 1]].c
                if cur == prev { break }
                let dirUp = cur > prev
                if up == nil { up = dirUp }
                if dirUp != up { break }
                count += 1
                k -= 1
            }
            if let up, count >= ReadRules.minRun {
                let start = completed[completed.count - count]
                out.facts.append(ReadFact(kind: .run(count: count, up: up),
                                          salience: 0.4 + min(Double(count - ReadRules.minRun) * 0.05, 0.3),
                                          highlight: .span(start...completed[completed.count - 1])))
            }
        }

        // Quiet: the latest stretch's range against the usual range of earlier stretches.
        let k = ReadRules.quietCandles(input.timeframe)
        // Not for a closed market, and for a stock only on daily candles (thin night candles are
        // always "quiet").
        let quietAllowed = session == .always || session == .unknown || (session == .open && input.timeframe == .d1)
        if quietAllowed, window.count >= k * (ReadRules.quietMinBlocks + 1) {
            func range(_ idx: ArraySlice<Int>) -> Double? {
                guard let h = idx.map({ all[$0].h }).max(), let l = idx.map({ all[$0].l }).min(), l > 0 else { return nil }
                return (h - l) / l
            }
            let latest = window.suffix(k)
            var blocks: [Double] = []
            var end = window.count - k
            while end - k >= 0 {
                if let r = range(window[(end - k)..<end]) { blocks.append(r) }
                end -= k
            }
            if let recent = range(latest), blocks.count >= ReadRules.quietMinBlocks {
                let usual = median(blocks)
                if usual > 0 {
                    let ratio = recent / usual
                    if ratio.isFinite, ratio < ReadRules.quietRatio, let a = latest.first, let b = latest.last {
                        out.quietSeconds = all[b].t + tfSec - all[a].t
                        out.facts.append(ReadFact(kind: .quiet(ratio: ratio, candles: k),
                                                  salience: 0.5 + (ReadRules.quietRatio - ratio),
                                                  highlight: .span(a...b)))
                    }
                }
            }
        }

        // A stock's gap: the latest daily candle's open against the prior close. Daily candles
        // only (intraday stock candles start in thin pre-market trading, not at the open), and
        // while open only when that candle is today's: the feed's daily candles can lag a day.
        if session == .open || session == .closed, input.timeframe == .d1, window.count >= 2 {
            let start: Int? = session == .closed || all[lastI].t >= input.now.timeIntervalSince1970 - ReadRules.gapFreshness
                ? lastI : nil
            if let s = start, let prevPos = window.firstIndex(of: s), prevPos >= 1 {
                let prevClose = all[window[prevPos - 1]].c
                let pct = prevClose > 0 ? (all[s].o - prevClose) / prevClose * 100 : .nan
                if pct.isFinite, abs(pct) >= ReadRules.gapPct {
                    out.facts.append(ReadFact(kind: .gap(pct: pct, index: s),
                                              salience: 0.6 + min(abs(pct) / 20, 0.3),
                                              highlight: .candle(index: s)))
                }
            }
        }

        return out
    }

    static func valid(_ c: Candle) -> Bool {
        [c.t, c.o, c.h, c.l, c.c, c.v].allSatisfy(\.isFinite) && c.o > 0 && c.c > 0 && c.h >= c.l && c.l > 0
    }

    static func median(_ xs: [Double]) -> Double {
        let s = xs.filter(\.isFinite).sorted()
        guard !s.isEmpty else { return 0 }
        let m = s.count / 2
        return s.count % 2 == 0 ? (s[m - 1] + s[m]) / 2 : s[m]
    }
}
