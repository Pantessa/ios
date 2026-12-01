import Foundation
import Testing
@testable import Pantessa

/// Every expected value below is written out by hand from the textbook definitions
/// (arithmetic shown in the comments), never produced by the function under test.
@Suite struct StudyMathTests {

    // MARK: Fixture: eight 6-hour candles, two UTC days, one zero-volume candle.
    // D = UTC midnight of day 20000.
    static let D = 20_000.0 * 86_400
    //                       o     h     l     c     v
    static let rows: [(Double, Double, Double, Double, Double)] = [
        (10, 10.5, 9.5, 10, 100),   // 0  day 1 00:00
        (10, 11.5, 9.8, 11, 200),   // 1        06:00
        (11, 12.5, 10.9, 12, 0),    // 2        12:00 (no volume)
        (12, 12.2, 10.5, 11, 300),  // 3        18:00
        (11, 13.4, 11, 13, 100),    // 4  day 2 00:00
        (13, 14.5, 12.8, 14, 200),  // 5        06:00
        (14, 14.1, 12.5, 13, 100),  // 6        12:00
        (13, 15.6, 13, 15, 400),    // 7        18:00
    ]
    static func candles(start: Double = D) -> [Candle] {
        rows.enumerated().map { i, r in
            Candle(t: start + Double(i) * 21_600, o: r.0, h: r.1, l: r.2, c: r.3, v: r.4)
        }
    }

    func near(_ a: [Double?], _ b: [Double?], tol: Double = 1e-4, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(a.count == b.count, sourceLocation: sourceLocation)
        for (i, (x, y)) in zip(a, b).enumerated() {
            switch (x, y) {
            case (nil, nil): continue
            case let (x?, y?): #expect(abs(x - y) <= tol, "index \(i): \(x) vs \(y)", sourceLocation: sourceLocation)
            default: Issue.record("index \(i): \(String(describing: x)) vs \(String(describing: y))", sourceLocation: sourceLocation)
            }
        }
    }

    // MARK: SMA / EMA / volume average

    @Test func smaOfThree() {
        // closes 10 11 12 11 13 14 13 15
        // i2 (10+11+12)/3 = 11; i3 34/3; i4 36/3 = 12; i5 38/3; i6 40/3; i7 42/3 = 14
        near(StudyMath.sma(Self.candles(), period: 3),
             [nil, nil, 11, 34.0 / 3, 12, 38.0 / 3, 40.0 / 3, 14])
    }

    @Test func emaOfThreeSeededWithSMA() {
        // k = 2/(3+1) = 0.5. Seed at i2 = SMA = 11.
        // i3 = 11·.5 + 11·.5 = 11; i4 = 13·.5 + 11·.5 = 12; i5 = 14·.5 + 12·.5 = 13;
        // i6 = 13·.5 + 13·.5 = 13; i7 = 15·.5 + 13·.5 = 14
        near(StudyMath.ema(Self.candles(), period: 3),
             [nil, nil, 11, 11, 12, 13, 13, 14])
    }

    @Test func emaOfFiveSeed() {
        // k = 1/3. Seed i4 = (10+11+12+11+13)/5 = 11.4.
        // i5 = 14/3 + 11.4·2/3 = 4.6667 + 7.6 = 12.2667; i6 = 13/3 + 12.2667·2/3 = 4.3333 + 8.1778 = 12.5111
        let e = StudyMath.ema(Self.candles(), period: 5)
        near(Array(e.prefix(7)), [nil, nil, nil, nil, 11.4, 12.266_667, 12.511_111])
    }

    @Test func volumeAverageOfThree() {
        // volumes 100 200 0 300 100 200 100 400
        // i2 300/3 = 100; i3 500/3; i4 400/3; i5 600/3 = 200; i6 400/3; i7 700/3
        near(StudyMath.volumeAverage(Self.candles(), period: 3),
             [nil, nil, 100, 500.0 / 3, 400.0 / 3, 200, 400.0 / 3, 700.0 / 3])
    }

    // MARK: RSI (Wilder)

    @Test func rsiOfThreeByHand() {
        // changes d1..d7 = +1 +1 −1 +2 +1 −1 +2
        // seed i3: gain (1+1)/3 = 2/3, loss 1/3, RS 2 → 100 − 100/3 = 66.6667
        // i4 (+2): gain (2/3·2 + 2)/3 = 10/9, loss (1/3·2)/3 = 2/9, RS 5 → 100 − 100/6 = 83.3333
        // i5 (+1): gain 29/27, loss 4/27, RS 7.25 → 100 − 100/8.25 = 87.8788
        // i6 (−1): gain 58/81, loss 35/81 → 100 − 3500/93 = 62.3656
        // i7 (+2): gain 278/243, loss 70/243 → 100 − 7000/348 = 79.8851
        near(StudyMath.rsi(Self.candles(), period: 3),
             [nil, nil, nil, 66.666_667, 83.333_333, 87.878_788, 62.365_591, 79.885_057])
    }

    @Test func rsi14TextbookSeries() {
        // The classic Wilder example (as tabulated by StockCharts). 14 changes:
        // −.25 +.06 −.54 +.72 +.50 +.27 +.32 +.42 +.24 −.19 +.14 −.42 +.67 0
        // gains 3.34/14 = 0.238571, losses 1.40/14 = 0.1, RS 2.385714 → RSI 70.4641
        // (StockCharts rounds the averages to 0.24/0.10 and prints 70.53.)
        // next close 46.00 (−.28): gain .238571·13/14 = .221531, loss (1.3+.28)/14 = .112857 → 66.2496
        let closes = [44.34, 44.09, 44.15, 43.61, 44.33, 44.83, 45.10, 45.42, 45.84, 46.08,
                      45.89, 46.03, 45.61, 46.28, 46.28, 46.00]
        let cs = closes.enumerated().map { Candle(t: Double($0.offset) * 86_400, o: $0.element, h: $0.element, l: $0.element, c: $0.element, v: 1) }
        let r = StudyMath.rsi(cs, period: 14)
        #expect(r.prefix(14).allSatisfy { $0 == nil })
        #expect(abs(r[14]! - 70.4641) < 1e-3)
        #expect(abs(r[15]! - 66.2496) < 1e-3)
    }

    @Test func rsiExtremesAndFlat() {
        func series(_ closes: [Double]) -> [Candle] {
            closes.enumerated().map { Candle(t: Double($0.offset), o: $0.element, h: $0.element, l: $0.element, c: $0.element, v: 0) }
        }
        #expect(StudyMath.rsi(series([1, 2, 3, 4, 5]), period: 3)[3...] .allSatisfy { $0 == 100 })
        #expect(StudyMath.rsi(series([5, 4, 3, 2, 1]), period: 3)[3...] .allSatisfy { $0 == 0 })
        #expect(StudyMath.rsi(series([7, 7, 7, 7, 7]), period: 3)[3...] .allSatisfy { $0 == 50 })
    }

    // MARK: VWAP

    @Test func vwapResetsAtUTCMidnight() {
        // typical (h+l+c)/3: 10, 10.76667, 11.8, 11.23333 | 12.46667, 13.76667, 13.2, 14.53333
        // day 1: i0 1000/100 = 10; i1 (1000+2153.333)/300 = 10.51111; i2 (no volume) same;
        //        i3 (3153.333+3370)/600 = 10.87222
        // day 2: i4 12.46667; i5 (1246.667+2753.333)/300 = 13.33333; i6 (4000+1320)/400 = 13.3;
        //        i7 (5320+5813.333)/800 = 13.91667
        near(StudyMath.vwap(Self.candles()),
             [10, 10.511_111, 10.511_111, 10.872_222, 12.466_667, 13.333_333, 13.3, 13.916_667])
    }

    @Test func vwapSkipsACutOffFirstSession() {
        // Start at 03:00 UTC: day 1 (i0...i3) began before the data, so it is not shown.
        // i4 is the first candle of day 2 and the candle before it is in view, so day 2 is
        // whole from i4: its VWAP is i4's typical price, 12.46667.
        let v = StudyMath.vwap(Self.candles(start: Self.D + 3 * 3600))
        #expect(v[0...3].allSatisfy { $0 == nil })
        #expect(abs(v[4]! - 12.466_667) < 1e-4)
        // Asked for, the partial first session is computed from the first candle.
        #expect(StudyMath.vwap(Self.candles(start: Self.D + 3 * 3600), includePartialFirstSession: true)[0] == 10)
    }

    @Test func vwapZeroVolumeIsNil() {
        let flat = (0..<5).map { Candle(t: Self.D + Double($0) * 3600, o: 3, h: 3, l: 3, c: 3, v: 0) }
        #expect(StudyMath.vwap(flat).allSatisfy { $0 == nil })
        // A session that opens with no volume stays nil until volume arrives.
        var cs = Self.candles()
        cs[0] = Candle(t: cs[0].t, o: 10, h: 10.5, l: 9.5, c: 10, v: 0)
        let v = StudyMath.vwap(cs)
        #expect(v[0] == nil)
        // i1 alone: 10.76667
        #expect(abs(v[1]! - 10.766_667) < 1e-4)
    }

    // MARK: ATR, extremes, percent change

    @Test func trueRangeByHand() {
        // i0 h−l = 1.0; i1 max(1.7, |11.5−10|, |9.8−10|) = 1.7; i2 max(1.6, 1.5, .1) = 1.6;
        // i3 max(1.7, .2, 1.5) = 1.7; i4 max(2.4, 2.4, 0) = 2.4; i5 1.7; i6 max(1.6, .1, 1.5) = 1.6; i7 2.6
        let tr = StudyMath.trueRange(Self.candles())
        near(tr.map { Optional($0) }, [1.0, 1.7, 1.6, 1.7, 2.4, 1.7, 1.6, 2.6])
    }

    @Test func atrOfThreeWilder() {
        // seed i3 = (1.7+1.6+1.7)/3 = 1.666667 (the first TR, with no previous close, is skipped)
        // i4 (1.666667·2 + 2.4)/3 = 1.911111; i5 (·2 + 1.7)/3 = 1.840741;
        // i6 (·2 + 1.6)/3 = 1.760494; i7 (·2 + 2.6)/3 = 2.040329
        near(StudyMath.atr(Self.candles(), period: 3),
             [nil, nil, nil, 1.666_667, 1.911_111, 1.840_741, 1.760_494, 2.040_329])
    }

    @Test func highestHighLowestLow() {
        near(StudyMath.highestHigh(Self.candles(), period: 3), [nil, nil, 12.5, 12.5, 13.4, 14.5, 14.5, 15.6])
        near(StudyMath.lowestLow(Self.candles(), period: 3), [nil, nil, 9.5, 9.8, 10.5, 10.5, 11, 12.5])
    }

    @Test func percentChangeOverThree() {
        // i3 (11−10)/10 = 10%; i4 (13−11)/11 = 18.1818; i5 (14−12)/12 = 16.6667;
        // i6 (13−11)/11 = 18.1818; i7 (15−13)/13 = 15.3846
        near(StudyMath.percentChange(Self.candles(), period: 3),
             [nil, nil, nil, 10, 18.181_818, 16.666_667, 18.181_818, 15.384_615])
        let zero = [0.0, 1, 2].enumerated().map { Candle(t: Double($0.offset), o: $0.element, h: $0.element, l: $0.element, c: $0.element, v: 0) }
        #expect(StudyMath.percentChange(zero, period: 1)[1] == nil) // base 0: no percentage
        #expect(StudyMath.percentChange(zero, period: 1)[2] == 100)
    }

    // MARK: Edges: short series, bad periods, flat data, never NaN

    @Test func shortSeriesIsAllNil() {
        let cs = Array(Self.candles().prefix(4))
        #expect(StudyMath.sma(cs, period: 5) == [nil, nil, nil, nil])
        #expect(StudyMath.ema(cs, period: 5) == [nil, nil, nil, nil])
        #expect(StudyMath.volumeAverage(cs, period: 20) == [nil, nil, nil, nil])
        #expect(StudyMath.rsi(cs, period: 4) == [nil, nil, nil, nil]) // needs 5 closes
        #expect(StudyMath.atr(cs, period: 4) == [nil, nil, nil, nil])
        #expect(StudyMath.highestHigh(cs, period: 5) == [nil, nil, nil, nil])
        #expect(StudyMath.percentChange(cs, period: 4) == [nil, nil, nil, nil])
        #expect(StudyMath.sma(cs, period: 0) == [nil, nil, nil, nil])
        #expect(StudyMath.rsi([], period: 14).isEmpty)
        #expect(StudyMath.vwap([]).isEmpty)
        #expect(StudyMath.trueRange([]).isEmpty)
    }

    @Test func exactPeriodGivesOneValue() {
        let cs = Array(Self.candles().prefix(3))
        #expect(StudyMath.sma(cs, period: 3) == [nil, nil, 11])
        #expect(StudyMath.ema(cs, period: 3) == [nil, nil, 11])
    }

    @Test func flatZeroVolumeNeverNaN() {
        let flat = (0..<300).map { Candle(t: Self.D + Double($0) * 3600, o: 5, h: 5, l: 5, c: 5, v: 0) }
        let all: [[Double?]] = [
            StudyMath.sma(flat, period: 200), StudyMath.ema(flat, period: 50),
            StudyMath.volumeAverage(flat, period: 20), StudyMath.rsi(flat),
            StudyMath.vwap(flat), StudyMath.atr(flat), StudyMath.highestHigh(flat, period: 14),
            StudyMath.lowestLow(flat, period: 14), StudyMath.percentChange(flat, period: 24),
        ]
        for series in all {
            #expect(series.count == 300)
            #expect(series.allSatisfy { $0.map(\.isFinite) ?? true })
        }
        #expect(StudyMath.sma(flat, period: 200)[299] == 5)
        #expect(StudyMath.rsi(flat)[14] == 50)
        #expect(StudyMath.atr(flat)[14] == 0)
        #expect(StudyMath.percentChange(flat, period: 24)[24] == 0)
    }
}
