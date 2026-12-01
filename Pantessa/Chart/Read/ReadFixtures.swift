#if DEBUG
import Foundation

/// Named edge cases for THE READ (`-readFixture <name>` and the unit tests). Made-up candles,
/// built by rule, so each case shows exactly one thing.
enum ReadFixtures {
    struct Case {
        let name: String
        let symbol: String
        let timeframe: Timeframe
        let candles: [Candle]
        let quote: ReadQuote?
        let now: Date
        var input: ReadInput { ReadInput(symbol: symbol, timeframe: timeframe, candles: candles, quote: quote, now: now) }
    }

    /// A fixed "now": Monday 30 Nov 2026, 15:00 UTC.
    static let now = Date(timeIntervalSince1970: 1_796_050_800)

    static let names = ["flat", "giant", "closed", "novolume", "five", "run", "quiet", "athigh", "gap", "subcent"]

    static func named(_ name: String) -> Case? {
        switch name.lowercased() {
        case "flat":
            return Case(name: name, symbol: "USDC", timeframe: .h1,
                        candles: series(count: 180, tf: .h1, start: 1.0, step: { _ in 0 }, wiggle: 0), quote: ReadQuote(last: 1.0, chgPct: 0, session: "24/7"), now: now)
        case "giant":
            return Case(name: name, symbol: "ETH", timeframe: .h1,
                        candles: series(count: 180, tf: .h1, start: 1600, step: { $0 == 170 ? 0.06 : wave($0) * 0.002 }), quote: ReadQuote(last: 1700, chgPct: 5.12, session: "24/7"), now: now)
        case "closed":
            return Case(name: name, symbol: "AAPL", timeframe: .d1,
                        candles: series(count: 180, tf: .d1, start: 300, step: { wave($0) * 0.008 + 0.0005 }, endingBefore: now.addingTimeInterval(-2 * 86_400)),
                        quote: ReadQuote(last: 355.2, chgPct: 0.41, session: "closed"), now: now)
        case "novolume":
            return Case(name: name, symbol: "GOLD", timeframe: .h4,
                        candles: series(count: 180, tf: .h4, start: 2400, step: { wave($0) * 0.004 }, volume: 0), quote: ReadQuote(last: 2412, chgPct: -0.3, session: "24/7"), now: now)
        case "five":
            return Case(name: name, symbol: "SKY", timeframe: .h1,
                        candles: series(count: 5, tf: .h1, start: 0.07, step: { wave($0) * 0.01 }), quote: ReadQuote(last: 0.0702, chgPct: 1.7, session: "24/7"), now: now)
        case "run":
            return Case(name: name, symbol: "SOL", timeframe: .h1,
                        candles: series(count: 180, tf: .h1, start: 70, step: { $0 >= 170 ? 0.003 : wave($0) * 0.004 }), quote: nil, now: now)
        case "quiet":
            return Case(name: name, symbol: "BTC", timeframe: .h1,
                        candles: series(count: 180, tf: .h1, start: 58_000, step: { $0 >= 156 ? wave($0) * 0.0004 : wave($0) * 0.006 }, wiggle: { $0 >= 156 ? 0.0002 : 0.004 }),
                        quote: ReadQuote(last: 58_010, chgPct: 0.08, session: "24/7"), now: now)
        case "athigh":
            return Case(name: name, symbol: "HYPE", timeframe: .h4,
                        candles: series(count: 180, tf: .h4, start: 40, step: { $0 >= 176 ? 0.01 : wave($0) * 0.01 + 0.002 },
                                        wiggle: { $0 >= 176 ? 0 : 0.003 }), quote: nil, now: now)
        case "gap":
            var c = series(count: 120, tf: .d1, start: 140, step: { wave($0) * 0.01 }, endingBefore: now)
            let prev = c[c.count - 2].c
            let last = c[c.count - 1]
            c[c.count - 1] = Candle(t: last.t, o: prev * 1.04, h: prev * 1.06, l: prev * 1.03, c: prev * 1.05, v: last.v)
            return Case(name: name, symbol: "NVDA", timeframe: .d1, candles: c, quote: ReadQuote(last: prev * 1.05, chgPct: 5.0, session: "open"), now: now)
        case "subcent":
            return Case(name: name, symbol: "PEPE", timeframe: .h1,
                        candles: series(count: 180, tf: .h1, start: 0.0000035, step: { wave($0) * 0.006 - 0.0004 }), quote: ReadQuote(last: 0.0000031, chgPct: -1.99, session: "24/7"), now: now)
        default:
            return nil
        }
    }

    /// A deterministic up-and-down pattern in -1...1.
    static func wave(_ i: Int) -> Double {
        sin(Double(i) * 1.7) * 0.6 + sin(Double(i) * 0.37) * 0.4
    }

    /// Candles ending just before `endingBefore`, each moving by `step(i)` (a fraction).
    static func series(count: Int, tf: Timeframe, start: Double, step: (Int) -> Double,
                       wiggle: (Int) -> Double = { _ in 0.003 }, volume: Double = 1000,
                       endingBefore end: Date = now) -> [Candle] {
        var out: [Candle] = []
        var price = start
        let t0 = (end.timeIntervalSince1970 / tf.seconds).rounded(.down) * tf.seconds - Double(count - 1) * tf.seconds
        for i in 0..<count {
            let o = price
            let c = max(o * (1 + step(i)), .leastNonzeroMagnitude)
            let w = wiggle(i)
            let v = volume == 0 ? 0 : volume * (1 + 0.3 * abs(wave(i * 3)))
            out.append(Candle(t: t0 + Double(i) * tf.seconds, o: o, h: max(o, c) * (1 + w), l: min(o, c) * (1 - w), c: c, v: v))
            price = c
        }
        return out
    }

    static func series(count: Int, tf: Timeframe, start: Double, step: (Int) -> Double, wiggle: Double,
                       volume: Double = 1000) -> [Candle] {
        series(count: count, tf: tf, start: start, step: step, wiggle: { _ in wiggle }, volume: volume)
    }
}
#endif
