import Foundation
import Testing
@testable import Pantessa

// Live price on a chart and Coinbase's decimals (2026-12-08): the price step table, the
// formatter with a symbol, the two venues' wire shapes, a trade folded into a candle, and
// what the chart store does with a trade and with a poll that lands while trades stream.

private func quote(last: Double, chg: Double, feed: String = "coinbase") throws -> Quote {
    let reference = last - chg
    let json = #"{"last":\#(last),"chg":\#(chg),"chgPct":\#(chg / reference * 100),"asOf":1796735000000,"feed":"\#(feed)","session":"24/7","chartable":true}"#
    return try JSONDecoder().decode(Quote.self, from: Data(json.utf8))
}

@Suite struct PriceTicksTests {
    @Test func aStepIsReadAsItsDecimals() {
        #expect(PriceTicks.decimals(ofIncrement: "0.0001") == 4)
        #expect(PriceTicks.decimals(ofIncrement: "0.01") == 2)
        #expect(PriceTicks.decimals(ofIncrement: "0.00000001") == 8)
        #expect(PriceTicks.decimals(ofIncrement: "1") == 0)
        #expect(PriceTicks.decimals(ofIncrement: " 0.001 ") == 3)
    }

    @Test func anythingElseIsNotAStep() {
        for junk in ["", "0", "0.", "0.05", "0.0025", "10", "abc", "1e-4", "0.00000000001", "-0.01"] {
            #expect(PriceTicks.decimals(ofIncrement: junk) == nil, "\(junk)")
        }
    }

    @Test func coinbaseMarketsHaveTheirOwnStep() {
        #expect(PriceTicks.decimals(for: "UNI") == 4)
        #expect(PriceTicks.decimals(for: "uni") == 4)
        #expect(PriceTicks.decimals(for: "BTC") == 2)
        #expect(PriceTicks.decimals(for: "DOGE") == 5)
        #expect(PriceTicks.decimals(for: "PEPE") == 8)
        // A wrapped form charts as its underlying.
        #expect(PriceTicks.decimals(for: "WETH") == 2)
        #expect(PriceTicks.decimals(for: "cbBTC") == 2)
    }

    @Test func aMarketCoinbaseDoesNotListHasNone() {
        #expect(PriceTicks.decimals(for: "HYPE") == nil)
        #expect(PriceTicks.decimals(for: "AAPL") == nil)
        #expect(PriceTicks.decimals(for: "") == nil)
        #expect(PriceTicks.decimals(for: nil) == nil)
    }

    @Test func theProductAddressTakesOnlyAPlainSymbol() {
        #expect(PriceTicks.productURL("uni")?.absoluteString == "https://api.exchange.coinbase.com/products/UNI-USD")
        #expect(PriceTicks.productURL("WETH")?.absoluteString == "https://api.exchange.coinbase.com/products/ETH-USD")
        #expect(PriceTicks.productURL("UNI/../x") == nil)
        #expect(PriceTicks.productURL("xyz:GOLD") == nil)
        #expect(PriceTicks.productURL("") == nil)
    }
}

/// These change what the phone has learned, so they run one at a time and put it back.
@Suite(.serialized) struct PriceTicksLearningTests {
    @Test func aStepReadFromTheVenueWins() {
        PriceTicks.reset()
        defer { PriceTicks.reset() }
        #expect(PriceTicks.decimals(for: "LINK") == 3)
        PriceTicks.learn(2, for: "LINK")
        #expect(PriceTicks.decimals(for: "LINK") == 2)
        // A market the table does not have yet.
        PriceTicks.learn(6, for: "qatest1")
        #expect(PriceTicks.decimals(for: "QATEST1") == 6)
        #expect(Format.price(0.25, symbol: "QATEST1") == "$0.250000")
        // Nonsense is not taken.
        PriceTicks.learn(40, for: "LINK")
        PriceTicks.learn(-1, for: "LINK")
        #expect(PriceTicks.decimals(for: "LINK") == 2)
    }
}

@Suite struct SymbolPriceFormatTests {
    @Test func aCoinbaseMarketReadsAtItsStep() {
        // The screenshot Nate sent: Coinbase shows UNI at four decimals.
        #expect(Format.price(3.9767, symbol: "UNI") == "$3.9767")
        #expect(Format.price(3.98, symbol: "UNI") == "$3.9800")
        #expect(Format.price(93_412.5, symbol: "BTC") == "$93,412.50")
        #expect(Format.price(0.142531, symbol: "DOGE") == "$0.14253")
        #expect(Format.price(14.2, symbol: "LINK") == "$14.200")
        #expect(Format.price(0.00000412, symbol: "PEPE") == "$0.00000412")
    }

    @Test func anyOtherMarketKeepsTheSizeRule() {
        #expect(Format.price(59.341, symbol: "HYPE") == Format.price(59.341))
        #expect(Format.price(182.34, symbol: "AAPL") == "$182.34")
        #expect(Format.price(0.9546, symbol: nil) == "$0.9546")
        #expect(Format.price(.nan, symbol: "UNI") == "–")
    }

    @Test func theDollarChangeTakesTheSameStep() {
        #expect(Format.signedPrice(0.0593, beside: 3.9767, symbol: "UNI") == "+$0.0593")
        #expect(Format.signedPrice(-0.0593, beside: 3.9767, symbol: "UNI") == "−$0.0593")
        #expect(Format.signedPrice(0.00004, beside: 3.9767, symbol: "UNI") == "$0.0000")
        // No symbol: as before.
        #expect(Format.signedPrice(-0.3593, beside: 4.95) == "−$0.36")
        #expect(Format.signedPrice(0.02, beside: 182.34, symbol: "AAPL") == "+$0.02")
    }

    @Test func theTagOnTheAxisReadsTheSameAsTheHeader() {
        #expect(ChartAxis.tagLabel(3.9767, step: 0.02, decimals: 4) == "3.9767")
        #expect(ChartAxis.tagLabel(93_412.55, step: 250, decimals: 2) == "93,412.55")
        #expect(ChartAxis.tagLabel(14.2, step: 0.5, decimals: 3) == "14.200")
        // A price under a tenth of a cent keeps the counted zeros.
        #expect(ChartAxis.tagLabel(0.00000412, step: 0.0000005, decimals: 8) == "0.0₅412")
        // No step known: as before.
        #expect(ChartAxis.tagLabel(1624.08, step: 250) == "1,624.08")
        #expect(ChartAxis.tagLabel(1624.08, step: 250, decimals: nil) == "1,624.08")
    }

    @MainActor @Test func theAxisIsWideEnoughForTheLongerTag() {
        let candles = (0..<20).map { i in
            Candle(t: 1_790_000_000 + Double(i) * 3600, o: 3.95, h: 4.01 + Double(i) * 0.001, l: 3.9, c: 3.98, v: 1)
        }
        #expect(ChartEngine.axisChars(candles, decimals: 4) == 6)   // "4.0290"
        #expect(ChartEngine.axisChars(candles, decimals: 4) >= ChartEngine.axisChars(candles))
    }
}

@Suite struct LiveVenueTests {
    @Test func theQuoteFeedNamesTheVenue() {
        #expect(LiveVenue.of(feed: "coinbase", symbol: "uni") == .coinbase(product: "UNI-USD"))
        #expect(LiveVenue.of(feed: "coinbase", symbol: "WETH") == .coinbase(product: "ETH-USD"))
        #expect(LiveVenue.of(feed: "hyperliquid", symbol: "HYPE") == .hyperliquid(coin: "HYPE"))
        #expect(LiveVenue.of(feed: "Coinbase", symbol: "BTC") == .coinbase(product: "BTC-USD"))
    }

    @Test func aStockAnIndexOrJunkHasNoStream() {
        #expect(LiveVenue.of(feed: "robinhood", symbol: "AAPL") == nil)
        #expect(LiveVenue.of(feed: "index", symbol: "US10Y") == nil)
        #expect(LiveVenue.of(feed: "yahoo", symbol: "AAPL") == nil)
        #expect(LiveVenue.of(feed: "", symbol: "ETH") == nil)
        #expect(LiveVenue.of(feed: nil, symbol: "ETH") == nil)
        #expect(LiveVenue.of(feed: "coinbase", symbol: "") == nil)
        #expect(LiveVenue.of(feed: "coinbase", symbol: #"ETH","x":"y"#) == nil)
    }

    @Test func theSubscriptionNamesOnlyTheMarket() throws {
        let coinbase = try #require(LiveVenue.coinbase(product: "UNI-USD").subscribe.first)
        #expect(coinbase == #"{"channels":["ticker","heartbeat"],"product_ids":["UNI-USD"],"type":"subscribe"}"#)
        let hl = try #require(LiveVenue.hyperliquid(coin: "HYPE").subscribe.first)
        #expect(hl == #"{"method":"subscribe","subscription":{"coin":"HYPE","type":"trades"}}"#)
        #expect(LiveVenue.hyperliquid(coin: "HYPE").ping?.message == #"{"method":"ping"}"#)
        #expect(LiveVenue.coinbase(product: "UNI-USD").url.scheme == "wss")
        #expect(LiveVenue.hyperliquid(coin: "HYPE").url.scheme == "wss")
    }
}

@Suite struct LiveFeedParseTests {
    private let uni = LiveVenue.coinbase(product: "UNI-USD")
    private let hype = LiveVenue.hyperliquid(coin: "HYPE")

    /// The shapes below were read off both sockets on 2026-12-08.
    @Test func aCoinbaseTradeIsATick() throws {
        let text = #"{"type":"ticker","sequence":14402803906,"product_id":"UNI-USD","price":"3.9766","open_24h":"3.8935","best_bid":"3.9752","best_ask":"3.9766","side":"buy","time":"2026-12-08T13:08:03.492079Z","trade_id":81470280,"last_size":"4.91052"}"#
        guard case .ticks(let ticks) = LiveFeed.parse(text, venue: uni) else { Issue.record("not ticks"); return }
        #expect(ticks.count == 1)
        #expect(ticks[0].price == 3.9766)
        let whole = try #require(Format.parseDate("2026-12-08T13:08:03Z"))
        #expect(abs(ticks[0].time.timeIntervalSince(whole) - 0.492079) < 0.001)
    }

    @Test func coinbaseMessagesThatAreNotThisMarketsTrade() {
        let heartbeat = #"{"type":"heartbeat","last_trade_id":81470280,"product_id":"UNI-USD","sequence":14402805505,"time":"2026-12-08T13:08:18.000000Z"}"#
        let ack = #"{"type":"subscriptions","channels":[{"name":"ticker","product_ids":["UNI-USD"],"account_ids":null}]}"#
        let other = #"{"type":"ticker","product_id":"ETH-USD","price":"3000.10","time":"2026-12-08T13:08:03.492079Z"}"#
        let noPrice = #"{"type":"ticker","product_id":"UNI-USD","time":"2026-12-08T13:08:03.492079Z"}"#
        let zero = #"{"type":"ticker","product_id":"UNI-USD","price":"0"}"#
        for text in [heartbeat, ack, other, noPrice, zero, "", "not json", "[1,2]"] {
            #expect(LiveFeed.parse(text, venue: uni) == .other, "\(text)")
        }
    }

    @Test func coinbaseSayingNoIsARefusal() {
        let text = #"{"type":"error","message":"Failed to subscribe","reason":"NOPE-USD is not a valid product"}"#
        #expect(LiveFeed.parse(text, venue: .coinbase(product: "NOPE-USD")) == .refused("Failed to subscribe: NOPE-USD is not a valid product"))
    }

    @Test func hyperliquidTradesAreTicksOldestFirst() {
        let text = #"{"channel":"trades","data":[{"coin":"HYPE","side":"A","px":"59.341","sz":"0.19","time":1796735292045,"tid":1},{"coin":"HYPE","side":"B","px":"59.321","sz":"24.03","time":1796735292040,"tid":2},{"coin":"ETH","side":"B","px":"3000","sz":"1","time":1796735292050,"tid":3}]}"#
        guard case .ticks(let ticks) = LiveFeed.parse(text, venue: hype) else { Issue.record("not ticks"); return }
        #expect(ticks.map(\.price) == [59.321, 59.341])
        #expect(ticks.last?.time == Date(timeIntervalSince1970: 1_796_735_292.045))
    }

    @Test func hyperliquidMessagesThatAreNotThisMarketsTrade() {
        let ack = #"{"channel":"subscriptionResponse","data":{"method":"subscribe","subscription":{"type":"trades","coin":"HYPE"}}}"#
        let pong = #"{"channel":"pong"}"#
        let other = #"{"channel":"trades","data":[{"coin":"ETH","px":"3000","time":1796735292050}]}"#
        let bad = #"{"channel":"trades","data":[{"coin":"HYPE","px":"-1","time":1796735292050},{"coin":"HYPE","px":"NaN"}]}"#
        for text in [ack, pong, other, bad] {
            #expect(LiveFeed.parse(text, venue: hype) == .other, "\(text)")
        }
        #expect(LiveFeed.parse(#"{"channel":"error","data":"Invalid subscription"}"#, venue: hype) == .refused("Invalid subscription"))
    }

    @Test func aVenueTimeIsReadToTheMicrosecond() throws {
        let base = try #require(Format.parseDate("2026-12-08T13:08:03Z"))
        #expect(LiveFeed.venueTime("2026-12-08T13:08:03Z") == base)
        let micro = try #require(LiveFeed.venueTime("2026-12-08T13:08:03.492079Z"))
        #expect(abs(micro.timeIntervalSince(base) - 0.492079) < 0.0001)
        #expect(LiveFeed.venueTime("yesterday") == nil)
    }
}

@Suite struct LiveCandleTests {
    private let t0: Double = 1_796_734_800   // on a minute and an hour boundary
    private func series() -> [Candle] {
        [Candle(t: t0 - 60, o: 3.95, h: 3.97, l: 3.94, c: 3.96, v: 5),
         Candle(t: t0, o: 3.96, h: 3.98, l: 3.95, c: 3.97, v: 7)]
    }
    private func tick(_ price: Double, after seconds: Double) -> LiveTick {
        LiveTick(price: price, time: Date(timeIntervalSince1970: t0 + seconds))
    }

    @Test func aTradeInsideTheNewestCandleMovesItsClose() throws {
        let out = try #require(LiveCandle.fold(tick(3.975, after: 20), into: series(), timeframe: .m1))
        #expect(out.count == 2)
        #expect(out[1] == Candle(t: t0, o: 3.96, h: 3.98, l: 3.95, c: 3.975, v: 7))
        #expect(out[0] == series()[0])
    }

    @Test func aNewHighOrLowStretchesTheCandle() throws {
        let up = try #require(LiveCandle.fold(tick(3.99, after: 20), into: series(), timeframe: .m1))
        #expect(up[1].h == 3.99 && up[1].l == 3.95 && up[1].c == 3.99)
        let down = try #require(LiveCandle.fold(tick(3.93, after: 59.9), into: series(), timeframe: .m1))
        #expect(down[1].l == 3.93 && down[1].h == 3.98 && down[1].c == 3.93)
    }

    @Test func theSamePriceChangesNothing() {
        #expect(LiveCandle.fold(tick(3.97, after: 10), into: series(), timeframe: .m1) == nil)
    }

    @Test func aTradeInTheNextCandleOpensIt() throws {
        let out = try #require(LiveCandle.fold(tick(3.981, after: 61), into: series(), timeframe: .m1))
        #expect(out.count == 3)
        #expect(out[2] == Candle(t: t0 + 60, o: 3.981, h: 3.981, l: 3.981, c: 3.981, v: 0))
        #expect(out[1] == series()[1])
        // On the hour chart the same trade is still inside the newest candle.
        #expect(LiveCandle.fold(tick(3.981, after: 61), into: series(), timeframe: .h1)?.count == 2)
    }

    @Test func anOlderTradeAGapOrJunkIsLeftForThePoll() {
        #expect(LiveCandle.fold(tick(3.9, after: -1), into: series(), timeframe: .m1) == nil)
        #expect(LiveCandle.fold(tick(3.9, after: 120), into: series(), timeframe: .m1) == nil)
        #expect(LiveCandle.fold(tick(3.9, after: 5), into: [], timeframe: .m1) == nil)
        #expect(LiveCandle.fold(tick(0, after: 5), into: series(), timeframe: .m1) == nil)
        #expect(LiveCandle.fold(tick(.nan, after: 5), into: series(), timeframe: .m1) == nil)
    }
}

@Suite struct LiveQuoteTests {
    @Test func aNewerPriceKeepsTheDaysReference() throws {
        // Last 4.00, up 0.10 on the day: the day is measured from 3.90.
        let polled = try quote(last: 4.0, chg: 0.1)
        let live = polled.with(last: 4.1, at: Date(timeIntervalSince1970: 1_796_735_100))
        #expect(live.last == 4.1)
        #expect(abs(live.chg - 0.2) < 1e-9)
        #expect(abs(live.chgPct - 0.2 / 3.9 * 100) < 1e-9)
        #expect(live.asOf == 1_796_735_100_000)
        #expect(live.feed == "coinbase" && live.session == "24/7" && live.chartable)
        // Through the reference: the sign flips with it.
        let under = polled.with(last: 3.8, at: Date(timeIntervalSince1970: 1_796_735_100))
        #expect(under.chg < 0 && under.chgPct < 0)
    }

    @Test func junkChangesNothingAndTimeNeverGoesBack() throws {
        let polled = try quote(last: 4.0, chg: 0.1)
        #expect(polled.with(last: .nan, at: Date()) == polled)
        #expect(polled.with(last: 0, at: Date()) == polled)
        #expect(polled.with(last: 4.1, at: Date(timeIntervalSince1970: 1000)).asOf == polled.asOf)
    }
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var up = false
    func raise() { lock.withLock { up = true } }
    var isUp: Bool { lock.withLock { up } }
}

/// One scripted window of candles; quotes go to a closed local port.
private final class OneWindow: CandleHistorySource, @unchecked Sendable {
    private let lock = NSLock()
    private var response: CandlesResponse
    init(_ response: CandlesResponse) { self.response = response }
    func set(_ next: CandlesResponse) { lock.withLock { response = next } }
    func window(symbol: String, timeframe: Timeframe, warmup: Bool) async throws -> CandlesResponse { lock.withLock { response } }
    func older(symbol: String, timeframe: Timeframe, before: Int) async throws -> OlderCandlesResponse {
        OlderCandlesResponse(source: "coinbase", feed: "coinbase", older: [], exhausted: true)
    }
}

@MainActor
@Suite struct LiveStoreTests {
    private let t0: Double = 1_796_734_800
    private let uni = LiveVenue.coinbase(product: "UNI-USD")

    private func candles() -> [Candle] {
        (0..<30).map { i in
            Candle(t: t0 - Double(29 - i) * 60, o: 3.96, h: 3.98, l: 3.95, c: 3.97, v: 5)
        }
    }

    private func window(_ candles: [Candle], feed: String = "coinbase") -> CandlesResponse {
        CandlesResponse(symbol: "UNI", label: "UNI / USD", source: feed, feed: feed, tf: "1m",
                        candles: candles, last: candles.last?.c, changePct24h: nil, error: nil)
    }

    private func store(_ source: OneWindow, quote: Quote?, live: LiveSource? = nil) -> ChartStore {
        ChartStore(symbol: "UNI", quote: quote, api: APIClient(base: URL(string: "http://127.0.0.1:9")!), history: source, live: live)
    }

    private func tick(_ price: Double, after seconds: Double) -> LiveTick {
        LiveTick(price: price, time: Date(timeIntervalSince1970: t0 + seconds))
    }

    @Test func aTradeMovesThePriceTheChangeAndTheNewestCandle() async throws {
        let s = store(OneWindow(window(candles())), quote: try quote(last: 3.97, chg: 0.07))
        await s.loadCandles(.m1)
        #expect(!s.isLive)
        s.take(tick(3.9788, after: 12), from: uni)
        #expect(s.isLive)
        #expect(s.quote?.last == 3.9788)
        #expect(abs((s.quote?.chg ?? 0) - 0.0788) < 1e-9)
        #expect(s.candles.count == 30)
        #expect(s.candles.last?.c == 3.9788)
        #expect(s.candles.last?.h == 3.98)
    }

    @Test func theCandleMovesAtMostOnceABeatThePriceEveryTime() async throws {
        let s = store(OneWindow(window(candles())), quote: try quote(last: 3.97, chg: 0.07))
        await s.loadCandles(.m1)
        let now = Date()
        s.take(tick(3.975, after: 10), from: uni, now: now)
        s.take(tick(3.976, after: 10.2), from: uni, now: now.addingTimeInterval(0.25))
        #expect(s.quote?.last == 3.976)
        #expect(s.candles.last?.c == 3.975)
        s.take(tick(3.977, after: 11.2), from: uni, now: now.addingTimeInterval(ChartStore.foldBeat + 0.01))
        #expect(s.candles.last?.c == 3.977)
    }

    @Test func aPollDoesNotPutTheOlderCloseBack() async throws {
        let source = OneWindow(window(candles()))
        let s = store(source, quote: try quote(last: 3.97, chg: 0.07))
        await s.loadCandles(.m1)
        s.take(tick(3.9788, after: 12), from: uni)
        // The poll's newest candle still closes where the server last saw it.
        var polled = candles()
        polled[29] = Candle(t: t0, o: 3.96, h: 3.98, l: 3.95, c: 3.972, v: 6)
        source.set(window(polled))
        await s.loadCandles(.m1)
        #expect(s.candles.last?.c == 3.9788)
        #expect(s.candles.last?.v == 6)
    }

    @Test func candlesFromAnotherTapeAreLeftAlone() async throws {
        let s = store(OneWindow(window(candles(), feed: "yahoo")), quote: try quote(last: 3.97, chg: 0.07))
        await s.loadCandles(.m1)
        s.take(tick(3.9788, after: 12), from: uni)
        #expect(s.quote?.last == 3.9788)
        #expect(s.candles.last?.c == 3.97)
    }

    @Test func aStreamIsFollowedUntilItEnds() async throws {
        let ticks = [tick(3.971, after: 5), tick(3.974, after: 6)]
        let live: LiveSource = { venue in
            AsyncThrowingStream { continuation in
                #expect(venue == .coinbase(product: "UNI-USD"))
                for t in ticks { continuation.yield(t) }
                continuation.finish(throwing: LiveRefused(reason: "the test is over"))
            }
        }
        let s = store(OneWindow(window(candles())), quote: try quote(last: 3.97, chg: 0.07), live: live)
        await s.loadCandles(.m1)
        await s.followLive()
        #expect(s.quote?.last == 3.974)
        // The venue refused in the end: the store is back on the poll.
        #expect(!s.isLive)
    }

    @Test func aStockOpensNoStream() async throws {
        let opened = Flag()
        let live: LiveSource = { _ in
            opened.raise()
            return AsyncThrowingStream { $0.finish() }
        }
        let s = ChartStore(symbol: "AAPL", quote: try quote(last: 182.3, chg: 1.2, feed: "robinhood"),
                           api: APIClient(base: URL(string: "http://127.0.0.1:9")!), history: OneWindow(window(candles())), live: live)
        await s.followLive()
        #expect(!opened.isUp)
        #expect(!s.isLive)
    }

    @Test func anotherMarketsPricesAreRefused() async throws {
        // Hyperliquid may answer to the same name with a different market (a thousandfold coin).
        let live: LiveSource = { _ in
            AsyncThrowingStream { continuation in
                continuation.yield(LiveTick(price: 59_000, time: Date()))
                continuation.finish()
            }
        }
        let s = ChartStore(symbol: "HYPE", quote: try quote(last: 59.3, chg: 1.2, feed: "hyperliquid"),
                           api: APIClient(base: URL(string: "http://127.0.0.1:9")!), history: OneWindow(window(candles())), live: live)
        await s.followLive()
        #expect(s.quote?.last == 59.3)
        #expect(!s.isLive)
    }
}
