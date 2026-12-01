import Foundation

/// The studies' arithmetic (lane studies, squad ios-chart). Pure functions over a candle
/// array. Every result is aligned to its input: `result[i]` belongs to `candles[i]`, and is
/// `nil` until enough candles exist to compute it. Nothing reads past the array, and no
/// result is ever NaN or infinite (flat prices and zero volume are handled explicitly).
/// A series shorter than the period yields all nil. A period below 1 yields all nil.
///
/// Definitions (also in `squad-ios-chart-2026-11-30/studies.md`):
/// - SMA(N)[i] = mean of the N closes ending at i. First value at i = N−1.
/// - EMA(N): k = 2/(N+1). Seeded with SMA(N) at i = N−1, then EMA[i] = c[i]·k + EMA[i−1]·(1−k).
/// - Volume average(N) = SMA(N) of volume.
/// - RSI(N), Wilder: change d[i] = c[i] − c[i−1] for i ≥ 1. The first average gain/loss is the
///   plain mean of d[1...N] (gains and losses apart), giving RSI at i = N. After that
///   avg = (prev·(N−1) + current)/N. RSI = 100 − 100/(1 + gain/loss); loss 0 and gain > 0 → 100;
///   both 0 (flat) → 50.
/// - VWAP, anchored to the session: typical price (h+l+c)/3 weighted by volume, summed from the
///   first candle of the session to i. Session = the UTC calendar day (crypto trades 24/7; stock
///   candles fall within one UTC day too). A session whose volume so far is 0 → nil.
///   The first session in the array is usually cut off by the window, so its VWAP starts
///   mid-session: `vwap` returns nil for candles of a session that does not start in the array
///   unless `includePartialFirstSession` is set.
/// - True range TR[0] = h−l; TR[i] = max(h−l, |h−c[i−1]|, |l−c[i−1]|).
///   ATR(N), Wilder: first value = mean of TR[1...N] at i = N (the first TR, having no previous
///   close, is skipped so every TR in the seed is a true one); then (prev·(N−1) + TR)/N.
/// - Highest high(N)[i] = max h over the N candles ending at i; lowest low likewise with l.
/// - Percent change(N)[i] = (c[i] − c[i−N]) / c[i−N] · 100; nil where c[i−N] is 0.
enum StudyMath {

    static func sma(_ values: [Double], period n: Int) -> [Double?] {
        var out = [Double?](repeating: nil, count: values.count)
        guard n >= 1, values.count >= n else { return out }
        // Each window is summed afresh (no running sum), so no drift: 180 candles × 200 is nothing.
        for i in (n - 1)..<values.count {
            out[i] = finite(values[(i - n + 1)...i].reduce(0, +) / Double(n))
        }
        return out
    }

    static func sma(_ candles: [Candle], period n: Int) -> [Double?] {
        sma(candles.map(\.c), period: n)
    }

    static func ema(_ values: [Double], period n: Int) -> [Double?] {
        var out = [Double?](repeating: nil, count: values.count)
        guard n >= 1, values.count >= n else { return out }
        let k = 2.0 / Double(n + 1)
        var prev = values[0..<n].reduce(0, +) / Double(n)
        out[n - 1] = finite(prev)
        if n < values.count {
            for i in n..<values.count {
                prev = values[i] * k + prev * (1 - k)
                out[i] = finite(prev)
            }
        }
        return out
    }

    static func ema(_ candles: [Candle], period n: Int) -> [Double?] {
        ema(candles.map(\.c), period: n)
    }

    static func volumeAverage(_ candles: [Candle], period n: Int) -> [Double?] {
        sma(candles.map(\.v), period: n)
    }

    static func rsi(_ candles: [Candle], period n: Int = 14) -> [Double?] {
        let closes = candles.map(\.c)
        var out = [Double?](repeating: nil, count: closes.count)
        // Needs N changes, so N+1 closes.
        guard n >= 1, closes.count > n else { return out }
        var gain = 0.0, loss = 0.0
        for i in 1...n {
            let d = closes[i] - closes[i - 1]
            if d > 0 { gain += d } else { loss -= d }
        }
        gain /= Double(n); loss /= Double(n)
        out[n] = rsiValue(gain: gain, loss: loss)
        if n + 1 < closes.count {
            for i in (n + 1)..<closes.count {
                let d = closes[i] - closes[i - 1]
                gain = (gain * Double(n - 1) + max(d, 0)) / Double(n)
                loss = (loss * Double(n - 1) + max(-d, 0)) / Double(n)
                out[i] = rsiValue(gain: gain, loss: loss)
            }
        }
        return out
    }

    private static func rsiValue(gain: Double, loss: Double) -> Double? {
        if loss == 0 { return gain == 0 ? 50 : 100 }
        return finite(100 - 100 / (1 + gain / loss))
    }

    /// The UTC day a candle opens in, as a day number since 1970.
    static func utcDay(_ t: Double) -> Int { Int((t / 86_400).rounded(.down)) }

    static func vwap(_ candles: [Candle], includePartialFirstSession: Bool = false) -> [Double?] {
        var out = [Double?](repeating: nil, count: candles.count)
        guard !candles.isEmpty else { return out }
        var day = utcDay(candles[0].t)
        // The first session is whole only if the candle before it would fall on the day before:
        // we cannot see that candle, so we take the session as whole when the first candle opens
        // at UTC midnight.
        var counting = includePartialFirstSession || candles[0].t.truncatingRemainder(dividingBy: 86_400) == 0
        var pv = 0.0, vol = 0.0
        for (i, c) in candles.enumerated() {
            let d = utcDay(c.t)
            if d != day { day = d; pv = 0; vol = 0; counting = true }
            let v = c.v.isFinite ? max(c.v, 0) : 0
            pv += (c.h + c.l + c.c) / 3 * v
            vol += v
            if counting, vol > 0 { out[i] = finite(pv / vol) }
        }
        return out
    }

    static func trueRange(_ candles: [Candle]) -> [Double] {
        candles.indices.map { i in
            let c = candles[i]
            guard i > 0 else { return c.h - c.l }
            let pc = candles[i - 1].c
            return max(c.h - c.l, abs(c.h - pc), abs(c.l - pc))
        }
    }

    static func atr(_ candles: [Candle], period n: Int = 14) -> [Double?] {
        var out = [Double?](repeating: nil, count: candles.count)
        guard n >= 1, candles.count > n else { return out }
        let tr = trueRange(candles)
        var prev = tr[1...n].reduce(0, +) / Double(n)
        out[n] = finite(prev)
        if n + 1 < candles.count {
            for i in (n + 1)..<candles.count {
                prev = (prev * Double(n - 1) + tr[i]) / Double(n)
                out[i] = finite(prev)
            }
        }
        return out
    }

    static func highestHigh(_ candles: [Candle], period n: Int) -> [Double?] {
        window(candles.map(\.h), n, max)
    }

    static func lowestLow(_ candles: [Candle], period n: Int) -> [Double?] {
        window(candles.map(\.l), n, min)
    }

    static func percentChange(_ candles: [Candle], period n: Int) -> [Double?] {
        var out = [Double?](repeating: nil, count: candles.count)
        guard n >= 1, candles.count > n else { return out }
        for i in n..<candles.count {
            let base = candles[i - n].c
            guard base != 0 else { continue }
            out[i] = finite((candles[i].c - base) / base * 100)
        }
        return out
    }

    private static func window(_ values: [Double], _ n: Int, _ pick: (Double, Double) -> Double) -> [Double?] {
        var out = [Double?](repeating: nil, count: values.count)
        guard n >= 1, values.count >= n else { return out }
        for i in (n - 1)..<values.count {
            out[i] = finite(values[(i - n + 1)...i].reduce(values[i], pick))
        }
        return out
    }

    private static func finite(_ x: Double) -> Double? { x.isFinite ? x : nil }
}
