import CoreGraphics
import Foundation

/// The chart's axes: "nice" price steps, compact price labels, and time labels at real
/// calendar boundaries that never overlap. Pure, so the tests pin it.
enum ChartAxis {
    // MARK: Price

    /// A "nice" step (1, 2, 2.5 or 5 times a power of ten) giving about `target` lines.
    static func niceStep(span: Double, target: Int) -> Double {
        guard span > 0, span.isFinite, target > 0 else { return 1 }
        let raw = span / Double(target)
        let power = pow(10, floor(log10(raw)))
        let m = raw / power
        let nice: Double = m <= 1 ? 1 : m <= 2 ? 2 : m <= 2.5 ? 2.5 : m <= 5 ? 5 : 10
        return nice * power
    }

    /// Prices on the grid inside `range`, every `step`.
    static func priceTicks(range: ClosedRange<Double>, step: Double) -> [Double] {
        guard step > 0, range.upperBound > range.lowerBound else { return [] }
        var v = (range.lowerBound / step).rounded(.up) * step
        var out: [Double] = []
        while v <= range.upperBound + step * 1e-9, out.count < 40 {
            out.append(abs(v) < step * 1e-9 ? 0 : v)
            v += step
        }
        return out
    }

    /// Ticks for a log scale. On a log axis a price step takes more room low down and less
    /// high up, so one linear step is either crowded at the top or empty at the bottom (a coin
    /// that moved 5x). Instead the step is chosen locally: at each price, the nice step that
    /// fills about one line's room (`minGap`, or the plot over `target`), so the grid reads
    /// 100, 120, 140 … 200, 250, 300, 400, 500 with even gaps on screen. `minGap` is in points.
    static func logTicks(viewport: ChartViewport, target: Int, minGap: CGFloat) -> [Double] {
        let r = viewport.priceRange
        let h = Double(viewport.plot.height)
        guard r.lowerBound > 0, r.upperBound > r.lowerBound, h > 0, target > 0 else {
            return priceTicks(range: r, step: niceStep(span: r.upperBound - r.lowerBound, target: max(target, 1)))
        }
        let lnSpan = log(r.upperBound / r.lowerBound)
        let room = max(Double(minGap), h / Double(target))
        // The price a line's room covers at price p: p * lnSpan * room / h.
        func local(_ p: Double) -> Double { niceStep(span: p * lnSpan * room / h, target: 1) }
        var out: [Double] = []
        var p = r.lowerBound
        var step = local(p)
        var next = (p / step).rounded(.up) * step
        while next <= r.upperBound * (1 + 1e-12), out.count < 40 {
            out.append(next)
            p = next
            step = local(p)
            next = ((p + step) / step).rounded(.up) * step
            if next - p < step * 0.999 { next += step }
        }
        return out
    }

    /// The step a set of grid prices needs for its labels: the finest gap between neighbours.
    static func labelStep(_ ticks: [Double], fallback: Double) -> Double {
        guard ticks.count > 1 else { return fallback }
        var m = Double.infinity
        for i in 1..<ticks.count { m = min(m, ticks[i] - ticks[i - 1]) }
        return m.isFinite && m > 0 ? min(m, fallback) : fallback
    }

    /// Decimals a label needs to tell two neighbouring grid lines apart.
    static func decimals(forStep step: Double) -> Int {
        guard step > 0, step.isFinite else { return 2 }
        var d = max(0, Int(-floor(log10(step) + 1e-9)))
        // 2.5, 0.25: one more digit than the power of ten says.
        let e = floor(log10(step) + 1e-9)
        let m = step / pow(10, e)
        if abs(m - 2.5) < 1e-6, e <= 0 { d += 1 }
        return min(d, 12)
    }

    private static let subscripts: [Character] = ["₀", "₁", "₂", "₃", "₄", "₅", "₆", "₇", "₈", "₉"]

    /// An axis price with no currency sign: "2,750", "1,632.5", "0.0421", and for a price
    /// under a tenth of a cent the zeros counted in subscript, "0.0₅82" (= 0.00000082).
    static func priceLabel(_ value: Double, step: Double) -> String {
        guard value.isFinite else { return "–" }
        let d = decimals(forStep: step)
        let mag = abs(value)
        if mag > 0, mag < 0.001 {
            // Zeros after the point before the first significant digit.
            let zeros = Int(-floor(log10(mag))) - 1
            let sig = max(2, d - zeros)   // digits after the zeros
            let digits = Int((mag * pow(10, Double(zeros + sig))).rounded())
            var tail = String(digits)
            if tail.count > sig { tail = String(tail.prefix(sig)) }   // rounding carried over
            let sub = String(String(zeros).map { subscripts[Int(String($0))!] })
            return (value < 0 ? "−" : "") + "0.0" + sub + tail
        }
        return (value < 0 ? "−" : "") + Format.number(mag, decimals: d)
    }

    /// A price on a tag (last price, crosshair): one digit finer than the grid.
    /// Cents for a price over a dollar, four significant digits under it.
    /// With `decimals` (the venue's own price step, `PriceTicks`), the tag shows exactly those,
    /// so it reads the same as the price in the header.
    static func tagLabel(_ value: Double, step: Double, decimals: Int? = nil) -> String {
        if let decimals { return priceLabel(value, step: pow(10, -Double(decimals))) }
        let mag = abs(value)
        let own: Double = mag >= 1 ? 0.01 : mag > 0 ? pow(10, floor(log10(mag)) - 3) : 0.01
        return priceLabel(value, step: min(step / 10, own))
    }

    // MARK: Time

    /// How significant the boundary at the start of a candle is, compared with the candle
    /// before it: 0 none ... `year`. Buckets are in the device's calendar.
    enum Rank: Int, Comparable {
        case none = 0, min5, min15, min30, hour, hour3, hour6, hour12, day, day2, day5, halfMonth, month, quarter, year
        static func < (a: Rank, b: Rank) -> Bool { a.rawValue < b.rawValue }
    }

    static func rank(_ t: Double, after prev: Double?, calendar: Calendar) -> Rank {
        guard let prev else { return .year }
        let a = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: Date(timeIntervalSince1970: prev))
        let b = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: Date(timeIntervalSince1970: t))
        if a.year != b.year { return .year }
        if (a.month! - 1) / 3 != (b.month! - 1) / 3 { return .quarter }
        if a.month != b.month { return .month }
        // Nested day tiers, so labels land on round dates at a steady rhythm:
        // the 1st and 16th, then every fifth day (1, 6, 11, 16, 21, 26), odd days, then every day.
        if (a.day! < 16) != (b.day! < 16) { return .halfMonth }
        if min((a.day! - 1) / 5, 5) != min((b.day! - 1) / 5, 5) { return .day5 }
        if a.day != b.day, b.day! % 2 == 1 { return .day2 }   // odd days: every other day
        if a.day != b.day { return .day }
        for (r, h) in [(Rank.hour12, 12), (.hour6, 6), (.hour3, 3), (.hour, 1)] where a.hour! / h != b.hour! / h {
            return r
        }
        for (r, m) in [(Rank.min30, 30), (.min15, 15), (.min5, 5)] where a.minute! / m != b.minute! / m {
            return r
        }
        return .none
    }

    /// Each candle's label at its own rank (computed once per series).
    static func labels(_ candles: [Candle], ranks: [Rank], timeframe: Timeframe, calendar: Calendar = .current) -> [String] {
        zip(candles, ranks).map { $1 == .none ? "" : timeLabel($0.t, rank: $1, timeframe: timeframe, calendar: calendar) }
    }

    static func ranks(_ candles: [Candle], calendar: Calendar = .current) -> [Rank] {
        var out: [Rank] = []
        out.reserveCapacity(candles.count)
        var prev: Double?
        for c in candles {
            out.append(rank(c.t, after: prev, calendar: calendar))
            prev = c.t
        }
        return out
    }

    /// The text for a boundary of that rank: a year, a month, a date, or a clock time.
    static func timeLabel(_ t: Double, rank: Rank, timeframe: Timeframe, calendar: Calendar = .current) -> String {
        let date = Date(timeIntervalSince1970: t)
        let style = Date.FormatStyle(locale: Locale(identifier: "en_US"), calendar: calendar, timeZone: calendar.timeZone)
        switch rank {
        case .year: return date.formatted(style.year())
        case .quarter, .month: return date.formatted(style.month(.abbreviated))
        case .halfMonth, .day5, .day2, .day: return date.formatted(style.month(.abbreviated).day())
        default:
            let c = calendar.dateComponents([.hour, .minute], from: date)
            return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
        }
    }

    /// One label on the time axis.
    struct TimeTick: Equatable {
        let index: Int
        let rank: Rank
        let text: String
    }

    /// Picks time labels for the whole series at a zoom: the most significant boundaries
    /// first, then finer ones wherever they fit, never closer than `minGap` points apart
    /// (measured from label centres, with each label's width from `width(text)`).
    /// Chosen over the whole series, not the visible slice, so labels stay put while panning.
    static func timeTicks(ranks: [Rank], labels: [String], slotWidth: CGFloat,
                          minGap: CGFloat, width: (String) -> CGFloat) -> [TimeTick] {
        guard labels.count == ranks.count, !ranks.isEmpty, slotWidth > 0 else { return [] }
        // The finest rank worth showing: its boundaries must be, on average, a label apart.
        var chosen: [Int: TimeTick] = [:]
        var sortedIdx: [Int] = []
        let levels = (Rank.min5.rawValue...Rank.year.rawValue).reversed().compactMap(Rank.init(rawValue:))
        for level in levels {
            let candidates = ranks.indices.filter { ranks[$0] == level && $0 > 0 }
            if candidates.isEmpty { continue }
            // Too dense at this level? Stop: finer levels would only be denser.
            let spacing = CGFloat(ranks.count) / CGFloat(candidates.count + chosen.count) * slotWidth
            if spacing < minGap * 0.9 && !chosen.isEmpty { break }   // only whole tiers: a steady rhythm
            for i in candidates.reversed() {   // newest first: recent labels win a collision
                let text = labels[i]
                let w = width(text)
                let x = CGFloat(i) * slotWidth
                // Nearest chosen neighbours on each side.
                let pos = sortedIdx.firstIndex(where: { $0 > i }) ?? sortedIdx.count
                var fits = true
                if pos > 0, let left = chosen[sortedIdx[pos - 1]] {
                    let gap = x - CGFloat(left.index) * slotWidth
                    if gap < (w + width(left.text)) / 2 + minGap * 0.2 || gap < minGap { fits = false }
                }
                if fits, pos < sortedIdx.count, let right = chosen[sortedIdx[pos]] {
                    let gap = CGFloat(right.index) * slotWidth - x
                    if gap < (w + width(right.text)) / 2 + minGap * 0.2 || gap < minGap { fits = false }
                }
                if fits {
                    chosen[i] = TimeTick(index: i, rank: level, text: text)
                    sortedIdx.insert(i, at: pos)
                }
            }
        }
        return sortedIdx.compactMap { chosen[$0] }
    }

    // MARK: The day's direction

    /// The close the latest price is compared with for "today": the previous daily close on
    /// a daily chart; 24 hours back on a continuous (24/7) series; the last close of the
    /// previous session on a series with gaps (a stock).
    static func dayReference(_ candles: [Candle], timeframe: Timeframe, calendar: Calendar = .current) -> Double? {
        guard candles.count >= 2, let last = candles.last else { return nil }
        // A daily, weekly or monthly chart compares with the candle before: the tag reads the
        // day's, the week's or the month's move, as each candle does.
        if timeframe == .d1 || timeframe.isCalendarFold { return candles[candles.count - 2].c }
        let interval = candles[candles.count - 1].t - candles[candles.count - 2].t
        let hasGaps = zip(candles, candles.dropFirst()).contains { $1.t - $0.t > max(interval, 60) * 3 }
        if hasGaps {
            let start = calendar.startOfDay(for: last.date).timeIntervalSince1970
            return candles.last(where: { $0.t < start })?.c
        }
        let target = last.t - 86_400
        guard let i = ChartViewport.index(ofTime: target, in: candles), candles[i].t <= target + interval else {
            return candles.first?.o
        }
        return candles[i].c
    }
}
