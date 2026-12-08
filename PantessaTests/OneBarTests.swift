import Foundation
import Testing
@testable import Pantessa

// Squad ios-seamless, lane one-bar. The one bar's rule is the site's
// (`lib/symbol-search.ts searchScore` and `searchIntent`, read on origin/main 2026-12-08).
// The examples in `theSitesOwnExamples` are the site's own pins
// (`scripts/symbol-search-pins.ts`, MARKETS and ASKS), run against a small list that holds
// the markets those examples name. Nothing here touches the network.

/// The markets the site's examples name, with the site's names for them.
private let listed: [Market] = [
    Market(symbol: "BTC", name: "Bitcoin"),
    Market(symbol: "ETH", name: "Ethereum"),
    Market(symbol: "ETHFI", name: "ether.fi"),
    Market(symbol: "SOL", name: "Solana"),
    Market(symbol: "SOFI", name: "SoFi Technologies"),
    Market(symbol: "SUI", name: "Sui"),
    Market(symbol: "AAPL", name: "Apple"),
    Market(symbol: "NVDA", name: "NVIDIA"),
    Market(symbol: "BBY", name: "Best Buy"),
    Market(symbol: "NDX", name: "Nasdaq 100"),
    Market(symbol: "SP500", name: "S&P 500"),
    Market(symbol: "SPY", name: "SPDR S&P 500 ETF Trust"),
    Market(symbol: "GOLD", name: "Gold"),
    Market(symbol: "US10Y", name: "US 10Y Treasury Yield"),
    Market(symbol: "MSFT", name: "Microsoft"),
]

private let catalog = MarketCatalog(sections: [MarketSection(id: .crypto, title: "All", rows: listed)])

private func hits(_ text: String) -> [Market] { OneBar.matches(text, in: listed) }
private func intent(_ text: String) -> SearchIntent { OneBar.intent(text, hits: hits(text)) }
private func reading(_ text: String, _ looked: OneBar.Looked = .none) -> OneBar.Reading {
    OneBar.reading(text, bundled: hits(text), looked: looked)
}

@Suite struct OneBarScore {
    @Test func theSitesLadder() {
        // Exact symbol, exact name, symbol prefix (shorter is closer), name prefix, a word
        // start inside the name, inside the name, inside the symbol, nothing.
        #expect(OneBar.score(symbol: "ETH", name: "Ethereum", query: "eth") == 100)
        #expect(OneBar.score(symbol: "ETH", name: "Ethereum", query: "ETH") == 100)
        #expect(OneBar.score(symbol: "ETH", name: "Ethereum", query: "$eth") == 100)
        #expect(OneBar.score(symbol: "AAPL", name: "Apple", query: "apple") == 92)
        #expect(OneBar.score(symbol: "SOL", name: "Solana", query: "so") == 79)
        #expect(OneBar.score(symbol: "SOFI", name: "SoFi Technologies", query: "so") == 78)
        #expect(OneBar.score(symbol: "FARTCOIN1000X", name: "x", query: "fa") == 71)
        #expect(OneBar.score(symbol: "NVDA", name: "NVIDIA", query: "nvi") == 66)
        #expect(OneBar.score(symbol: "SPY", name: "SPDR S&P 500 ETF Trust", query: "s&p 500") == 56)
        #expect(OneBar.score(symbol: "MSFT", name: "Microsoft", query: "soft") == 40)
        #expect(OneBar.score(symbol: "MSFT", name: "Microsoft", query: "sf") == 30)
        #expect(OneBar.score(symbol: "MSFT", name: "Microsoft", query: "so") == 0)
        #expect(OneBar.score(symbol: "ETH", name: "Ethereum", query: "   ") == 0)
        #expect(OneBar.score(symbol: "ETH", name: "Ethereum", query: "$") == 0)
    }

    @Test func foldingIsTheSites() {
        #expect(OneBar.fold("  S&P 500 ") == "s&p 500")
        #expect(OneBar.fold("ether.fi") == "ether fi")
        #expect(OneBar.fold("iShares 0-3 Month") == "ishares 0 3 month")
        #expect(OneBar.fold("?!") == "")
    }

    @Test func theBestMatchIsFirst() {
        // The exact ticker beats a longer one; a short prefix prefers the shorter symbol.
        #expect(hits("eth").map(\.symbol) == ["ETH", "ETHFI"])
        #expect(hits("so").prefix(2).map(\.symbol) == ["SOL", "SOFI"])
        #expect(hits("apple").first?.symbol == "AAPL")
        #expect(hits("bitcoin").first?.symbol == "BTC")
        #expect(hits("   ").isEmpty)
        #expect(hits("zzzzqq").isEmpty)
    }

    @Test func textOverFortyCharactersNamesNoMarket() {
        let name = "Forty Characters Of Market Name Exactly!"
        #expect(name.count == 40)
        let long = [Market(symbol: "LONGNAME", name: name)]
        #expect(OneBar.matches(name, in: long).map(\.symbol) == ["LONGNAME"])
        #expect(OneBar.matches(name + "!", in: long).isEmpty)
        // So it is a question, whatever it starts with.
        #expect(OneBar.intent(name + "!", hits: OneBar.matches(name + "!", in: long)) == .ask)
        let sentence = "ethereum and bitcoin and solana all at once"
        #expect(sentence.count > 40)
        #expect(hits(sentence).isEmpty)
        #expect(intent(sentence) == .ask)
    }
}

@Suite struct OneBarIntent {
    @Test func theSitesOwnExamples() {
        let markets = ["b", "bt", "btc", "$eth", "apple", "nasdaq 100", "nasdaq", "s&p 500", "gold", "treasury"]
        let asks = ["buy eth", "buy $5 of eth", "swap 10 usdc to sol", "why is sol up", "what is moving bitcoin", "eth?",
                    "long btc 2x", "show me the eth chart", "eth price today", "zzzzqq", "is nvda a buy"]
        for text in markets { #expect(intent(text) == .market, "\(text) names a market") }
        for text in asks { #expect(intent(text) == .ask, "\(text) is a question") }
    }

    @Test func caseOneFewerThanTwoCharactersIsAMarket() {
        #expect(intent("") == .market)
        #expect(intent("e") == .market)
        #expect(intent("?") == .market)
        #expect(intent(" z ") == .market)
        #expect(!OneBar.canAsk("e"))
        #expect(OneBar.canAsk("et"))
    }

    @Test func caseTwoNoMatchOrAQuestionMarkIsAnAsk() {
        #expect(hits("zzzzqq").isEmpty)
        #expect(intent("zzzzqq") == .ask)
        // ETH matches, and the question mark still wins.
        #expect(!hits("eth?").isEmpty)
        #expect(intent("eth?") == .ask)
        #expect(intent("bitcoin?") == .ask)
    }

    @Test func caseThreeOneWordWithAMatchIsAMarket() {
        // "buy" is a verb, and alone it still names Best Buy; "sui" is a market, not a verb.
        #expect(intent("buy") == .market)
        #expect(intent("sui") == .market)
        #expect(intent("soft") == .market)
        #expect(intent("BTC") == .market)
    }

    @Test func caseFourAVerbOrAQuestionWordFirstIsAnAsk() {
        for lead in OneBar.askLead {
            #expect(OneBar.intent("\(lead) bitcoin", hits: [Market(symbol: "BTC", name: "Bitcoin")]) == .ask, "\(lead) opens a sentence")
        }
        #expect(OneBar.askLead.count == 50)
        #expect(intent("Buy Bitcoin") == .ask)
        #expect(intent("WHY bitcoin") == .ask)
        // Not a lead: a market's own first word.
        #expect(!OneBar.askLead.contains("sui"))
        #expect(!OneBar.askLead.contains("gold"))
    }

    @Test func caseFiveSeveralWordsAreAMarketOnlyWhileTheyStartAName() {
        #expect(intent("nasdaq 100") == .market)      // the exact name
        #expect(intent("nasdaq 1") == .market)        // its start
        #expect(intent("s&p 5") == .market)           // a name prefix, and a word start in SPY's name
        #expect(intent("treasury yield") == .market)  // a word start inside the name
        #expect(intent("best b") == .market)
        // Inside a name but not at a word start (40), so it no longer names it.
        #expect(OneBar.score(symbol: "US10Y", name: "US 10Y Treasury Yield", query: "easury yield") == 40)
        #expect(intent("easury yield") == .ask)
        // Words past the name.
        #expect(intent("eth price today") == .ask)
        #expect(intent("bitcoin news") == .ask)
    }

    @Test func aHalfTypedSymbolNeverFlipsToAsk() {
        // Token first: every step of typing "ETH " keeps the market leading.
        for text in ["e", "et", "eth", "eth ", "ETH", "ETH  "] {
            let read = reading(text)
            #expect(!read.askLeads, "\(text) keeps the market first")
            if text.trimmingCharacters(in: .whitespaces).count >= 2 {
                #expect(read.leading == .market(Market(symbol: "ETH", name: "Ethereum")))
                #expect(read.showsAsk)
            } else {
                #expect(!read.showsAsk)
            }
        }
        // And a sentence that starts with a symbol turns once it stops naming one.
        #expect(!reading("eth").askLeads)
        #expect(reading("eth p").askLeads)
        #expect(reading("eth price today").leading == .ask("eth price today"))
    }
}

@Suite struct OneBarReading {
    @Test func nothingTypedShowsNothing() {
        #expect(reading("") == OneBar.Reading())
        #expect(reading("   ").leading == .nothing)
    }

    @Test func inMarketModeTheMatchesLeadAndAskIsLast() {
        let read = reading("so")
        #expect(read.markets.first?.symbol == "SOL")
        #expect(read.showsAsk && !read.askLeads)
        #expect(read.leading == .market(Market(symbol: "SOL", name: "Solana")))
    }

    @Test func inAskModeTheAskLeadsAndMatchesFollowQuietly() {
        let read = reading("  eth?  ")
        #expect(read.text == "eth?")
        #expect(read.askLeads)
        #expect(read.leading == .ask("eth?"))
        #expect(read.markets.map(\.symbol) == ["ETH", "ETHFI"])
        // Never a long list under a question.
        let many = (0..<9).map { Market(symbol: "ETH\($0)", name: "Eth \($0)") }
        #expect(OneBar.reading("eth?", bundled: OneBar.matches("eth?", in: many)).markets.count == OneBar.quietMatches)
        // A question nothing matches: the Ask row alone.
        #expect(reading("why is sol up").markets.isEmpty)
        #expect(reading("why is sol up").note == nil)
    }

    @Test func oneCharacterThatStartsNothingHasNoAskRow() {
        let read = reading("9")
        #expect(read.markets.isEmpty && !read.showsAsk && !read.askLeads)
        #expect(read.leading == .nothing)
    }

    // MARK: A ticker the bundled list lacks

    @Test func onlyATickerThatOpensNoSentenceIsLookedUp() {
        #expect(OneBar.lookup("sky", catalog: catalog) == "SKY")
        #expect(OneBar.lookup(" 1000pepe ", catalog: catalog) == "1000PEPE")
        // The bundled list has it.
        #expect(OneBar.lookup("eth", catalog: catalog) == nil)
        // The first word of a question being typed.
        for lead in ["why", "buy", "what", "how", "is", "show", "swap", "WHO"] {
            #expect(OneBar.lookup(lead, catalog: catalog) == nil, "\(lead) is not looked up")
        }
        // Anything with a space, a question mark or a dollar sign is not a ticker.
        for text in ["why is sol up", "sky?", "buy sky", "$sky", "sky-usd", "s"] {
            #expect(OneBar.lookup(text, catalog: catalog) == nil, "\(text) is not looked up")
        }
    }

    @Test func aLookupInFlightHoldsTheMarketFirst() {
        // "SKY" matches nothing bundled. By the site's rule alone that is a question, and
        // the Ask row would lead until the site answered, then jump under the market.
        #expect(intent("sky") == .ask)
        let read = reading("sky", .waiting("SKY"))
        #expect(read.waiting == "SKY")
        #expect(read.showsAsk && !read.askLeads)
        #expect(read.leading == .wait("SKY"))
    }

    @Test func aFoundTickerLeads() {
        let sky = Market(symbol: "SKY", name: "SKY")
        let read = reading("sky", .found(sky))
        #expect(read.markets == [sky])
        #expect(read.leading == .market(sky))
        #expect(read.showsAsk && !read.askLeads)
        // Found beside bundled matches: the exact ticker is first, once.
        let so = Market(symbol: "SO", name: "SO")
        #expect(reading("so", .found(so)).markets.prefix(2).map(\.symbol) == ["SO", "SOL"])
        #expect(reading("eth", .found(Market(symbol: "ETH", name: "Ethereum"))).markets.map(\.symbol) == ["ETH", "ETHFI"])
    }

    @Test func anUnknownTickerBecomesAQuestionAndSaysWhy() {
        let read = reading("xyzq", .unknown("XYZQ"))
        #expect(read.askLeads)
        #expect(read.leading == .ask("xyzq"))
        #expect(read.note == "Pantessa does not chart XYZQ.")
        let failed = reading("xyzq", .failed("No connection."))
        #expect(failed.askLeads)
        #expect(failed.note == "No connection.")
        // With bundled matches there is nothing to explain.
        #expect(reading("so", .unknown("SO")).note == nil)
    }

    @Test func returnPressedWhileWaitingIsKeptForTheAnswer() {
        let sky = Market(symbol: "SKY", name: "SKY")
        // Return on "sky" before the site has answered.
        #expect(reading("sky", .waiting("SKY")).leading == .wait("SKY"))
        #expect(OneBar.afterWaiting(for: "SKY", leading: .wait("SKY")) == .keepWaiting)
        // It charts SKY: the chart opens. It does not: the word is asked.
        #expect(OneBar.afterWaiting(for: "SKY", leading: reading("sky", .found(sky)).leading) == .open(sky))
        #expect(OneBar.afterWaiting(for: "SKY", leading: reading("sky", .unknown("SKY")).leading) == .ask("sky"))
        #expect(OneBar.afterWaiting(for: "SKY", leading: reading("sky", .failed("No connection.")).leading) == .ask("sky"))
        // Anything typed meanwhile forgets the press: nothing opens or asks by surprise.
        #expect(OneBar.afterWaiting(for: "SKY", leading: reading("skyy", .waiting("SKYY")).leading) == .forget)
        #expect(OneBar.afterWaiting(for: "SKY", leading: reading("sky is up", .none).leading) == .forget)
        #expect(OneBar.afterWaiting(for: "SKY", leading: reading("eth").leading) == .forget)
        #expect(OneBar.afterWaiting(for: "SKY", leading: .nothing) == .forget)
    }

    @Test func anAnswerAboutOtherTextIsNotRead() {
        // The state still holds the answer for "SK" in the frame after "SKY" is typed.
        #expect(OneBar.looked("sky", catalog: catalog, state: .unknown("SK"), subject: "SK") == .waiting("SKY"))
        #expect(OneBar.looked("sky", catalog: catalog, state: .failed("No connection."), subject: "SK") == .waiting("SKY"))
        #expect(OneBar.looked("sky", catalog: catalog, state: .idle, subject: nil) == .waiting("SKY"))
        #expect(OneBar.looked("sky", catalog: catalog, state: .looking("SKY"), subject: "SKY") == .waiting("SKY"))
        #expect(OneBar.looked("sky", catalog: catalog, state: .unknown("SKY"), subject: "SKY") == .unknown("SKY"))
        #expect(OneBar.looked("sky", catalog: catalog, state: .failed("No connection."), subject: "SKY") == .failed("No connection."))
        #expect(OneBar.looked("sky", catalog: catalog, state: .found(Market(symbol: "SKY", name: "SKY")), subject: "SKY")
            == .found(Market(symbol: "SKY", name: "SKY")))
        // Text that is not looked up has no lookup, whatever the state says.
        #expect(OneBar.looked("why is sky up", catalog: catalog, state: .found(Market(symbol: "SKY", name: "SKY")), subject: "SKY") == .none)
        #expect(OneBar.looked("eth", catalog: catalog, state: .unknown("SKY"), subject: "SKY") == .none)
    }
}

/// Counts what the site was asked.
private final class CountingLookup: @unchecked Sendable {
    private let lock = NSLock()
    private var symbols: [String] = []
    var asked: [String] { lock.withLock { symbols } }
    func callAsFunction(_ symbol: String) async throws -> Quote? {
        lock.withLock { symbols.append(symbol) }
        return nil
    }
}

@Suite @MainActor struct OneBarLiveSearch {
    @Test func aQuestionBeingTypedIsNeverSentAnywhere() async {
        let stub = CountingLookup()
        let live = LiveSearch(pause: .zero) { try await stub($0) }
        for text in ["why", "why ", "why is", "why is sol up", "buy", "buy eth", "what", "is", "eth?", "show me the eth chart"] {
            await live.update(text: text, catalog: catalog)
            #expect(live.state == .idle, "\(text) asks nothing")
            #expect(live.subject == nil)
        }
        #expect(stub.asked.isEmpty)
    }

    @Test func theStateSaysWhichSymbolItIsAbout() async {
        let stub = CountingLookup()
        let live = LiveSearch(pause: .zero) { try await stub($0) }
        await live.update(text: "sky", catalog: catalog)
        #expect(live.state == .unknown("SKY"))
        #expect(live.subject == "SKY")
        await live.update(text: "eth", catalog: catalog)
        #expect(live.subject == nil)
    }
}

@Suite struct OneBarLimits {
    @Test func theBarHoldsWhatThePromptReads() {
        // Longer, and the prompt would open with nothing in it.
        #expect(OneBar.longestAsk == AskReader.maxLength)
        #expect(OneBar.placeholder == "Search a market, or ask anything")
    }
}
