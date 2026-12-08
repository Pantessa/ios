import Foundation

// Lane levels (squad ios-chart, 2026-11-30). The pure rules behind levels and the
// measure tool: snapping, crossing and measuring. No UI here, so the tests pin it.

/// A price someone is watching, kept on this iPhone.
struct Level: Codable, Equatable, Identifiable, Hashable {
    var id: UUID
    var price: Double
    /// A short note, at most `Level.noteLimit` characters.
    var note: String?
    var setAt: Date

    static let noteLimit = 40

    init(id: UUID = UUID(), price: Double, note: String? = nil, setAt: Date = Date()) {
        self.id = id
        self.price = price
        self.note = note.map { String($0.prefix(Level.noteLimit)) }
        self.setAt = setAt
    }
}

enum LevelMath {
    /// Signed percent from `last` to `price`: how far the price would have to move to
    /// reach the level. Positive when the level is above the last price.
    static func distancePercent(price: Double, last: Double) -> Double? {
        guard last > 0, price.isFinite, last.isFinite else { return nil }
        return (price - last) / last * 100
    }

    /// "+2.4%", "−0.8%": the distance in a short form for tags (one decimal).
    static func distanceLabel(price: Double, last: Double) -> String {
        guard let pct = distancePercent(price: price, last: last) else { return "–" }
        if abs(pct) < 0.05 { return "0.0%" }
        return (pct > 0 ? "+" : "−") + Format.number(abs(pct), decimals: abs(pct) >= 100 ? 0 : 1) + "%"
    }

    /// Spoken: "2.4 percent above the last price".
    static func distanceSpoken(price: Double, last: Double) -> String {
        guard let pct = distancePercent(price: price, last: last) else { return "" }
        if abs(pct) < 0.05 { return "at the last price" }
        return Format.number(abs(pct), decimals: 1) + " percent " + (pct > 0 ? "above" : "below") + " the last price"
    }

    // MARK: Snap

    /// The round-number step for prices in a visible range: the power of ten that puts
    /// 5 to 50 steps across the range, so ETH at 1,600–1,700 snaps to 10s.
    static func roundStep(span: Double) -> Double {
        guard span > 0, span.isFinite else { return 1 }
        return pow(10, floor(log10(span / 5)))
    }

    /// How close a placed price must be to a candidate to snap: 1.2% of the visible
    /// range, never more than 0.4% of the price itself (so a zoomed-out chart does not
    /// drag a level far), never less than 0.02% of the price.
    static func snapTolerance(price: Double, visibleRange: ClosedRange<Double>) -> Double {
        let span = visibleRange.upperBound - visibleRange.lowerBound
        let byRange = span * 0.012
        return min(max(byRange, price * 0.0002), price * 0.004)
    }

    /// The price to offer instead of `price`, or nil when nothing is close enough.
    /// Candidates: round numbers (the visible range's step and 5× it) and the highs and
    /// lows of the visible candles. The nearest within tolerance wins; a tie goes to the
    /// candle's high or low, then the bigger round number. A snap never moves a level to
    /// the other side of the last price (or onto it).
    static func snap(price: Double, candles: [Candle], visible: ClosedRange<Int>,
                     visibleRange: ClosedRange<Double>, last: Double?) -> Double? {
        guard price > 0, price.isFinite else { return nil }
        let tol = snapTolerance(price: price, visibleRange: visibleRange)
        let step = roundStep(span: visibleRange.upperBound - visibleRange.lowerBound)

        // (value, rank): lower rank wins a tie.
        var candidates: [(Double, Int)] = []
        if !candles.isEmpty {
            let lo = max(0, visible.lowerBound), hi = min(candles.count - 1, visible.upperBound)
            if lo <= hi {
                for c in candles[lo...hi] { candidates.append((c.h, 0)); candidates.append((c.l, 0)) }
            }
        }
        for (mult, rank) in [(5.0, 1), (1.0, 2)] {
            let s = step * mult
            candidates.append(((price / s).rounded() * s, rank))
        }

        let best = candidates
            .filter { abs($0.0 - price) <= tol && $0.0 > 0 }
            .filter { candidate in
                guard let last, last > 0 else { return true }
                let before = price - last, after = candidate.0 - last
                if before == 0 { return true }
                return after != 0 && (before > 0) == (after > 0)
            }
            .min { a, b in
                let da = abs(a.0 - price), db = abs(b.0 - price)
                if abs(da - db) > tol * 1e-6 { return da < db }
                return a.1 < b.1
            }
        // A snap that would move the price by a hair is not worth offering.
        guard let best, abs(best.0 - price) > price * 0.00005 else { return nil }
        return best.0
    }

    /// Where a level dragged by its tag lands for a finger at `price`: the snap when one is
    /// close (same rule as a press, so it never snaps across the last price), else the price.
    static func dragTarget(price: Double, candles: [Candle], visible: ClosedRange<Int>,
                           visibleRange: ClosedRange<Double>, last: Double?) -> (price: Double, snapped: Bool) {
        if let s = snap(price: price, candles: candles, visible: visible, visibleRange: visibleRange, last: last) {
            return (s, true)
        }
        return (price, false)
    }

    /// One nudge step for moving a level with − / +: the visible range's round step.
    static func nudge(price: Double, by direction: Int, visibleRange: ClosedRange<Double>) -> Double {
        let step = roundStep(span: visibleRange.upperBound - visibleRange.lowerBound)
        let onGrid = (price / step).rounded() * step
        // From off-grid, the first nudge lands on the grid in that direction.
        if abs(onGrid - price) > step * 1e-6 {
            let target = direction > 0 ? (price / step).rounded(.up) * step : (price / step).rounded(.down) * step
            return max(target, step)
        }
        return max(onGrid + Double(direction) * step, step)
    }
}

// MARK: - Crossing

/// Says when the live price crosses a kept level, once per crossing. A level that has
/// fired stays quiet until the price has moved away from it by `rearmFraction` of its
/// price and then reaches it again.
struct CrossingWatch: Equatable {
    var rearmFraction: Double = 0.003
    private(set) var lastPrice: Double?
    /// Levels that fired and have not yet moved away.
    private(set) var quiet: Set<UUID> = []

    struct Crossing: Equatable {
        let level: Level
        let up: Bool
    }

    init(rearmFraction: Double = 0.003, lastPrice: Double? = nil) {
        self.rearmFraction = rearmFraction
        self.lastPrice = lastPrice
    }

    /// Feed each new price. Returns the levels crossed since the previous price, nearest
    /// to the previous price first. The first price only sets the baseline.
    mutating func update(price: Double, levels: [Level]) -> [Crossing] {
        guard price.isFinite, price > 0 else { return [] }
        defer { lastPrice = price }
        // Rearm what has moved away.
        for level in levels where quiet.contains(level.id) {
            if abs(price - level.price) >= level.price * rearmFraction { quiet.remove(level.id) }
        }
        quiet = quiet.intersection(levels.map(\.id))
        guard let prev = lastPrice, prev != price else { return [] }
        let up = price > prev
        var out: [Crossing] = []
        for level in levels where !quiet.contains(level.id) {
            let l = level.price
            let crossed = up ? (prev < l && l <= price) : (prev > l && l >= price)
            if crossed {
                out.append(Crossing(level: level, up: up))
                quiet.insert(level.id)
            }
        }
        return out.sorted { abs($0.level.price - prev) < abs($1.level.price - prev) }
    }

    /// The banner's sentence: "ETH crossed $1,650.00." (or two prices, or a count).
    static func sentence(symbol: String, _ crossings: [Crossing]) -> String? {
        switch crossings.count {
        case 0: return nil
        case 1: return "\(symbol) crossed \(Format.price(crossings[0].level.price, symbol: symbol))."
        case 2: return "\(symbol) crossed \(Format.price(crossings[0].level.price, symbol: symbol)) and \(Format.price(crossings[1].level.price, symbol: symbol))."
        default: return "\(symbol) crossed \(crossings.count) of your levels."
        }
    }
}

// MARK: - Measure

struct MeasurePoint: Equatable {
    var index: Int
    var price: Double
}

extension LevelMath {
    /// Where a kept level's price tag sits on the price axis (its centre, in points).
    /// Normally on the level. When the last-price tag (centred on `lastTagY`, the same
    /// `height`) is in the way, the level's tag steps just clear of it: above it for a level
    /// at or over the live price, under it for one below, and the other way round only when
    /// the plot's edge leaves no room. Always inside `top...bottom`. Pure.
    static func tagCenter(levelY: CGFloat, lastTagY: CGFloat?, height: CGFloat, levelIsAbove: Bool,
                          top: CGFloat, bottom: CGFloat) -> CGFloat {
        let low = top + height / 2, high = max(bottom - height / 2, top + height / 2)
        let own = min(max(levelY, low), high)
        guard let lastTagY, abs(own - lastTagY) < height else { return own }
        let over = lastTagY - height, under = lastTagY + height
        let first = levelIsAbove ? over : under, second = levelIsAbove ? under : over
        if first >= low, first <= high { return first }
        if second >= low, second <= high { return second }
        return own
    }
}

/// What the measure tool reads between two points. Pure arithmetic.
struct Measurement: Equatable {
    let change: Double
    let percent: Double?
    let candles: Int
    /// The larger of the two prices: the change keeps its decimals.
    let scale: Double
    /// Seconds of trading time: candles × the timeframe.
    let tradingSeconds: Double
    /// Seconds on the calendar between the two candles' opens.
    let calendarSeconds: Double

    init(from a: MeasurePoint, to b: MeasurePoint, candles series: [Candle], timeframe: Timeframe) {
        change = b.price - a.price
        scale = max(abs(a.price), abs(b.price))
        percent = a.price > 0 ? change / a.price * 100 : nil
        candles = abs(b.index - a.index)
        tradingSeconds = Double(candles) * timeframe.seconds
        if series.indices.contains(a.index), series.indices.contains(b.index) {
            calendarSeconds = abs(series[b.index].t - series[a.index].t)
        } else {
            calendarSeconds = tradingSeconds
        }
    }

    /// True when the calendar ran noticeably longer than the market traded (a weekend,
    /// a night, a holiday). Shown for stocks.
    var calendarDiffers: Bool { calendarSeconds > tradingSeconds * 1.05 + 60 }

    /// "+$42.10 · +2.6% · 14 candles · 14 hours", with "14 hours trading · 3 days on the
    /// calendar" when the two differ.
    var parts: [String] {
        var out = [Format.signedPrice(change, beside: scale)]
        if let percent {
            out.append(abs(percent) < 0.05 ? "0.0%" : (percent > 0 ? "+" : "−") + Format.number(abs(percent), decimals: 1) + "%")
        }
        out.append(candles == 1 ? "1 candle" : "\(candles) candles")
        if calendarDiffers {
            out.append("\(Measurement.duration(tradingSeconds)) trading")
            out.append("\(Measurement.duration(calendarSeconds)) on the calendar")
        } else {
            out.append(Measurement.duration(tradingSeconds))
        }
        return out
    }

    var line: String { parts.joined(separator: " · ") }

    /// "14 hours", "3 days 2 hours", "45 minutes", "0 minutes".
    static func duration(_ seconds: Double) -> String {
        let minutes = Int((seconds / 60).rounded())
        func unit(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
        if minutes < 60 { return unit(minutes, "minute") }
        let hours = minutes / 60, mins = minutes % 60
        if hours < 48 {
            return mins == 0 ? unit(hours, "hour") : unit(hours, "hour") + " " + unit(mins, "minute")
        }
        let days = hours / 24, rem = hours % 24
        if days >= 60 { return unit(Int((Double(days) / 7).rounded()), "week") }
        return rem == 0 ? unit(days, "day") : unit(days, "day") + " " + unit(rem, "hour")
    }
}

// `Timeframe.seconds` (one candle's width) is defined once, in Chart/Read/ReadFacts.swift.
