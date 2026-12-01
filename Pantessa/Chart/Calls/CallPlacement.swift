import Foundation

// Lane calls (squad ios-chart, 2026-11-30): where a public call sits on the candles.
// Pure: no views, no network. Every rule here is unit-tested in ChartCallsTests.

/// The site judges a call on the close this many days after it (lib/called-it/spec.ts JUDGE_DAYS).
enum CallRules {
    static let judgeDays: Double = 30
    /// A pin's footprint across, in points. Pins closer than this are clustered.
    /// The engine's flag (15pt) plus the count beside a stack's flag.
    static let pinWidth: CGFloat = 28
}

// `Timeframe.seconds` (one candle's width) is defined once, in Chart/Read/ReadFacts.swift.

/// One call placed on one candle of the series on screen.
struct PlacedCall: Equatable, Identifiable {
    let handle: String
    let call: CalledCall
    /// The candle whose interval holds the post (or, for a post made while the market
    /// was closed, the next candle that opened).
    let index: Int
    /// The post was made while the market was closed; the pin sits on the next candle
    /// that opened and the card says when it was really posted.
    let postedWhileClosed: Bool
    /// The price the pin is drawn at: above the high for a bearish call, below the low otherwise.
    let pinPrice: Double
    /// Where the pin hangs: true = above the candle.
    let above: Bool
    /// The candle's high. The engine (round 1) hangs every flag ABOVE its price, so the marks it
    /// draws use the high for both stances: a flag never sits on a candle. `pinPrice`/`above`
    /// keep the stance's side for when the engine can hang a flag below a low.
    let high: Double
    /// The price when it was posted: the route's `priceAt` (the close it judges from), else
    /// that candle's close.
    let postedPrice: Double

    var id: String { CallMarkID.call(handle: handle, postId: call.postId) }
}

enum CallPlacement {
    /// The candle a moment belongs to, or nil when it is not on this chart.
    /// - Inside a candle's interval [t, t + length): that candle.
    /// - In a gap between candles (a stock's night or weekend): the next candle that opens,
    ///   with `closed` true.
    /// - Before the first candle opened or after the last one closed: nil. Never clamped onto
    ///   an edge candle as if it happened there.
    static func candleIndex(postedAtMs: Double, candles: [Candle], timeframe: Timeframe) -> (index: Int, closed: Bool)? {
        guard let first = candles.first, let last = candles.last else { return nil }
        let t = postedAtMs / 1000
        let length = timeframe.seconds
        if t < first.t || t >= last.t + length { return nil }
        // Binary search: the last candle that opened at or before t.
        var lo = 0, hi = candles.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if candles[mid].t <= t { lo = mid } else { hi = mid - 1 }
        }
        if t < candles[lo].t + length { return (lo, false) }
        // Between candles: the market was closed. The next candle that opens owns it.
        let next = lo + 1
        return next < candles.count ? (next, true) : nil
    }

    /// Every call of these records that lands on these candles, date ascending.
    static func place(_ records: [(handle: String, calls: [CalledCall])], candles: [Candle], timeframe: Timeframe) -> [PlacedCall] {
        var out: [PlacedCall] = []
        for record in records {
            for call in record.calls {
                guard let spot = candleIndex(postedAtMs: call.postedAt, candles: candles, timeframe: timeframe) else { continue }
                let candle = candles[spot.index]
                let bear = call.stance == "bear"
                out.append(PlacedCall(
                    handle: record.handle, call: call, index: spot.index, postedWhileClosed: spot.closed,
                    pinPrice: bear ? candle.h : candle.l, above: bear, high: candle.h,
                    postedPrice: call.priceAt ?? candle.c))
            }
        }
        return out.sorted { ($0.call.postedAt, $0.handle) < ($1.call.postedAt, $1.handle) }
    }

    /// How many candles one pin may cover at this zoom, so pins never overlap:
    /// a pin is `CallRules.pinWidth` across, a candle slot is `slotWidth`.
    static func bucketSize(slotWidth: CGFloat) -> Int {
        guard slotWidth > 0, slotWidth.isFinite else { return 1 }
        return max(1, Int((CallRules.pinWidth / slotWidth).rounded(.up)))
    }

    /// Groups placed calls into pins. Calls on the same candle always share one pin; when the
    /// candles are narrower than a pin, calls in the same run of `bucketSize` candles do too.
    /// Buckets are fixed runs of the series (index / size), so a pin does not jump while panning.
    /// The selected call always keeps a pin of its own.
    static func cluster(_ placed: [PlacedCall], slotWidth: CGFloat, selected: String? = nil) -> [CallPin] {
        let size = bucketSize(slotWidth: slotWidth)
        var groups: [Int: [PlacedCall]] = [:]
        var pins: [CallPin] = []
        for p in placed {
            if p.call.postId == selected {
                pins.append(CallPin(members: [p]))
            } else {
                groups[p.index / size, default: []].append(p)
            }
        }
        pins += groups.values.map { CallPin(members: $0) }
        return pins.sorted { ($0.index, $0.id) < ($1.index, $1.id) }
    }
}

/// One thing pinned on the chart: a single call, or several that share a spot.
struct CallPin: Equatable, Identifiable {
    let members: [PlacedCall]

    var isStack: Bool { members.count > 1 }
    var count: Int { members.count }
    /// A stack sits on its middle call's candle, so it reads as the centre of its run.
    var index: Int {
        let idx = members.map(\.index).sorted()
        return idx[idx.count / 2]
    }
    /// A stack hangs above only when every call in it is bearish.
    var above: Bool { members.allSatisfy(\.above) }
    var price: Double {
        above ? members.map(\.pinPrice).max() ?? 0 : members.filter { !$0.above }.map(\.pinPrice).min() ?? 0
    }
    var id: String {
        isStack ? CallMarkID.stack(members.map(\.call.postId)) : members[0].id
    }
    /// The engine's mark kind: the verdict for one call; `stack` for several.
    var kind: String { isStack ? "stack" : CallMarkID.kind(members[0].call.verdict) }

    /// The engine's mark. Bearish calls hang above the highest high of the pin's candles; bullish
    /// ones (and a mixed stack) hang below the lowest low (lane polish: both used to sit above).
    var mark: ChartMark {
        ChartMark(id: id, index: Double(index), price: above ? (members.map(\.high).max() ?? price) : price, kind: kind,
                  placement: above ? .above : .below, count: isStack ? count : nil)
    }
}

/// Mark ids that map back to calls.
enum CallMarkID {
    static func call(handle: String, postId: String) -> String { "call:\(handle):\(postId)" }
    static func stack(_ postIds: [String]) -> String { "calls:" + postIds.sorted().joined(separator: ",") }

    enum Parsed: Equatable { case call(handle: String, postId: String), stack([String]) }

    static func parse(_ id: String) -> Parsed? {
        if id.hasPrefix("calls:") {
            let ids = id.dropFirst(6).split(separator: ",").map(String.init)
            return ids.isEmpty ? nil : .stack(ids)
        }
        let parts = id.split(separator: ":", maxSplits: 2).map(String.init)
        guard parts.count == 3, parts[0] == "call" else { return nil }
        return .call(handle: parts[1], postId: parts[2])
    }

    static func kind(_ verdict: CallVerdict) -> String {
        switch verdict {
        case .right: return "hit"
        case .wrong: return "miss"
        case .flat: return "flat"
        case .open: return "open"
        }
    }
}

/// What the price did next, laid out on the candles: from the call's candle to the candle
/// it was judged on (30 days later), or to the latest candle while it is still open.
struct CallOutcome: Equatable {
    let startIndex: Int
    let endIndex: Int
    let startPrice: Double
    let endPrice: Double
    /// The judged move as the route gives it (a fraction). Never recomputed here.
    let move: Double
    let verdict: CallVerdict
    /// The judging moment is past the last candle (an open call, or a window cut short).
    let reachesLatest: Bool

    static func make(for placed: PlacedCall, candles: [Candle], timeframe: Timeframe) -> CallOutcome? {
        guard !candles.isEmpty else { return nil }
        let judgedAtMs = placed.call.postedAt + CallRules.judgeDays * 86_400_000
        let end: Int
        let latest: Bool
        if placed.call.verdict == .open {
            end = candles.count - 1; latest = true
        } else if let spot = CallPlacement.candleIndex(postedAtMs: judgedAtMs, candles: candles, timeframe: timeframe) {
            end = spot.index; latest = false
        } else {
            end = candles.count - 1; latest = true
        }
        let start = placed.postedPrice
        return CallOutcome(startIndex: placed.index, endIndex: max(placed.index, end),
                           startPrice: start, endPrice: start * (1 + placed.call.judgedPct),
                           move: placed.call.judgedPct, verdict: placed.call.verdict, reachesLatest: latest)
    }
}

/// Words the chart and the card share. The site's words, one decimal like the site prints.
enum CallWords {
    static func move(_ fraction: Double) -> String {
        let pct = fraction * 100
        let body = Format.number(abs(pct), decimals: 1) + "%"   // lane qa: one source, en_US
        if abs(pct) < 0.05 { return "0.0%" }
        return (pct > 0 ? "+" : "\u{2212}") + body
    }

    static func judged(_ call: CalledCall) -> String {
        call.verdict == .open ? "\(move(call.judgedPct)) so far" : "\(move(call.judgedPct)) in 30 days"
    }

    static func stance(_ stance: String) -> String {
        switch stance {
        case "bull": return "Bullish"
        case "bear": return "Bearish"
        default: return stance.capitalized
        }
    }

    /// The site's glyphs (lib/tv/called-pins VERDICT_GLYPH).
    static func glyph(_ verdict: CallVerdict) -> String {
        switch verdict {
        case .right: return "\u{2713}"
        case .wrong: return "\u{2715}"
        case .flat: return "\u{2013}"
        case .open: return "?"
        }
    }
}
