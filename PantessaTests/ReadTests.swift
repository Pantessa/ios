import Foundation
import Testing
@testable import Pantessa

// THE READ (lane read, squad ios-chart): facts, ranking, wording and the honesty rules.

private final class ReadBundleMarker {}

private func realCase(_ file: String, symbol: String, tf: Timeframe) throws -> ReadInput {
    let bundle = Bundle(for: ReadBundleMarker.self)
    let url = try #require(bundle.url(forResource: file, withExtension: "json"))
    let candles = try JSONDecoder().decode(CandlesResponse.self, from: Data(contentsOf: url)).candles.sorted { $0.t < $1.t }
    let qURL = try #require(bundle.url(forResource: "read-quotes", withExtension: "json"))
    let quote = try JSONDecoder().decode(QuotesResponse.self, from: Data(contentsOf: qURL)).quotes[symbol].map(ReadQuote.init)
    let last = try #require(candles.last)
    return ReadInput(symbol: symbol, timeframe: tf, candles: candles, visible: max(0, candles.count - 60)...(candles.count - 1),
                     quote: quote, now: Date(timeIntervalSince1970: last.t + tf.seconds / 2))
}

private func fixture(_ name: String) throws -> ReadFixtures.Case { try #require(ReadFixtures.named(name)) }

/// Words a read must never contain: forecasts, causes, advice, judgement, hype.
let readBannedWords = [
    "bullish", "bearish", "strong", "strength", "weak", "weakness", "oversold", "overbought", "buy", "sell", "should",
    "expect", "expected", "likely", "breakout", "breakdown", "support", "resistance", "rally", "crash", "soar", "soars",
    "plunge", "plunges", "moon", "because", "will", "signal", "opportunity", "momentum", "trend", "dip", "pump", "dump",
    "surge", "surges", "tank", "tanks", "recommend", "target", "bottom", "top", "great", "bad", "good", "huge",
]

/// Every rule a sentence or line must keep, whatever the candles.
private func checkHonesty(_ tokens: [ReadToken], symbol: String, maxLength: Int?, _ context: String) {
    let text = tokens.map(\.string).joined()
    let words = Set(text.lowercased().split { !$0.isLetter }.map(String.init))
    for banned in readBannedWords {
        #expect(!words.contains(banned), "banned word \(banned) in: \(text) [\(context)]")
    }
    #expect(!text.contains("!"), "exclamation in: \(text)")
    #expect(!text.unicodeScalars.contains { $0.properties.isEmojiPresentation }, "emoji in: \(text)")
    #expect(!text.lowercased().contains("nan") || symbol.lowercased().contains("nan"), "NaN in: \(text)")
    #expect(!text.contains("inf") && !text.contains("–"), "bad number in: \(text)")
    if let maxLength { #expect(text.count <= maxLength, "too long (\(text.count)): \(text) [\(context)]") }
    // Every digit sits in a number token (or the market's own name): no number is made up in prose.
    for case .text(let s) in tokens {
        let prose = s.replacingOccurrences(of: symbol.uppercased(), with: "")
        #expect(!prose.contains { $0.isNumber }, "digit outside a number token in: \(text) [\(context)]")
    }
}

/// A small deterministic generator for adversarial windows.
private struct LCG {
    var state: UInt64
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 11) / Double(1 << 53)
    }
}

@Suite struct ReadFactsTests {
    @Test func dayChangeIsTheQuotesOwn() throws {
        let c = try fixture("giant")
        let facts = ReadFacts.compute(c.input)
        #expect(facts.fact("day")?.kind == .dayChange(pct: 5.12))
        let read = ReadWriter.read(c.input)
        #expect(read.text.hasPrefix("ETH is up 5.12% over 24 hours"))
    }

    @Test func windowChangeIsFirstOpenToLastPrice() throws {
        let candles = ReadFixtures.series(count: 10, tf: .h1, start: 100, step: { _ in 0.01 })
        let f = ReadFacts.compute(ReadInput(symbol: "X", timeframe: .h1, candles: candles, quote: ReadQuote(last: 120, chgPct: 1, session: "24/7"), now: ReadFixtures.now))
        guard case .windowChange(let pct)? = f.fact("window")?.kind else { Issue.record("no window change"); return }
        #expect(abs(pct - 20) < 1e-9)
    }

    @Test func giantCandleIsFoundWhereItIs() throws {
        let f = ReadFacts.compute(try fixture("giant").input)
        guard case .biggestCandle(let pct, let index, let multiple, _)? = f.fact("biggest")?.kind else { Issue.record("no biggest"); return }
        #expect(index == 170)
        #expect(abs(pct - 6) < 0.01)
        #expect(multiple >= ReadRules.bigCandleMultiple)
        #expect(f.fact("biggest")?.highlight == .candle(index: 170))
    }

    @Test func flatMarketSaysUnchangedAndNothingElse() throws {
        let c = try fixture("flat")
        let f = ReadFacts.compute(c.input)
        #expect(f.fact("biggest") == nil)
        #expect(f.fact("high") == nil)  // no range when high == low
        #expect(ReadWriter.read(c.input).text == "USDC is unchanged over 24 hours.")
    }

    @Test func fiveCandlesGiveFewerFactsNotNonsense() throws {
        let f = ReadFacts.compute(try fixture("five").input)
        #expect(Set(f.facts.map(\.id)).isSubset(of: ["day", "window"]))
    }

    @Test func noVolumeFeedNeverClaimsVolume() throws {
        #expect(ReadFacts.compute(try fixture("novolume").input).fact("volume") == nil)
    }

    @Test func closedMarketSpeaksInThePast() throws {
        let c = try fixture("closed")
        let read = ReadWriter.read(c.input)
        #expect(read.text.hasPrefix("AAPL closed up 0.41% in its last session"))
        #expect(read.text.hasSuffix("The market is closed now."))
        #expect(!read.text.replacingOccurrences(of: "The market is closed now.", with: "").contains(" is "))
        #expect(!read.text.contains("today"))
        #expect(ReadFacts.compute(c.input).fact("volume") == nil)
    }

    @Test func runOfHigherCloses() throws {
        let f = ReadFacts.compute(try fixture("run").input)
        guard case .run(let count, let up)? = f.fact("run")?.kind else { Issue.record("no run"); return }
        #expect(up)
        #expect(count >= ReadRules.minRun)
    }

    @Test func quietStretch() throws {
        let c = try fixture("quiet")
        let f = ReadFacts.compute(c.input)
        guard case .quiet(let ratio, _)? = f.fact("quiet")?.kind else { Issue.record("no quiet"); return }
        #expect(ratio < ReadRules.quietRatio)
        #expect(ReadWriter.read(c.input).text.contains("its usual size over the last day"))
    }

    @Test func atTheHigh() throws {
        let c = try fixture("athigh")
        #expect(ReadFacts.compute(c.input).fact("at-high") != nil)
        #expect(ReadWriter.read(c.input).text.contains("is at its highest in"))
    }

    @Test func stockGapOnDailyCandles() throws {
        let c = try fixture("gap")
        guard case .gap(let pct, _)? = ReadFacts.compute(c.input).fact("gap")?.kind else { Issue.record("no gap"); return }
        #expect(abs(pct - 4) < 0.01)
        #expect(ReadWriter.read(c.input).text.contains("opened 4.0% above the previous close"))
    }

    @Test func intradayStockCandlesMakeNoVolumeOrGapClaims() throws {
        // Real TSLA 1h: pre-market candles are thin, so neither claim would be honest.
        let f = ReadFacts.compute(try realCase("read-tsla-1h", symbol: "TSLA", tf: .h1))
        #expect(f.fact("volume") == nil)
        #expect(f.fact("gap") == nil)
    }

    @Test func badCandlesAreSkippedAndEmptyIsSafe() {
        let bad = [Candle(t: 0, o: 0, h: 0, l: 0, c: 0, v: 0), Candle(t: 60, o: .nan, h: 1, l: 1, c: 1, v: 1),
                   Candle(t: 120, o: 1, h: .infinity, l: 1, c: 1, v: 1)]
        let f = ReadFacts.compute(ReadInput(symbol: "X", timeframe: .m1, candles: bad, quote: nil, now: ReadFixtures.now))
        #expect(f.facts.isEmpty)
        #expect(ReadWriter.read(ReadInput(symbol: "X", timeframe: .m1, candles: [], quote: nil)).text == ChartRead.waiting)
    }

    @Test func visibleSliceIsClampedToTheData() throws {
        let c = try fixture("giant")
        var input = c.input
        input.visible = 150...999
        let f = ReadFacts.compute(input)
        #expect(f.fact("biggest")?.highlight == .candle(index: 170))
    }
}

@Suite struct ReadWritingTests {
    @Test func spanWordsOnlyWhenTrue() {
        #expect(ReadWriter.spanWords(180 * 3600) == "the last week")       // 7.5 days
        #expect(ReadWriter.spanWords(200 * 3600) == "the last 8 days")     // 8.3 days is not a week
        #expect(ReadWriter.spanWords(3600) == "the last hour")
        #expect(ReadWriter.spanWords(60 * 60 * 15) == "the last 15 hours")
        #expect(ReadWriter.spanWords(86_400) == "the last day")
        #expect(ReadWriter.spanWords(30 * 86_400) == "the last month")
        #expect(ReadWriter.spanWords(45 * 86_400) == "the last 45 days")
        #expect(ReadWriter.spanWords(180 * 86_400) == "the last 6 months")
        #expect(ReadWriter.spanWords(365 * 86_400) == "the last year")
        #expect(ReadWriter.spanWords(10) == nil)
        #expect(ReadWriter.spanWords(.nan) == nil)
    }

    @Test func ratioWordsStayTrue() {
        #expect(ReadWriter.timesWords(1.9) == nil)
        #expect(ReadWriter.timesWords(2.2) == "about twice")
        #expect(ReadWriter.timesWords(3.1) == "about three times")
        #expect(ReadWriter.timesWords(40) == "more than ten times")
        #expect(ReadWriter.shareWords(0.2) == "under a quarter of")
        #expect(ReadWriter.shareWords(0.3) == "under a third of")
        #expect(ReadWriter.shareWords(0.45) == "under half")
    }

    @Test func unusualBeatsUsual() {
        func fact(_ kind: ReadFact.Kind, _ s: Double) -> ReadFact { ReadFact(kind: kind, salience: s, highlight: nil) }
        let f = ReadFacts(symbol: "ETH", timeframe: .h1, session: .always, windowSeconds: 7 * 86_400, quietSeconds: 0, lastPrice: 100,
                          facts: [fact(.dayChange(pct: -1.6), 0.2), fact(.windowChange(pct: 3), 0.38),
                                  fact(.volume(ratio: 2.1, recent: 3), 0.51), fact(.atExtreme(high: false, price: 99), 0.8)])
        let read = ReadWriter.write(f)
        #expect(read.used == ["day", "at-low", "volume"])
        #expect(read.text == "ETH is down 1.60% over 24 hours, is at its lowest in the last week, and is trading on about twice its usual volume.")
    }

    @Test func neverTwoRangeClausesAndNeverMoreThanTwo() {
        func fact(_ kind: ReadFact.Kind, _ s: Double) -> ReadFact { ReadFact(kind: kind, salience: s, highlight: nil) }
        let f = ReadFacts(symbol: "BTC", timeframe: .h1, session: .always, windowSeconds: 7 * 86_400, quietSeconds: 86_400, lastPrice: 100,
                          facts: [fact(.dayChange(pct: 1), 0.2), fact(.windowChange(pct: 30), 0.7),
                                  fact(.atExtreme(high: true, price: 101), 0.8), fact(.run(count: 7, up: true), 0.45),
                                  fact(.quiet(ratio: 0.3, candles: 24), 0.7)])
        let read = ReadWriter.write(f)
        #expect(read.used.count <= 3)
        #expect(read.used.filter { ["window", "at-high"].contains($0) }.count == 1)
    }

    @Test func biggestCandleGoesLastWithItsAside() throws {
        let c = try fixture("giant")
        let text = ReadWriter.read(c.input).text
        #expect(text.contains("rose 6.0% in one hour"))
        #expect(text.hasSuffix("its biggest move in the last week.") || text.hasSuffix("its biggest move in that time."))
    }

    @Test func realMarketsReadCleanly() throws {
        for (file, sym, tf) in [("read-eth-1h", "ETH", Timeframe.h1), ("read-aapl-1d", "AAPL", .d1), ("read-pepe-1d", "PEPE", .d1), ("read-tsla-1h", "TSLA", .h1)] {
            let input = try realCase(file, symbol: sym, tf: tf)
            let read = ReadWriter.read(input)
            checkHonesty(read.sentence, symbol: sym, maxLength: ReadWriter.maxLength, file)
            #expect(read.text.hasPrefix(sym + " is "), "\(read.text)")
            #expect((3...5).contains(read.more.count), "\(file): \(read.more.map(\.text))")
        }
    }

    @Test func dayChangeAgreesWithThePriceBlock() throws {
        var rng = LCG(state: 7)
        for _ in 0..<300 {
            let pct = (rng.next() - 0.5) * 40
            let input = ReadInput(symbol: "ETH", timeframe: .h1, candles: try fixture("giant").candles,
                                  quote: ReadQuote(last: 1700, chgPct: pct, session: "24/7"), now: ReadFixtures.now)
            let read = ReadWriter.read(input)
            let block = Format.percent(pct)    // what the price block shows: "+2.20%" / "−1.16%" / "0.00%"
            let unsigned = block.trimmingCharacters(in: CharacterSet(charactersIn: "+−"))
            if unsigned == "0.00%" {
                #expect(read.text.hasPrefix("ETH is unchanged"))
            } else {
                #expect(read.text.hasPrefix("ETH is \(pct > 0 ? "up" : "down") \(unsigned) over 24 hours"), "\(read.text) vs \(block)")
                #expect(read.sentence.contains(.number(unsigned, pct > 0 ? .up : .down)))
            }
        }
    }

    /// The banned-words test: thousands of adversarial windows, every sentence and every line checked.
    @Test func honestyAcrossGeneratedWindows() {
        var rng = LCG(state: 42)
        let symbols = ["ETH", "BTC", "AAPL", "PEPE", "SP500", "X"]
        let sessions: [String?] = ["24/7", "open", "closed", nil, "pre"]
        var sentences = 0
        for n in 0..<3000 {
            let tf = Timeframe.allCases[Int(rng.next() * 5) % 5]
            let count = Int(rng.next() * 200)
            var price = pow(10, rng.next() * 12 - 7)   // 1e-7 ... 1e5
            let vol = rng.next() < 0.2 ? 0.0 : rng.next() * 1e6
            let drift = (rng.next() - 0.5) * 0.02
            let calm = rng.next() < 0.3
            let gapAt = Int(rng.next() * Double(max(count, 1)))
            var candles: [Candle] = []
            let t0 = ReadFixtures.now.timeIntervalSince1970 - Double(count) * tf.seconds
            for i in 0..<count {
                let spike = rng.next() < 0.02 ? (rng.next() - 0.5) * 0.4 : 0
                let size = calm && i > count - 40 ? 0.0005 : 0.01
                let o = price
                let c = max(o * (1 + drift + (rng.next() - 0.5) * size + spike), 1e-12)
                let pause = i == gapAt ? 3 * 86_400.0 : 0
                let v = n % 17 == 0 && i == count - 2 ? vol * 50 : vol * (0.5 + rng.next())
                candles.append(Candle(t: t0 + Double(i) * tf.seconds + pause, o: o, h: max(o, c) * (1 + rng.next() * size),
                                      l: min(o, c) * (1 - rng.next() * size), c: c, v: v))
                price = c
            }
            if n % 50 == 0, !candles.isEmpty { candles[candles.count / 2] = Candle(t: candles[candles.count / 2].t, o: .nan, h: 0, l: 0, c: 0, v: 0) }
            let symbol = symbols[n % symbols.count]
            let session = sessions[Int(rng.next() * 5) % 5]
            let quote = session.map { ReadQuote(last: price * (1 + (rng.next() - 0.5) * 0.01), chgPct: (rng.next() - 0.5) * 30, session: $0) }
            let input = ReadInput(symbol: symbol, timeframe: tf, candles: candles,
                                  visible: rng.next() < 0.5 ? nil : max(0, count - 60)...max(0, count - 1), quote: quote, now: ReadFixtures.now)
            let read = ReadWriter.read(input)
            checkHonesty(read.sentence, symbol: symbol, maxLength: ReadWriter.maxLength, "case \(n)")
            for line in read.more { checkHonesty(line.tokens, symbol: symbol, maxLength: 120, "line, case \(n)") }
            #expect(read.more.count <= 5)
            if session == "closed" { #expect(!read.text.contains("today") && !read.text.contains("is trading")) }
            sentences += 1
        }
        #expect(sentences == 3000)
    }

    @Test func disclaimerIsTheStandingLine() {
        #expect(ChartRead.disclaimer == "Computed from the candles on screen. Not advice.")
    }
}
