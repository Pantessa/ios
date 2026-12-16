import Foundation
import Testing
@testable import Pantessa

// Week and month candles (2026-12-16): folded on the phone from daily ones (`CandleFold`).

/// Midnight UTC on that day, in unix seconds.
private func day(_ y: Int, _ m: Int, _ d: Int) -> Double {
    CandleFold.utc.date(from: DateComponents(year: y, month: m, day: d))!.timeIntervalSince1970
}

/// One daily candle per day from `from`, `n` of them; close = 100 + i.
private func days(_ n: Int, from t0: Double) -> [Candle] {
    (0..<n).map { i in
        let c = 100 + Double(i)
        return Candle(t: t0 + Double(i) * 86_400, o: c - 0.5, h: c + 1, l: c - 1, c: c, v: 1)
    }
}

struct ChartWeekMonthTests {
    @Test func aWeekOpensOnMondayAndAMonthOnTheFirst() {
        // 2026-12-16 is a Wednesday.
        #expect(CandleFold.start(of: day(2026, 12, 16) + 3600, .w1) == day(2026, 12, 14))
        #expect(CandleFold.start(of: day(2026, 12, 14), .w1) == day(2026, 12, 14))
        #expect(CandleFold.start(of: day(2026, 12, 13) + 86_000, .w1) == day(2026, 12, 7))
        #expect(CandleFold.start(of: day(2026, 12, 31) + 86_000, .mo1) == day(2026, 12, 1))
    }

    @Test func aMonthEndsOnTheNextFirst() {
        #expect(Timeframe.mo1.end(ofCandleAt: day(2026, 2, 1)) == day(2026, 3, 1))
        #expect(Timeframe.mo1.end(ofCandleAt: day(2026, 12, 1)) == day(2027, 1, 1))
        #expect(Timeframe.w1.end(ofCandleAt: day(2026, 12, 14)) == day(2026, 12, 21))
        #expect(Timeframe.d1.end(ofCandleAt: day(2026, 12, 14)) == day(2026, 12, 15))
    }

    @Test func daysFoldIntoWholeWeeks() {
        // Monday 2026-11-30 to Sunday 2026-12-13: two whole weeks.
        let weeks = CandleFold.fold(days(14, from: day(2026, 11, 30)), into: .w1)
        #expect(weeks.map(\.t) == [day(2026, 11, 30), day(2026, 12, 7)])
        let first = weeks[0]
        #expect(first.o == 99.5)
        #expect(first.c == 106)
        #expect(first.h == 107)
        #expect(first.l == 99)
        #expect(first.v == 7)
    }

    @Test func theOldestWeekIsDroppedWhenItsFirstDaysWereNotRead() {
        // Starts on a Wednesday: that week is a stub, so it goes; the next page reads it whole.
        let weeks = CandleFold.fold(days(12, from: day(2026, 12, 2)), into: .w1)
        #expect(weeks.map(\.t) == [day(2026, 12, 7)])
        // ... unless the feed holds nothing older.
        let all = CandleFold.fold(days(12, from: day(2026, 12, 2)), into: .w1, keepOldest: true)
        #expect(all.map(\.t) == [day(2026, 11, 30), day(2026, 12, 7)])
        // ... or it is the only one.
        #expect(CandleFold.fold(days(3, from: day(2026, 12, 9)), into: .w1).count == 1)
    }

    @Test func daysFoldIntoMonths() {
        let months = CandleFold.fold(days(90, from: day(2026, 9, 1)), into: .mo1)
        #expect(months.map(\.t) == [day(2026, 9, 1), day(2026, 10, 1), day(2026, 11, 1)])
        #expect(months[0].c == 129)   // 30 days of September: the 30th closes at 100 + 29
        #expect(months[1].o == 129.5)
    }

    @Test func aStockDayOpeningMidMorningFallsInItsOwnWeek() {
        // A trading day stamped 14:30 UTC on Monday is Monday's.
        let monday = Candle(t: day(2026, 12, 14) + 52_200, o: 1, h: 2, l: 0.5, c: 1.5, v: 1)
        #expect(CandleFold.fold([monday], into: .w1).map(\.t) == [day(2026, 12, 14)])
    }

    @Test func aWindowKeepsWhetherItsWarmupCame() {
        let warm = days(200, from: day(2026, 1, 5))
        let win = days(180, from: day(2026, 7, 24))
        var r = CandlesResponse(symbol: "ETH", label: nil, source: "coinbase", feed: "coinbase", tf: "1d",
                                candles: win, last: nil, changePct24h: nil, error: nil)
        r.warmup = warm
        let folded = CandleFold.window(r, as: .w1)
        #expect(folded.warmup == [])
        #expect(folded.candles.first?.t == day(2026, 1, 5))   // a Monday: kept
        #expect(folded.candles.count > 50)
        r.warmup = nil
        #expect(CandleFold.window(r, as: .w1).warmup == nil)
        // A frame the route serves is passed through as it came.
        #expect(CandleFold.window(r, as: .d1).candles == win)
    }

    @Test func anOlderPageKeepsItsOldestWeekOnlyWhenTheFeedIsDone() {
        let page = OlderCandlesResponse(source: "coinbase", feed: "coinbase", older: days(10, from: day(2026, 12, 3)), exhausted: false)
        #expect(CandleFold.older(page, as: .w1).older.map(\.t) == [day(2026, 12, 7)])
        let last = OlderCandlesResponse(source: "coinbase", feed: "coinbase", older: days(10, from: day(2026, 12, 3)), exhausted: true)
        #expect(CandleFold.older(last, as: .w1).older.count == 2)
    }

    @Test func aTradeOnTheFirstOpensTheNextMonth() {
        let nov = Candle(t: day(2026, 11, 1), o: 1, h: 2, l: 1, c: 2, v: 1)
        // Late on 30 November: still November.
        let late = LiveTick(price: 3, time: Date(timeIntervalSince1970: day(2026, 11, 30) + 80_000))
        #expect(LiveCandle.fold(late, into: [nov], timeframe: .mo1)?.last?.c == 3)
        #expect(LiveCandle.fold(late, into: [nov], timeframe: .mo1)?.count == 1)
        // 1 December: a December candle, opening on the 1st.
        let dec = LiveTick(price: 4, time: Date(timeIntervalSince1970: day(2026, 12, 1) + 60))
        let out = LiveCandle.fold(dec, into: [nov], timeframe: .mo1)
        #expect(out?.map(\.t) == [day(2026, 11, 1), day(2026, 12, 1)])
    }

    @Test func aCallOnTheThirtyFirstSitsInItsMonth() {
        let candles = [day(2026, 10, 1), day(2026, 11, 1)].map { Candle(t: $0, o: 1, h: 1, l: 1, c: 1, v: 1) }
        // 31 October is past a 30-day "month" from 1 October, but still October.
        let spot = CallPlacement.candleIndex(postedAtMs: (day(2026, 10, 31) + 3600) * 1000, candles: candles, timeframe: .mo1)
        #expect(spot?.index == 0)
        #expect(spot?.closed == false)
    }

    @Test func weekAndMonthAreReadAsDays() {
        #expect(Timeframe.w1.served == .d1)
        #expect(Timeframe.mo1.served == .d1)
        #expect(Timeframe.h4.served == .h4)
        #expect(Timeframe.mo1.label != Timeframe.m1.label.uppercased())
    }
}
