import Foundation
import Testing
@testable import Pantessa

// The asset page's trade, slice 1 (2026-12-08): the wish and its sentence, what the wallet
// holds that fits it, and what the phone reads of the site's answer. Pure, no network.

private func wish(_ symbol: String = "BTC", _ side: IntentWish.Side = .buy, _ typed: String, mark: String = ".") -> Result<IntentWish, IntentWish.Problem> {
    IntentWish.read(symbol: symbol, side: side, typed: typed, decimalMark: mark)
}

private func made(_ symbol: String = "BTC", _ side: IntentWish.Side = .buy, _ typed: String) throws -> IntentWish {
    try wish(symbol, side, typed).get()
}

@Suite("Intent: the wish and its sentence")
struct IntentWishTests {
    @Test func theSentences() throws {
        #expect(try made("BTC", .buy, "50").sentence == "Buy $50 of BTC")
        #expect(try made("SOL", .sell, "12.50").sentence == "Sell $12.50 of SOL")
        #expect(try made("aapl", .buy, "10").sentence == "Buy $10 of AAPL")
        #expect(try made("BTC", .buy, "50").amountText == "$50")
        #expect(try made("BTC", .buy, "12.5").dollars == 12.5)
    }

    @Test func digitsAreMadeCanonical() throws {
        #expect(try made("BTC", .buy, "050").digits == "50")
        #expect(try made("BTC", .buy, " 7 ").digits == "7")
        #expect(try made("BTC", .buy, "1.5").digits == "1.5")
        // "5." while the cents are being typed is five so far.
        #expect(try made("BTC", .buy, "5.").digits == "5")
    }

    @Test func nothingAndZeroAreNotAnAmountYet() {
        for typed in ["", " ", "0", "0.0", "0.00", "0."] {
            #expect(wish("BTC", .buy, typed) == .failure(.empty), "\(typed)")
        }
        #expect(wish("BTC", .buy, ".") == .failure(.notANumber))
        #expect(IntentWish.Problem.empty.sentence == nil)
    }

    @Test func anythingButPlainDigitsIsRefused() {
        for typed in ["1e3", "5abc", "+5", "-5", "$5", "1,234", "1.2.3", "٥", "５", "5 000", "0x10", "all"] {
            #expect(wish("BTC", .buy, typed) == .failure(.notANumber), "\(typed)")
        }
    }

    @Test func aCommaIsThePointOnlyWhereTheKeyboardTypesOne() throws {
        #expect(try wish("BTC", .buy, "12,5", mark: ",").get().digits == "12.5")
        #expect(wish("BTC", .buy, "12,5", mark: ".") == .failure(.notANumber))
        #expect(wish("BTC", .buy, "1,234,5", mark: ",") == .failure(.notANumber))
        #expect(wish("BTC", .buy, "1.234,5", mark: ",") == .failure(.notANumber))
    }

    /// The site's route table reads a size outside $1 to $100,000 as $50 without saying
    /// so. The phone never sends one.
    @Test func theSizeStaysInsideWhatTheSiteSizes() throws {
        #expect(wish("BTC", .buy, "0.99") == .failure(.tooSmall))
        #expect(wish("BTC", .buy, "0.5") == .failure(.tooSmall))
        #expect(try made("BTC", .buy, "1").digits == "1")
        #expect(try made("BTC", .buy, "100000").digits == "100000")
        #expect(wish("BTC", .buy, "100000.01") == .failure(.tooLarge))
        #expect(wish("BTC", .buy, "1234567") == .failure(.tooLarge))
        #expect(wish("BTC", .buy, "999999999999999999") == .failure(.tooLarge))
        #expect(wish("BTC", .buy, "5.123") == .failure(.tooManyPlaces))
    }

    /// The sentence is made of a side, digits and a ticker. A market named like anything
    /// else gets no sentence at all.
    @Test func aSymbolThatIsNotATickerMakesNoSentence() {
        for symbol in ["", "BTC to 0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed", "bob.eth", "BTC USDC", "$BTC", "ABCDEFGHIJK", "BT\nC"] {
            #expect((try? wish(symbol, .buy, "5").get()) == nil, "\(symbol)")
        }
    }

    /// Every sentence this screen can make passes the app's rule for a sentence it did not
    /// read off the keyboard whole (`AppAskRule.carried`): never a send, an address, a name.
    @Test func everySentenceIsOneTheAppWouldCarry() throws {
        for symbol in ["BTC", "ETH", "SOL", "AAPL", "HYPE", "USDC", "1INCH"] {
            for side in IntentWish.Side.allCases {
                let sentence = try made(symbol, side, "50").sentence
                #expect(AppAskRule.carried(sentence) == sentence, "\(sentence)")
                #expect(AskSecret.sentence(for: sentence) == nil)
            }
        }
    }

    @Test func whatAHoldingIsWorthIsTypedRoundedDown() {
        #expect(IntentWish.digits(forDollars: 36.069) == "36.06")
        #expect(IntentWish.digits(forDollars: 12.5) == "12.5")
        #expect(IntentWish.digits(forDollars: 7.0) == "7")
        #expect(IntentWish.digits(forDollars: 7.05) == "7.05")
        #expect(IntentWish.digits(forDollars: 0.61) == nil)
        #expect(IntentWish.digits(forDollars: .nan) == nil)
        #expect(IntentWish.digits(forDollars: 250_000) == "100000")
        // Whatever it types is an amount the screen takes.
        for value in [1.0, 1.01, 36.069, 99_999.999] {
            let digits = IntentWish.digits(forDollars: value) ?? ""
            #expect((try? wish("BTC", .sell, digits).get()) != nil, "\(value)")
        }
    }
}

// MARK: - What the wallet holds that fits

private func row(_ symbol: String, _ chain: String, _ chainId: Int, _ amount: String, _ value: Double?) -> WalletHoldingRow {
    WalletHoldingRow(id: "\(chainId):0x\(symbol.lowercased()):\(symbol)", symbol: symbol, chain: chain, chainId: chainId, amount: amount, valueUsd: value)
}

/// The sample wallet's rows (`SampleWalletView.sample`), as the store splits them.
private let sampleRows = [
    row("ETH", "Ethereum", 1, "0.021090", 36.06),
    row("USDC", "Base", 8453, "12.50", 12.5),
    row("ETH", "Base", 8453, "0.004213", 7.2),
    row("AAPL", "Robinhood Chain", 4663, "0.001783", 0.61),
    row("UNI", "Base", 8453, "0.000911", 0),
]

@Suite("Intent: what the wallet holds that fits")
struct IntentFundsTests {
    @Test func aBuyListsWhatCouldPayRichestFirst() throws {
        let funds = IntentFunds.of(sampleRows, wish: try made("BTC", .buy, "10"), price: 47_000)
        #expect(funds.lines.map(\.name) == ["ETH on Ethereum", "USDC on Base", "ETH on Base", "AAPL on Robinhood Chain"])
        #expect(funds.lines.map(\.covers) == [true, true, false, false])
        #expect(funds.verdict == .enough)
        #expect(funds.more == 0)
        #expect(funds.sentence(for: try made("BTC", .buy, "10")) == nil)
    }

    @Test func aBuyNeverPaysWithTheMarketItself() throws {
        let funds = IntentFunds.of(sampleRows, wish: try made("ETH", .buy, "5"), price: 1709.9)
        #expect(funds.lines.map(\.symbol) == ["USDC", "AAPL"])
    }

    @Test func dustAndUnpricedHoldingsDoNotPay() throws {
        let rows = [row("UNI", "Base", 8453, "0.000911", 0), row("PEPE", "Base", 8453, "100", nil), row("DEGEN", "Base", 8453, "1", 0.009)]
        let wish = try made("BTC", .buy, "10")
        let funds = IntentFunds.of(rows, wish: wish, price: 47_000)
        #expect(funds.lines.isEmpty)
        #expect(funds.verdict == .nothing)
        #expect(funds.sentence(for: wish) == "Your wallet holds nothing to pay with yet.")
    }

    @Test func togetherAndShort() throws {
        let forty = try made("BTC", .buy, "40")
        let together = IntentFunds.of(sampleRows, wish: forty, price: 47_000)
        #expect(together.verdict == .together)
        #expect(together.lines.allSatisfy { !$0.covers })
        #expect(together.sentence(for: forty) == "No one holding covers $40. Together they do, so this may take a step first.")

        let hundred = try made("BTC", .buy, "100")
        let short = IntentFunds.of(sampleRows, wish: hundred, price: 47_000)
        guard case .short(let have, let need) = short.verdict else { Issue.record("not short"); return }
        #expect(abs(have - 56.37) < 0.001)
        #expect(need == 100)
        #expect(short.sentence(for: hundred) == "These add up to $56.37, less than $100.")
    }

    @Test func aSellDrawsOnTheMarketOnEveryChain() throws {
        let wish = try made("ETH", .sell, "20")
        let funds = IntentFunds.of(sampleRows, wish: wish, price: 1709.9)
        #expect(funds.lines.map(\.name) == ["ETH on Ethereum", "ETH on Base"])
        #expect(funds.lines.map(\.covers) == [true, false])
        #expect(funds.verdict == .enough)
    }

    @Test func aSellNoOneChainCovers() throws {
        let wish = try made("ETH", .sell, "41")
        let funds = IntentFunds.of(sampleRows, wish: wish, price: 1709.9)
        #expect(funds.verdict == .together)
        #expect(funds.sentence(for: wish) == "No one chain holds $41. Together they do, so this may take a step first.")
        let more = try made("ETH", .sell, "60")
        #expect(IntentFunds.of(sampleRows, wish: more, price: 1709.9).sentence(for: more) == "You hold $43.26 of ETH, less than $60.")
    }

    @Test func aSellOfSomethingNotHeldSaysSo() throws {
        let wish = try made("BTC", .sell, "20")
        let funds = IntentFunds.of(sampleRows, wish: wish, price: 47_000)
        #expect(funds.verdict == .nothing)
        #expect(funds.sentence(for: wish) == "Your wallet holds no BTC.")
    }

    /// Anyone can send a wallet a token named "BTC". A sell counts a holding only when its
    /// value agrees with the chart's own price, as the chart's "You hold" row does.
    @Test func aTokenThatOnlyWearsTheNameIsNotCounted() throws {
        let rows = [row("BTC", "Base", 8453, "1000", 3.0), row("BTC", "Arbitrum", 42161, "0.001", 47.0)]
        let wish = try made("BTC", .sell, "20")
        let funds = IntentFunds.of(rows, wish: wish, price: 47_000)
        #expect(funds.lines.map(\.chain) == ["Arbitrum"])
        // With no price on the chart nothing is claimed.
        #expect(IntentFunds.of(rows, wish: wish, price: nil).verdict == .nothing)
    }

    @Test func onlyFourRowsAreListed() throws {
        let rows = (1...7).map { row("T\($0)", "Base", 8453, "1", Double($0)) }
        let funds = IntentFunds.of(rows, wish: try made("BTC", .buy, "3"), price: 47_000)
        #expect(funds.lines.map(\.symbol) == ["T7", "T6", "T5", "T4"])
        #expect(funds.more == 3)
        #expect(funds.verdict == .enough)
    }

    @Test func oneChainsHolding() throws {
        let funds = IntentFunds.of(sampleRows, wish: try made("BTC", .buy, "10"), price: 47_000)
        #expect(funds.line(symbol: "usdc", chainId: 8453)?.amount == "12.50")
        #expect(funds.line(symbol: "USDC", chainId: 1) == nil)
    }

    @Test func titles() {
        #expect(IntentFunds.title(for: .buy) == "What can pay")
        #expect(IntentFunds.title(for: .sell) == "What you hold")
    }
}

// MARK: - What the phone reads of the site's answer

private final class IntentBundleMarker {}

/// A real answer saved from www.pantessa.com on 2026-12-08 (`amount=50`).
private func saved(_ name: String) throws -> Data {
    let url = try #require(Bundle(for: IntentBundleMarker.self).url(forResource: name, withExtension: "json"), "missing \(name).json")
    return try Data(contentsOf: url)
}

private func json(_ object: [String: Any]) -> Data {
    (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
}

private func table(_ symbol: String, _ amount: Double, last: Double, fixture: String = "sample") -> Data {
    json(IntentDemo.routes(symbol: symbol, amount: amount, last: last, fixture: fixture))
}

@Suite("Intent: the site's route table, as the phone reads it")
struct IntentWaysTests {
    @Test func aRealBitcoinTableBecomesSwapsAndOnePerp() throws {
        let buy = try made("BTC", .buy, "50")
        let ways = try #require(IntentWays.read(try saved("intent-routes-btc"), wish: buy))
        #expect(ways.ways.map(\.id) == ["spot:uniswap:8453", "spot:uniswap:1", "spot:uniswap:42161", "perp:hyperliquid:1337"])
        #expect(ways.ways.map(\.title) == ["Uniswap on Base", "Uniswap on Ethereum", "Uniswap on Arbitrum", "Long on Hyperliquid"])
        // The sentences are the phone's own, built from what was typed.
        // Slice 2: a swap names the token that IS bitcoin on that chain, never the bare ticker.
        #expect(ways.ways.map(\.sentence) == ["Buy $50 of cbBTC on Base", "Buy $50 of cbBTC on Ethereum", "Buy $50 of cbBTC on Arbitrum", "Long $50 of BTC on Hyperliquid"])
        let base = ways.ways[0]
        #expect(base.best)
        #expect(base.out == "0.001050 BTC")
        #expect(base.feeBps == 20)
        #expect(base.feeText == "0.2% ($0.10)")
        #expect(base.spends == "USDC")
        #expect(base.gas == "≈ 0.00003 ETH floor on Base")
        #expect(base.signs?.hasPrefix("approve (if needed) + swap") == true)
        #expect(ways.ways[3].tag == "Perp")
        #expect(ways.ways[3].feeText == "0.1% ($0.05)")
        #expect(ways.ways[3].spends == nil)
        // A swap exists, so the site's notes about lending and staking are not shown.
        #expect(ways.notes.isEmpty)
        #expect(!ways.unquoted)
    }

    @Test func aSellReadsTheSellRows() throws {
        let sell = try made("BTC", .sell, "50")
        let ways = try #require(IntentWays.read(try saved("intent-routes-btc"), wish: sell))
        #expect(ways.ways.map(\.sentence) == ["Sell $50 of cbBTC on Base", "Sell $50 of cbBTC on Ethereum", "Sell $50 of cbBTC on Arbitrum", "Short $50 of BTC on Hyperliquid"])
        #expect(ways.ways[0].out == "≈ $49.90 USDC")
        #expect(ways.ways[0].spends == "cbBTC")
        #expect(ways.ways[3].title == "Short on Hyperliquid")
        #expect(!ways.ways.contains { $0.best })
    }

    @Test func aTokenizedStockIsOneWayOnRobinhoodChain() throws {
        let ways = try #require(IntentWays.read(try saved("intent-routes-aapl"), wish: try made("AAPL", .buy, "50")))
        #expect(ways.ways.map(\.id) == ["stock:robinhood:4663"])
        #expect(ways.ways[0].title == "Robinhood Chain")
        #expect(ways.ways[0].sentence == "Buy $50 of AAPL")
        #expect(ways.ways[0].spends == "USDG")
        #expect(ways.ways[0].tag == nil)
    }

    @Test func aMarketWithNoSwapKeepsTheSitesReason() throws {
        let ways = try #require(IntentWays.read(try saved("intent-routes-sol"), wish: try made("SOL", .buy, "50")))
        #expect(ways.ways.map(\.id) == ["perp:hyperliquid:1337"])
        #expect(ways.notes.count == 1)
        #expect(ways.notes[0].hasPrefix("SOL lives on Solana"))
    }

    @Test func limitsLoansStakesStopsAndTheCardAreLeftOut() throws {
        let ways = try #require(IntentWays.read(try saved("intent-routes-btc"), wish: try made("BTC", .buy, "50")))
        #expect(!ways.ways.contains { $0.venue == .cow })
        #expect(!ways.ways.contains { $0.id.contains("card") || $0.id.contains("protect") || $0.id.contains("limit") })
    }

    @Test func anAnswerForAnotherMarketIsNotRead() throws {
        #expect(IntentWays.read(try saved("intent-routes-btc"), wish: try made("ETH", .buy, "50")) == nil)
        #expect(IntentWays.read(Data("{}".utf8), wish: try made("BTC", .buy, "50")) == nil)
        #expect(IntentWays.read(Data("not json".utf8), wish: try made("BTC", .buy, "50")) == nil)
        #expect(IntentWays.read(Data(#"{"symbol":"BTC"}"#.utf8), wish: try made("BTC", .buy, "50")) == nil)
        // An honest empty table is an answer.
        #expect(IntentWays.read(Data(#"{"symbol":"BTC","routes":[]}"#.utf8), wish: try made("BTC", .buy, "50"))?.ways.isEmpty == true)
    }

    @Test func nothingAHostileAnswerCarriesReachesAWay() throws {
        let buy = try made("BTC", .buy, "50")
        let ways = try #require(IntentWays.read(table("BTC", 50, last: 47_000, fixture: "hostile"), wish: buy))
        // An unknown venue, an unknown chain and a fee no venue charges: those rows are gone.
        #expect(ways.ways.map(\.id) == ["spot:uniswap:8453", "spot:uniswap:42161", "perp:hyperliquid:1337"])
        let base = ways.ways[0]
        // The site's label and sentence are never used for a swap.
        #expect(base.title == "Uniswap on Base")
        #expect(base.sentence == "Buy $50 of cbBTC on Base")
        // A link is not shown, in any field.
        #expect(base.out == nil)
        // One line, no direction marks, cut to length.
        let gas = try #require(base.gas)
        #expect(!gas.contains("\n") && !gas.unicodeScalars.contains("\u{202E}"))
        #expect((base.signs?.count ?? 0) <= IntentWays.lineMax)
        for way in ways.ways {
            for text in [way.sentence, way.title, way.out, way.least, way.gas, way.signs, way.price, way.priceNote].compactMap({ $0 }) {
                #expect(!text.contains("0x5aAeb"), "\(text)")
                #expect(!text.contains("://"), "\(text)")
                #expect(!text.lowercased().contains("send"), "\(text)")
            }
        }
    }

    @Test func rowsThatAreNotRowsAreSkipped() throws {
        let buy = try made("BTC", .buy, "50")
        let good: [String: Any] = ["id": "x", "kind": "spot", "venue": "uniswap", "chainId": 8453, "side": "buy", "feeBps": 20]
        func read(_ rows: [Any]) -> [String] {
            IntentWays.read(json(["symbol": "BTC", "routes": rows]), wish: buy)?.ways.map(\.id) ?? ["unread"]
        }
        #expect(read([good]) == ["spot:uniswap:8453"])
        #expect(read([good, good]) == ["spot:uniswap:8453"], "the same way twice is one way")
        #expect(read(["text", 4, NSNull(), ["kind": "spot"]]) == [])
        for (key, value) in [("kind", "lend"), ("kind", "bring"), ("kind", "fund"), ("venue", "aave"), ("venue", "robinhood"), ("venue", "hyperliquid"), ("side", "sell"), ("side", "")] as [(String, Any)] {
            var row = good
            row[key] = value
            #expect(read([row]) == [], "\(key)=\(value)")
        }
        for chain in [0, 999, 1337, 4663, 137] {
            var row = good
            row["chainId"] = chain
            #expect(read([row]) == [], "chain \(chain)")
        }
        for fee in [-1, 101, 99_999] as [Any] + ["20", NSNull()] {
            var row = good
            row["feeBps"] = fee
            #expect(read([row]) == [], "fee \(fee)")
        }
        // A perp is on Hyperliquid and nowhere else.
        #expect(read([["kind": "perp", "venue": "hyperliquid", "chainId": 1337, "side": "buy", "feeBps": 10]]) == ["perp:hyperliquid:1337"])
        #expect(read([["kind": "perp", "venue": "hyperliquid", "chainId": 8453, "side": "buy", "feeBps": 10]]) == [])
        #expect(read([["kind": "stock", "venue": "robinhood", "chainId": 8453, "side": "buy", "feeBps": 20]]) == [])
    }

    @Test func theTableIsCutToEightWays() throws {
        let buy = try made("BTC", .buy, "50")
        var rows: [[String: Any]] = []
        for chain in [8453, 1, 42161, 10] {
            for venue in ["uniswap", "cow"] {
                rows.append(["kind": "spot", "venue": venue, "chainId": chain, "side": "buy", "feeBps": 20])
            }
        }
        rows.append(["kind": "perp", "venue": "hyperliquid", "chainId": 1337, "side": "buy", "feeBps": 10])
        #expect(IntentWays.read(json(["symbol": "BTC", "routes": rows]), wish: buy)?.ways.count == IntentWays.waysMax)
    }

    @Test func venuesThatDidNotAnswerAreSaidSo() throws {
        let ways = try #require(IntentWays.read(table("BTC", 50, last: 47_000, fixture: "unquoted"), wish: try made("BTC", .buy, "50")))
        #expect(ways.unquoted)
        #expect(ways.ways[1].out == nil && ways.ways[1].price == nil)
        #expect(ways.ways[1].feeText == "0.2% ($0.10)")
    }

    @Test func theFeeLine() {
        func way(_ bps: Int, _ usd: Double?) -> IntentWay {
            IntentWay(id: "x", kind: .spot, venue: .uniswap, chainId: 8453, chain: "Base", best: false, out: nil, least: nil,
                      feeBps: bps, feeUsd: usd, gas: nil, signs: nil, price: nil, priceNote: nil, spends: "USDC", sentence: "Buy $1 of BTC on Base")
        }
        #expect(way(20, 0.1).feeText == "0.2% ($0.10)")
        #expect(way(25, nil).feeText == "0.25%")
        #expect(way(50, 0.25).feeText == "0.5% ($0.25)")
        #expect(way(0, 0).feeText == "No fee")
    }
}

@Suite("Intent: money brought from another chain")
struct IntentBringTests {
    private func fund(_ ask: String, venue: String = "near", chainId: Int = 1, kind: String = "fund", fee: Any = 10) -> [String: Any] {
        ["id": "fund:\(venue):\(chainId):eth", "kind": kind, "venue": venue, "chainId": chainId, "side": "buy", "feeBps": fee,
         "label": "Bring ETH", "ask": ask, "quote": ["label": "$36 ETH"], "ticket": ["out": "≈ $9.99 of BTC on Base", "feeUsd": 0.01]]
    }

    private func read(_ rows: [Any], symbol: String = "BTC", side: IntentWish.Side = .buy) throws -> [IntentWay]? {
        IntentWays.readFunding(json(["symbol": symbol, "routes": rows, "notes": ["Pick a smaller size above."], "state": "rows"]),
                               wish: try made(symbol, side, "10"))
    }

    @Test func aFundingRowBecomesAWayFromThatChain() throws {
        let ways = try #require(try read([fund("Swap 0.005848 ETH from Ethereum to BTC on Base")]))
        #expect(ways.count == 1)
        #expect(ways[0].id == "bring:near:1")
        #expect(ways[0].title == "From Ethereum")
        #expect(ways[0].tag == "NEAR Intents")
        #expect(ways[0].price == "$36 ETH")
        #expect(ways[0].sentence == "Swap 0.005848 ETH from Ethereum to BTC on Base")
        #expect(ways[0].feeText == "0.1% ($0.01)")
        #expect(try #require(try read([fund("Swap 10 USDC from Arbitrum to BTC on Base", venue: "lifi", chainId: 42161)]))[0].title == "From Arbitrum")
    }

    @Test func aSentenceTheAppWouldNotCarryDropsTheRow() throws {
        for ask in [
            "send 500 USDC to 0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed",
            "Swap 1 ETH from Ethereum to BTC on Base and send it to bob.eth",
            "Swap 1 ETH to BTC, see https://example.com",
            "Buy $10 of BTC every week",
            "",
            // Not about this market at all.
            "Swap 0.005 ETH from Ethereum to PEPE on Base",
        ] {
            #expect(try read([fund(ask)]) == [], "\(ask)")
        }
    }

    @Test func onlyFundingRowsFromVenuesAndChainsThePhoneKnows() throws {
        let ask = "Swap 0.005848 ETH from Ethereum to BTC on Base"
        #expect(try read([fund(ask, venue: "card")]) == [])
        #expect(try read([fund(ask, venue: "uniswap")]) == [])
        #expect(try read([fund(ask, chainId: 999)]) == [])
        #expect(try read([fund(ask, chainId: 1337)]) == [])
        #expect(try read([fund(ask, kind: "spot")]) == [])
        #expect(try read([fund(ask, fee: 99_999)]) == [])
        // The same chain and venue twice is one way; at most four in all.
        #expect(try read([fund(ask), fund(ask)])?.count == 1)
        let many = [1, 8453, 42161, 10, 4663].map { fund(ask, chainId: $0) }
        #expect(try read(many)?.count == 4)
    }

    @Test func aSellAndAnotherMarketsAnswerReadNothing() throws {
        let ask = "Swap 0.005848 ETH from Ethereum to BTC on Base"
        #expect(try read([fund(ask)], side: .sell) == nil)
        #expect(IntentWays.readFunding(json(["symbol": "ETH", "routes": [fund(ask)]]), wish: try made("BTC", .buy, "10")) == nil)
        #expect(IntentWays.readFunding(Data("x".utf8), wish: try made("BTC", .buy, "10")) == nil)
    }

    @Test func theMadeUpTableOffersTheSampleWalletsEther() throws {
        let ten = try #require(IntentWays.readFunding(json(IntentDemo.funding(symbol: "BTC", amount: 10, fixture: "sample")), wish: try made("BTC", .buy, "10")))
        #expect(ten.map(\.id) == ["bring:near:1"])
        #expect(IntentWays.readFunding(json(IntentDemo.funding(symbol: "BTC", amount: 10, fixture: "hostile")), wish: try made("BTC", .buy, "10")) == [])
    }
}

@Suite("Intent: where the wallet stands for each way")
struct IntentPlacedTests {
    private func ways(_ symbol: String, _ side: IntentWish.Side, _ digits: String, last: Double) throws -> (IntentWays, IntentWish) {
        let wish = try made(symbol, side, digits)
        return (try #require(IntentWays.read(table(symbol, wish.dollars, last: last), wish: wish)), wish)
    }

    @Test func aBuyTheWalletCoversIsFirstAndSaysSo() throws {
        let (table, wish) = try ways("BTC", .buy, "10", last: 47_000)
        let placed = table.placed(with: sampleRows, bring: [], wish: wish, price: 47_000)
        #expect(placed.map(\.id) == ["spot:uniswap:8453", "spot:uniswap:1", "spot:uniswap:42161", "perp:hyperliquid:1337"])
        #expect(placed[0].standing == .covered(held: "12.50"))
        #expect(placed[0].standingText(need: 10) == "You hold 12.50 USDC here")
        #expect(placed[1].standing == .missing)
        #expect(placed[1].standingText(need: 10) == "No USDC on Ethereum yet")
        #expect(placed[3].standing == .unknown)
        #expect(placed[3].standingText(need: 10) == "Uses the dollars on your Hyperliquid account")
    }

    @Test func aBuyLargerThanTheDollarsThereSaysHowMuchIsThere() throws {
        let (table, wish) = try ways("BTC", .buy, "40", last: 47_000)
        let placed = table.placed(with: sampleRows, bring: [], wish: wish, price: 47_000)
        #expect(placed[0].standing == .short(held: "12.50", worthUsd: 12.5))
        #expect(placed[0].standingText(need: 40) == "You hold 12.50 USDC here, under $40.00")
        #expect(!placed.contains { $0.isCovered })
    }

    @Test func moneyFromAnotherChainSitsAfterWhatIsCoveredAndBeforeTheRest() throws {
        let (table, wish) = try ways("BTC", .buy, "10", last: 47_000)
        let bring = try #require(IntentWays.readFunding(json(IntentDemo.funding(symbol: "BTC", amount: 10, fixture: "sample")), wish: wish))
        let placed = table.placed(with: sampleRows, bring: bring, wish: wish, price: 47_000)
        #expect(placed.map(\.id) == ["spot:uniswap:8453", "bring:near:1", "spot:uniswap:1", "spot:uniswap:42161", "perp:hyperliquid:1337"])
        // Nothing covered: the money that can be brought leads.
        let (large, forty) = try ways("BTC", .buy, "40", last: 47_000)
        #expect(large.placed(with: sampleRows, bring: bring, wish: forty, price: 47_000).first?.id == "bring:near:1")
    }

    @Test func withNoWalletReadNothingIsClaimed() throws {
        let (table, wish) = try ways("BTC", .buy, "10", last: 47_000)
        let placed = table.placed(with: nil, bring: [], wish: wish, price: 47_000)
        #expect(placed.map(\.id) == table.ways.map(\.id), "the site's own order")
        #expect(placed.allSatisfy { $0.standing == .unknown })
        #expect(placed[0].standingText(need: 10) == "Spends USDC on Base")
    }

    @Test func aSellCountsOnlyTheMarketItselfOnThatChain() throws {
        // Slice 2: on Base, bitcoin IS cbBTC. A way stands on that token, by that name.
        let rows = sampleRows + [row("cbBTC", "Base", 8453, "0.001000", 47.0)]
        let (table, wish) = try ways("BTC", .sell, "25", last: 47_000)
        let placed = table.placed(with: rows, bring: [], wish: wish, price: 47_000)
        #expect(placed[0].id == "spot:uniswap:8453")
        #expect(placed[0].standing == .covered(held: "0.001000"))
        #expect(placed[0].standingText(need: 25) == "You hold 0.001000 cbBTC here")
        #expect(placed[1].standingText(need: 25) == "No cbBTC on Ethereum yet")
        // A token that only shares the ticker (its value is nowhere near the chart's price)
        // is not counted as the market.
        let lookalike = sampleRows + [row("cbBTC", "Base", 8453, "500", 3.0)]
        #expect(table.placed(with: lookalike, bring: [], wish: wish, price: 47_000)[0].standing == .missing)
        // A token named plain "BTC" on Base is not what the way on Base sells, whatever it is worth.
        let bare = sampleRows + [row("BTC", "Base", 8453, "0.001000", 47.0)]
        #expect(table.placed(with: bare, bring: [], wish: wish, price: 47_000)[0].standing == .missing)
    }

    @Test func aStockBuySpendsTheDollarTokenOnRobinhoodChain() throws {
        let (table, wish) = try ways("AAPL", .buy, "10", last: 342)
        let none = table.placed(with: sampleRows, bring: [], wish: wish, price: 342)
        #expect(none[0].standingText(need: 10) == "No USDG on Robinhood Chain yet")
        let rows = sampleRows + [row("USDG", "Robinhood Chain", 4663, "25.00", 25)]
        #expect(table.placed(with: rows, bring: [], wish: wish, price: 342)[0].standingText(need: 10) == "You hold 25.00 USDG here")
    }
}

// MARK: - The client and the store

/// A transport that answers from a closure and keeps what it was asked.
private final class FakeSite: IntentTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var kept: [URLRequest] = []
    private let answer: @Sendable (URLRequest, Int) throws -> (Data, Int)

    init(_ answer: @escaping @Sendable (URLRequest, Int) throws -> (Data, Int)) { self.answer = answer }

    var requests: [URLRequest] { lock.lock(); defer { lock.unlock() }; return kept }
    var paths: [String] { requests.compactMap { $0.url?.path } }

    func get(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let turn: Int = { lock.lock(); defer { lock.unlock() }; kept.append(request); return kept.count }()
        let (data, status) = try answer(request, turn)
        return (data, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!)
    }
}

private let stranger = "0x52908400098527886E0F7030069857D2E4169EE7"

private func items(_ url: URL?) -> [String: String] {
    var out: [String: String] = [:]
    for item in URLComponents(url: url ?? Site.base, resolvingAgainstBaseURL: false)?.queryItems ?? [] { out[item.name] = item.value }
    return out
}

/// Answers both routes from the made-up tables.
private func demoSite(fixture: String = "sample", last: Double = 47_000) -> FakeSite {
    FakeSite { request, _ in
        let query = items(request.url)
        let symbol = query["symbol"] ?? "BTC"
        let amount = Double(query["amount"] ?? "") ?? 50
        if request.url?.path.hasSuffix("/funding") == true {
            return (json(IntentDemo.funding(symbol: symbol, amount: amount, fixture: fixture)), 200)
        }
        return (json(IntentDemo.routes(symbol: symbol, amount: amount, last: last, fixture: fixture)), 200)
    }
}

@Suite("Intent: what leaves the phone")
struct IntentClientTests {
    private let client = IntentClient(base: URL(string: "https://www.pantessa.com")!, transport: FakeSite { _, _ in (Data(), 200) }, madeUpWallet: false)

    @Test func theRouteReadCarriesTheTickerTheSizeAndTheChartsPrice() throws {
        let url = client.routesURL(try made("BTC", .buy, "12.50"), last: 47_662.08)
        #expect(url.host == "www.pantessa.com")
        #expect(url.path == "/api/markets/routes")
        // The digits are the ones the sentence shows ("$12.50"); the site reads them as a number.
        #expect(items(url) == ["symbol": "BTC", "amount": "12.50", "last": "47662.08"])
        // No price on the chart yet: the site uses its own.
        #expect(items(client.routesURL(try made("BTC", .buy, "50"), last: nil)) == ["symbol": "BTC", "amount": "50"])
        #expect(items(client.routesURL(try made("BTC", .buy, "50"), last: .nan))["last"] == nil)
        #expect(items(client.routesURL(try made("BTC", .buy, "50"), last: 0))["last"] == nil)
    }

    @Test func theFundingReadIsForABuyWithAPlainAddress() throws {
        let buy = try made("BTC", .buy, "10")
        let url = try #require(client.fundingURL(buy, address: stranger))
        #expect(url.path == "/api/markets/routes/funding")
        #expect(items(url) == ["symbol": "BTC", "amount": "10", "address": stranger])
        #expect(client.fundingURL(buy, address: nil) == nil)
        #expect(client.fundingURL(buy, address: "bob.eth") == nil)
        #expect(client.fundingURL(buy, address: stranger + "&x=1") == nil)
        #expect(client.fundingURL(try made("BTC", .sell, "10"), address: stranger) == nil)
    }

    @Test func aMadeUpWalletsAddressNeverGoesToTheLiveSite() throws {
        let buy = try made("BTC", .buy, "10")
        let live = IntentClient(transport: IntentLive(), madeUpWallet: true)
        #expect(live.fundingURL(buy, address: stranger) == nil)
        // To a transport that talks to nothing, it may.
        let demo = IntentClient(transport: FakeSite { _, _ in (Data(), 200) }, madeUpWallet: true)
        #expect(demo.fundingURL(buy, address: stranger) != nil)
        #expect(IntentClient(transport: IntentLive(), madeUpWallet: false).fundingURL(buy, address: stranger) != nil)
    }

    @Test func theRequestIsAPlainGetWithNoTokenAndNoCookie() throws {
        let request = IntentClient.request(client.routesURL(try made("BTC", .buy, "50"), last: 47_000))
        #expect(request.httpMethod == "GET")
        #expect(request.httpBody == nil)
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
        #expect(!request.httpShouldHandleCookies)
        #expect(request.timeoutInterval == IntentClient.timeout)
        #expect(request.allHTTPHeaderFields == ["Accept": "application/json"])
    }

    @Test func theLiveTransportRefusesInsideATest() async throws {
        await #expect(throws: IntentFailure.offline) {
            _ = try await IntentLive().get(IntentClient.request(Site.apiBase))
        }
    }

    @Test func statusesBecomeTheStatesThePageDraws() async throws {
        let buy = try made("BTC", .buy, "50")
        func failure(_ status: Int, _ body: String = "{}") async -> IntentFailure? {
            let client = IntentClient(transport: FakeSite { _, _ in (Data(body.utf8), status) }, madeUpWallet: false)
            do { _ = try await client.ways(buy, last: nil); return nil } catch { return error as? IntentFailure }
        }
        #expect(await failure(404, #"{"error":"no venue map"}"#) == .noMarket)
        #expect(await failure(503) == .down)
        #expect(await failure(500) == .down)
        #expect(await failure(429) == .unreadable)
        #expect(await failure(200, "<html>") == .unreadable)
        #expect(await failure(200, #"{"symbol":"ETH","routes":[]}"#) == .unreadable)
        #expect(await failure(200, #"{"symbol":"BTC","routes":[]}"#) == nil)
        func thrown(_ code: URLError.Code) async -> IntentFailure? {
            let client = IntentClient(transport: FakeSite { _, _ in throw URLError(code) }, madeUpWallet: false)
            do { _ = try await client.ways(buy, last: nil); return nil } catch { return error as? IntentFailure }
        }
        #expect(await thrown(.notConnectedToInternet) == .offline)
        #expect(await thrown(.timedOut) == .slow)
        #expect(!IntentFailure.noMarket.canRetry)
        #expect(IntentFailure.offline.canRetry && IntentFailure.down.canRetry && IntentFailure.slow.canRetry)
    }

    @Test func anAnswerTooLargeIsNotRead() async throws {
        let buy = try made("BTC", .buy, "50")
        let padding = String(repeating: " ", count: IntentClient.answerMax)
        let client = IntentClient(transport: FakeSite { _, _ in (Data((#"{"symbol":"BTC","routes":[]}"# + padding).utf8), 200) }, madeUpWallet: false)
        await #expect(throws: IntentFailure.unreadable) { _ = try await client.ways(buy, last: nil) }
    }

    @Test func aFundingReadThatFailsIsSimplyNoRows() async throws {
        let buy = try made("BTC", .buy, "10")
        let down = IntentClient(transport: FakeSite { _, _ in (Data("{}".utf8), 503) }, madeUpWallet: false)
        #expect(await down.funding(buy, address: stranger) == nil)
        let offline = IntentClient(transport: FakeSite { _, _ in throw URLError(.notConnectedToInternet) }, madeUpWallet: false)
        #expect(await offline.funding(buy, address: stranger) == nil)
        // No address: nothing is asked at all.
        let site = demoSite()
        #expect(await IntentClient(transport: site, madeUpWallet: false).funding(buy, address: nil) == nil)
        #expect(site.requests.isEmpty)
    }
}

@MainActor
@Suite("Intent: one look at how a wish gets done")
struct IntentStoreTests {
    private func settle(_ store: IntentStore) async {
        for _ in 0..<400 where store.phase == .loading { try? await Task.sleep(for: .milliseconds(5)) }
    }

    @Test func aLookReadsTheTableAndTheWalletsFunding() async throws {
        let site = demoSite()
        let store = IntentStore(client: IntentClient(transport: site, madeUpWallet: false))
        #expect(store.phase == .idle)
        let buy = try made("BTC", .buy, "10")
        store.look(buy, last: 47_000, address: stranger)
        #expect(store.phase == .loading)
        await settle(store)
        #expect(store.phase == .ready)
        #expect(store.wish == buy)
        #expect(store.ways.ways.first?.id == "spot:uniswap:8453")
        #expect(store.bring.map(\.id) == ["bring:near:1"])
        #expect(Set(site.paths) == ["/api/markets/routes", "/api/markets/routes/funding"])
        #expect(site.requests.count == 2)
    }

    @Test func withNoWalletOnlyTheTableIsRead() async throws {
        let site = demoSite()
        let store = IntentStore(client: IntentClient(transport: site, madeUpWallet: false))
        store.look(try made("BTC", .buy, "10"), last: 47_000, address: nil)
        await settle(store)
        #expect(store.phase == .ready)
        #expect(store.bring.isEmpty)
        #expect(site.paths == ["/api/markets/routes"])
        #expect(site.requests.allSatisfy { !($0.url?.absoluteString.contains("address") ?? true) })
    }

    @Test func aSellNeverAsksForFunding() async throws {
        let site = demoSite()
        let store = IntentStore(client: IntentClient(transport: site, madeUpWallet: false))
        store.look(try made("BTC", .sell, "10"), last: 47_000, address: stranger)
        await settle(store)
        #expect(store.phase == .ready)
        #expect(site.paths == ["/api/markets/routes"])
    }

    @Test func aFailureCanBeTriedAgain() async throws {
        let site = FakeSite { request, turn in
            if turn == 1 { throw URLError(.notConnectedToInternet) }
            return (json(IntentDemo.routes(symbol: "BTC", amount: 10, last: 47_000, fixture: "sample")), 200)
        }
        let store = IntentStore(client: IntentClient(transport: site, madeUpWallet: false))
        store.retry()
        #expect(store.phase == .idle, "nothing to try again yet")
        store.look(try made("BTC", .buy, "10"), last: 47_000, address: nil)
        await settle(store)
        #expect(store.phase == .failed(.offline))
        store.retry()
        await settle(store)
        #expect(store.phase == .ready)
        #expect(store.ways.ways.count == 4)
    }

    @Test func aMarketTheSiteCannotTradeIsNotRetried() async throws {
        let site = FakeSite { _, _ in (Data(#"{"error":"no venue map"}"#.utf8), 404) }
        let store = IntentStore(client: IntentClient(transport: site, madeUpWallet: false))
        store.look(try made("ZZZ", .buy, "10"), last: nil, address: nil)
        await settle(store)
        #expect(store.phase == .failed(.noMarket))
        store.retry()
        #expect(store.phase == .failed(.noMarket))
        #expect(site.requests.count == 1)
    }

    @Test func leavingDropsAnAnswerNobodyWillRead() async throws {
        let site = FakeSite { _, _ in
            Thread.sleep(forTimeInterval: 0.2)
            return (json(IntentDemo.routes(symbol: "BTC", amount: 10, last: 47_000, fixture: "sample")), 200)
        }
        let store = IntentStore(client: IntentClient(transport: site, madeUpWallet: false))
        store.look(try made("BTC", .buy, "10"), last: 47_000, address: nil)
        store.leave()
        #expect(store.phase == .idle)
        #expect(store.wish == nil)
        try await Task.sleep(for: .milliseconds(500))
        #expect(store.phase == .idle)
        #expect(store.ways.ways.isEmpty)
    }

    @Test func aNewLookReplacesTheOldOne() async throws {
        let site = demoSite()
        let store = IntentStore(client: IntentClient(transport: site, madeUpWallet: false))
        store.look(try made("BTC", .buy, "10"), last: 47_000, address: nil)
        let sell = try made("BTC", .sell, "25")
        store.look(sell, last: 47_000, address: nil)
        await settle(store)
        #expect(store.phase == .ready)
        #expect(store.wish == sell)
        #expect(store.ways.ways.first?.sentence == "Sell $25 of cbBTC on Base")
    }
}

@Suite("Intent: where the last step leads")
struct IntentHandOffTests {
    @Test func theSentenceOpensPantessaWithItTypedIn() throws {
        let buy = try made("BTC", .buy, "50")
        let ways = try #require(IntentWays.read(table("BTC", 50, last: 47_000), wish: buy))
        for way in ways.ways {
            let url = Site.ask(way.sentence)
            #expect(url.host == "www.pantessa.com")
            #expect(url.path == "/chat")
            #expect(items(url) == ["prompt": way.sentence])
        }
    }

    @Test func theMadeUpTablesCoverEveryKindOfMarket() throws {
        #expect(IntentWays.read(table("AAPL", 10, last: 342), wish: try made("AAPL", .buy, "10"))?.ways.map(\.id) == ["stock:robinhood:4663"])
        #expect(IntentWays.read(table("BTC", 10, last: 47_000, fixture: "perponly"), wish: try made("BTC", .buy, "10"))?.ways.map(\.id) == ["perp:hyperliquid:1337"])
        let empty = try #require(IntentWays.read(table("BTC", 10, last: 47_000, fixture: "empty"), wish: try made("BTC", .buy, "10")))
        #expect(empty.ways.isEmpty)
        #expect(empty.notes == ["BTC is here to read. Nothing listed here trades it."])
    }
}

// MARK: - Slice 2: the way this iPhone signs itself

@Suite("Intent: the one way signed on this iPhone")
struct IntentInAppTests {
    /// Bitcoin is not a token on these chains. The phone names the wrapped form itself, so
    /// no sentence it composes carries the bare ticker to a chain where "BTC" is another token.
    @Test func bitcoinIsNamedByItsWrappedFormOnEachChain() {
        #expect(IntentChain.token("BTC", on: 8453) == "cbBTC")
        #expect(IntentChain.token("BTC", on: 1) == "cbBTC")
        #expect(IntentChain.token("BTC", on: 42161) == "cbBTC")
        #expect(IntentChain.token("BTC", on: 10) == "WBTC")
        // Every other market is its own ticker, on every chain.
        for market in ["ETH", "SOL", "UNI", "AAPL", "CBBTC", "WBTC"] {
            for chain in [1, 10, 8453, 42161, 4663] { #expect(IntentChain.token(market, on: chain) == market) }
        }
        #expect(IntentChain.forms("BTC") == ["BTC", "CBBTC", "WBTC"])
        #expect(IntentChain.forms("ETH") == ["ETH"])
    }

    @Test func onlyUniswapOnBaseForAPinnedMarketIsSignedHere() throws {
        for side in IntentWish.Side.allCases {
            let wish = try made("BTC", side, "25")
            let ways = try #require(IntentWays.read(try saved("intent-routes-btc"), wish: wish))
            #expect(ways.ways.map(\.inApp) == ["CBBTC", nil, nil, nil])
            #expect(ways.ways.map(\.tag) == ["In the app", nil, nil, "Perp"])
        }
        // A market the phone has no token for: nothing is signed here, on any chain.
        for (symbol, fixture) in [("SOL", "intent-routes-sol"), ("AAPL", "intent-routes-aapl")] {
            let ways = try #require(IntentWays.read(try saved(fixture), wish: try made(symbol, .buy, "50")))
            #expect(ways.ways.allSatisfy { $0.inApp == nil })
        }
        for symbol in ["UNI", "SOL", "AAPL", "DOGE"] {
            let ways = IntentWays.read(table(symbol, 50, last: 100), wish: try made(symbol, .buy, "50"))
            #expect(ways?.ways.allSatisfy { $0.inApp == nil } == true, "\(symbol)")
        }
    }

    /// The row decides nothing about WHAT is signed: the token comes from the phone's own
    /// table for the market on screen, whatever the site's row says.
    @Test func aRowCannotNameTheTokenThatIsSigned() throws {
        let wish = try made("BTC", .buy, "25")
        var row: [String: Any] = ["kind": "spot", "venue": "uniswap", "chainId": 8453, "side": "buy", "feeBps": 20,
                                  "label": "Buy SCAM", "ask": "Buy $25 of SCAM on Base", "token": "0x35c8afb7d3ad01b154a5e8e0f92f31181d101a3d"]
        #expect(IntentWays.way(row, wish: wish)?.inApp == "CBBTC")
        #expect(IntentWays.way(row, wish: wish)?.sentence == "Buy $25 of cbBTC on Base")
        // CoW on Base, Uniswap anywhere else: not signed here.
        row["venue"] = "cow"
        #expect(IntentWays.way(row, wish: wish)?.inApp == nil)
        row["venue"] = "uniswap"
        for chain in [1, 10, 42161] {
            row["chainId"] = chain
            #expect(IntentWays.way(row, wish: wish)?.inApp == nil)
        }
    }

    @Test func everySentenceStillPassesTheAppsOwnRule() throws {
        for side in IntentWish.Side.allCases {
            let wish = try made("BTC", side, "25")
            let ways = try #require(IntentWays.read(try saved("intent-routes-btc"), wish: wish))
            for way in ways.ways {
                #expect(AppAskRule.carried(way.sentence) == way.sentence, "\(way.sentence)")
                #expect(AskSecret.sentence(for: way.sentence) == nil)
            }
        }
    }

    @Test func aSellCountsBitcoinHeldUnderItsWrappedName() throws {
        let rows = sampleRows + [row("cbBTC", "Base", 8453, "0.00027", 12.6), row("WBTC", "Ethereum", 1, "0.001", 46.7)]
        let wish = try made("BTC", .sell, "10")
        let funds = IntentFunds.of(rows, wish: wish, price: 46_685.58)
        #expect(funds.lines.map(\.name) == ["WBTC on Ethereum", "cbBTC on Base"])
        #expect(funds.lines.map(\.covers) == [true, true])
        // The way on Base stands on the cbBTC held there.
        let ways = try #require(IntentWays.read(try saved("intent-routes-btc"), wish: wish))
        let placed = ways.placed(with: rows, bring: [], wish: wish, price: 46_685.58)
        #expect(placed.first?.id == "spot:uniswap:8453")
        #expect(placed.first?.standingText(need: 10) == "You hold 0.00027 cbBTC here")
        // A token that only wears the name (its value disagrees with the chart) is not counted.
        let fake = sampleRows + [row("cbBTC", "Base", 8453, "5", 0.4)]
        #expect(IntentFunds.of(fake, wish: wish, price: 46_685.58).verdict == .nothing)
        // A buy is not paid for with the market itself, under any of its names.
        let buy = IntentFunds.of(rows, wish: try made("BTC", .buy, "10"), price: 46_685.58)
        #expect(!buy.lines.contains { $0.symbol == "cbBTC" || $0.symbol == "WBTC" })
    }

    @Test func theReviewNoteSaysWhatArrives() {
        #expect(IntentWayRowText.note(token: "CBBTC", side: .buy).hasPrefix("You pay USDC on Base and get cbBTC (Coinbase’s wrapped bitcoin)."))
        #expect(IntentWayRowText.note(token: "CBBTC", side: .sell).hasPrefix("You sell cbBTC (Coinbase’s wrapped bitcoin) on Base and get USDC."))
        #expect(IntentWayRowText.note(token: "CBBTC", side: .buy).hasSuffix("Nothing is signed until you confirm."))
    }
}
