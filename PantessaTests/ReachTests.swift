import Foundation
import Testing
import UIKit
@testable import Pantessa

/// Squad ios-act, lane reach: the prompt from outside the app. A link, the Home Screen
/// action and the intents all become words to TYPE; none of them can run anything.
struct AskLinkTests {
    private func link(_ raw: String) -> AskLink? { URL(string: raw).flatMap(AskLink.init(url:)) }
    private func text(_ raw: String) -> String? { link(raw)?.text }

    @Test func aSentenceIsTypedIn() {
        #expect(text("pantessa://ask?q=buy%20%245%20of%20ETH") == "buy $5 of ETH")
        #expect(text("pantessa://ask?q=swap%20%241.32%20worth%20of%20ETH%20to%20USDC%20on%20base") == "swap $1.32 worth of ETH to USDC on base")
        #expect(text("PANTESSA://ASK?q=Buy%20%2410%20of%20AAPL") == "Buy $10 of AAPL")
        #expect(text("pantessa://ask/?q=hello") == "hello")
    }

    @Test func noSentenceIsTheBlankPrompt() {
        for raw in ["pantessa://ask", "pantessa://ask/", "pantessa://ask?", "pantessa://ask?q=", "pantessa://ask?q", "pantessa://ask?q=%20%20"] {
            #expect(text(raw) == "", "\(raw)")
        }
    }

    @Test func aPlusIsASpaceAndAnEncodedPlusIsAPlus() {
        #expect(text("pantessa://ask?q=buy+$5+of+ETH") == "buy $5 of ETH")
        #expect(text("pantessa://ask?q=1%2B1") == "1+1")
    }

    @Test func whiteSpaceBecomesOneSpaceAndTheEndsAreTrimmed() {
        // spaces, new lines, a tab, a no-break space, a line separator, an ideographic space
        #expect(text("pantessa://ask?q=%20%20buy%0A%0D%0A%245%09of%C2%A0ETH%E2%80%A8now%E3%80%80please%20") == "buy $5 of ETH now please")
    }

    @Test func controlCharactersAreDropped() {
        #expect(text("pantessa://ask?q=buy%00%20%245%1B%20of%7F%20ETH%C2%85") == "buy $5 of ETH")
        #expect(text("pantessa://ask?q=%00%01%02") == "")
    }

    @Test func invisibleCharactersThatChangeTheLookAreDropped() {
        // right-to-left override, zero-width space, zero-width joiner, byte order mark, word joiner, soft hyphen
        #expect(text("pantessa://ask?q=send%E2%80%AE%205%E2%80%8B%20USDC%E2%80%8D%EF%BB%BF%E2%81%A0%C2%AD") == "send 5 USDC")
        // left-to-right and right-to-left isolates, pop directional isolate
        #expect(text("pantessa://ask?q=%E2%81%A6a%E2%81%A7b%E2%81%A9") == "ab")
        // a private-use character and an unassigned one
        #expect(text("pantessa://ask?q=a%EE%80%80b%F3%B0%80%80c%EF%BF%BFd") == "abcd")
    }

    @Test func plainTextInAnyLanguageIsKept() {
        #expect(text("pantessa://ask?q=compra%205%20%E2%82%AC%20de%20ETH") == "compra 5 € de ETH")
        #expect(text("pantessa://ask?q=%E8%B2%B7%E3%81%86%20ETH") == "買う ETH")
        #expect(text("pantessa://ask?q=what%E2%80%99s%20ETH%20at%3F%20100%25%20%26%20more%20%3D%20%231") == "what’s ETH at? 100% & more = #1")
    }

    @Test func theCapIsThePromptsOwnAndALongSentenceIsRefusedWhole() {
        let limit = AskReader.maxLength
        #expect(limit == 280)
        let fits = String(repeating: "a", count: limit)
        #expect(text("pantessa://ask?q=\(fits)") == fits)
        #expect(text("pantessa://ask?q=%20%20\(fits)%20%0A") == fits)        // counted after cleaning
        #expect(link("pantessa://ask?q=\(fits)a") == nil)                     // never cut to fit
        // A send that would read as complete if the link were cut at the cap: refused, not cut.
        let send = "send 5 USDC to 0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed"
        let padded = send + String(repeating: " x", count: 150)
        #expect(padded.count > limit)
        #expect(AskLink.clean(padded) == nil)
    }

    @Test func aHugeLinkIsNotRead() {
        let big = "pantessa://ask?q=" + String(repeating: "%20", count: 2000)
        #expect(big.utf8.count > AskLink.maxLinkBytes)
        #expect(link(big) == nil)
        let under = "pantessa://ask?q=hi" + String(repeating: "%20", count: 1000)
        #expect(under.utf8.count <= AskLink.maxLinkBytes)
        #expect(text(under) == "hi")
    }

    @Test func anyOtherShapeIsNotAnAskLink() {
        for raw in [
            "pantessa://ask/go?q=buy",              // a path
            "pantessa://ask/run",
            "pantessa://ask?q=a&q=b",               // the sentence twice
            "pantessa://ask?q=buy&go=1",            // a parameter the link does not have
            "pantessa://ask?q=buy&askGo=YES",
            "pantessa://ask?go=1",
            "pantessa://ask?Q=buy",
            "pantessa://ask?prompt=buy",
            "pantessa://ask?q=buy#go",              // a fragment
            "pantessa://ask:80?q=buy",              // a port
            "pantessa://user@ask?q=buy",            // a user
            "pantessa://user:pass@ask?q=buy",
            "pantessa://asking?q=buy",
            "pantessa://ask.evil.example?q=buy",
            "pantessa://t/ask",
            "pantessa:ask?q=buy",                   // no host
            "pantessa:///ask?q=buy",
            "pantessa://?q=buy",
            "https://www.pantessa.com/ask?q=buy",   // only the app's own scheme
            "https://ask?q=buy",
            "http://ask?q=buy",
            "pantessa2://ask?q=buy",
            "pantessa://ask?q=%FF%FE",              // not text at all
        ] {
            #expect(link(raw) == nil, "\(raw)")
        }
    }

    /// The link is nobody else's: not a market link, and not one the account acts on. This
    /// is also all a Release build does with it (it has no ask parser): `Account.open`
    /// starts from `ConnectLink` and returns false.
    @Test func noOtherParserClaimsAnAskLink() throws {
        let url = try #require(URL(string: "pantessa://ask?q=buy%20%245%20of%20ETH"))
        #expect(MarketLink(url: url) == nil)
        #expect(ConnectLink(url: url) == nil)
        // And the links that were there before are not ask links.
        for raw in ["pantessa://t/ETH", "pantessa://x/dcinvestor/ETH", "pantessa://pair?code=ABCD2345", "pantessa://connect?code=abc&state=x"] {
            #expect(link(raw) == nil, "\(raw)")
        }
    }

    @Test func aSentenceMadeIntoALinkComesBackTheSame() throws {
        for sentence in ["buy $5 of ETH", "swap $1.32 worth of ETH to USDC on base", "1+1 = 2 & 100% #1?", "a/b?c=d&q=e", "買う ETH", "what’s up", ""] {
            let url = try #require(AskLink.url(text: sentence))
            #expect(AskLink(url: url)?.text == sentence, "\(sentence)")
        }
        #expect(AskLink.url()?.absoluteString == "pantessa://ask")
        #expect(AskLink.url(text: "  two\n\nlines\u{202E} ")?.absoluteString == "pantessa://ask?q=two%20lines")
        #expect(AskLink.url(text: String(repeating: "a", count: AskReader.maxLength + 1)) == nil)
    }

    /// The link only carries words. Whether they are a trade is the reader's business, and
    /// that happens when a person presses Go, not when a link arrives.
    @Test func aLinkHoldsNothingButText() throws {
        let asked = try #require(link("pantessa://ask?q=send%205%20USDC%20to%200x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed"))
        #expect(asked == AskLink(url: URL(string: "pantessa://ask?q=send+5+USDC+to+0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed")!))
        #expect(Mirror(reflecting: asked).children.map(\.label) == ["text"])
    }
}

/// What the router is asked for. There is no switch any more (one app, 2026-12-08): an
/// ask link always reaches the prompt, in every build.
@MainActor
struct ReachRouterTests {
    private let link = AskLink(url: URL(string: "pantessa://ask?q=buy%20%245%20of%20ETH")!)!

    /// Was `withTheSwitchOffAnAskLinkDoesNothing`: there is no state of the app in which
    /// an ask link does nothing. The words are typed (marked as from outside), never run.
    @Test func anAskLinkAlwaysReachesThePrompt() {
        for tab in [RootView.Tab.markets, .wallet, .links, .about] {
            let router = AppRouter(tab: tab)
            router.open(link)
            #expect(router.ask?.text == "buy $5 of ETH", "\(tab)")
            #expect(router.ask?.fromOutside == true)
            #expect(router.chart == nil)
            #expect(router.wallet == nil)
        }
    }

    /// The prompt is answered at the root, so an ask link leaves the person where they
    /// are: Markets, Wallet, Links or About. Nothing in the router moves.
    @Test func itAnswersWhereThePersonIs() {
        for (from, to) in [(RootView.Tab.markets, RootView.Tab.markets), (.wallet, .wallet), (.links, .links), (.about, .about)] {
            let router = AppRouter(tab: from)
            router.open(link)
            #expect(router.tab == to, "\(from)")
            #expect(router.chart == nil)
            #expect(router.wallet == nil)
        }
    }
}

@MainActor
struct QuickActionTests {
    /// Was `theMenuHasAskOnlyWithTheSwitchOn`: the menu always has the one line.
    @Test func theMenuHasAsk() {
        let items = QuickAction.items()
        #expect(items.count == 1)
        #expect(items.first?.type == QuickAction.askType)
        #expect(items.first?.localizedTitle == "Ask")
        #expect(items.first?.localizedSubtitle == "Type what you want to do")
        #expect(items.first?.userInfo == nil)
    }

    @Test func theActionIsTheBlankPromptAndNothingElse() {
        #expect(QuickAction.request(forType: QuickAction.askType) == .ask(.blank))
        #expect(AskLink.blank.text == "")
        #expect(QuickAction.request(forType: "com.pantessa.app.send") == nil)
        #expect(QuickAction.request(forType: "") == nil)
    }

    /// Was `aPressWithTheSwitchOffLeavesNothingInTheInbox`: a press of ours leaves the blank
    /// prompt in the inbox; a press of anything else is refused and leaves nothing.
    @Test func aPressLeavesTheBlankPromptInTheInbox() {
        _ = ReachInbox.shared.take()
        let other = UIApplicationShortcutItem(type: "com.pantessa.app.send", localizedTitle: "Send")
        #expect(QuickAction.handle(other) == false)
        #expect(ReachInbox.shared.pending == nil)
        let item = UIApplicationShortcutItem(type: QuickAction.askType, localizedTitle: "Ask")
        #expect(QuickAction.handle(item) == true)
        #expect(ReachInbox.shared.take() == .ask(.blank))
        #expect(ReachInbox.shared.pending == nil)
    }
}

@MainActor
struct ReachInboxTests {
    @Test func aRequestIsTakenOnceAndTheNewestWins() {
        let inbox = ReachInbox()
        #expect(inbox.take() == nil)
        inbox.deliver(.ask(.blank))
        inbox.deliver(.chart(symbol: "ETH"))
        #expect(inbox.pending == .chart(symbol: "ETH"))
        #expect(inbox.take() == .chart(symbol: "ETH"))
        #expect(inbox.take() == nil)
        #expect(inbox.pending == nil)
    }

    /// A request is one of two things, and neither can carry a link: nothing left in the
    /// inbox can reach the account, a pair code or the wallet's sign-in return.
    @Test func aRequestIsThePromptOrAChartAndNothingElse() throws {
        let ask = ReachRequest.ask(try #require(AskLink(text: "pantessa://pair?code=ABCD2345")))
        guard case .ask(let link) = ask else { Issue.record("not an ask"); return }
        #expect(link.text == "pantessa://pair?code=ABCD2345")     // only ever words in a field
        #expect(Mirror(reflecting: ReachRequest.chart(symbol: "ETH")).children.count == 1)
    }

    /// A chart request: Markets, on that chart. It asks nothing of the prompt or the wallet.
    @Test func aChartRequestAsksTheRouterForThatChart() {
        for tab in [RootView.Tab.markets, .links, .about] {
            let router = AppRouter(tab: tab)
            router.open(.chart(symbol: "ETH"))
            #expect(router.chart == "ETH")
            #expect(router.tab == .markets)
            #expect(router.ask == nil)
            #expect(router.wallet == nil)
        }
    }

    /// Was `anAskRequestWithTheSwitchOffDoesNothing`: an ask request is what an ask link
    /// is, the words typed into the prompt, over the page the person is on.
    @Test func anAskRequestTypesTheWordsIntoThePrompt() throws {
        let router = AppRouter(tab: .about)
        router.open(.ask(try #require(AskLink(text: "buy $5 of ETH"))))
        #expect(router.ask?.text == "buy $5 of ETH")
        #expect(router.ask?.fromOutside == true)
        #expect(router.tab == .about)
        #expect(router.chart == nil)
        // The Home Screen action: the blank prompt, which carries no words from outside.
        let blank = AppRouter(tab: .wallet)
        blank.open(.ask(.blank))
        #expect(blank.tab == .wallet)
        #expect(blank.ask?.text == "")
        #expect(blank.ask?.fromOutside == false)
    }
}

/// The intents' pure half: each makes one typed request.
struct ReachIntentRequestTests {
    private let catalog = MarketCatalog(sections: [
        MarketSection(id: .crypto, title: "Crypto", rows: [
            Market(symbol: "ETH", name: "Ethereum"), Market(symbol: "BTC", name: "Bitcoin"),
            Market(symbol: "LINK", name: "Chainlink"),
        ]),
        MarketSection(id: .equities, title: "Stocks", rows: [
            Market(symbol: "AAPL", name: "Apple"), Market(symbol: "BRK.B", name: "Berkshire Hathaway"),
            Market(symbol: "GOOGL", name: "Alphabet"), Market(symbol: "GOOG", name: "Alphabet"),
        ]),
        MarketSection(id: .perps, title: "Perps", rows: [Market(symbol: "ETH", name: "Ethereum")]),
    ])

    private func askText(_ sentence: String?) throws -> String? {
        guard case .ask(let link) = try ReachIntentRequest.ask(sentence) else { return nil }
        return link.text
    }

    private func symbol(_ typed: String, in catalog: MarketCatalog) throws -> String? {
        guard case .chart(let symbol) = try ReachIntentRequest.chart(typed, in: catalog) else { return nil }
        return symbol
    }

    /// An intent's sentence gets the same cleaning and the same cap as a link's.
    @Test func askMakesAPromptRequest() throws {
        #expect(try ReachIntentRequest.ask(nil) == .ask(.blank))
        #expect(try ReachIntentRequest.ask("   ") == .ask(.blank))
        #expect(try askText("Buy $5 of ETH\n") == "Buy $5 of ETH")
        #expect(try askText("send\u{202E} 5\u{200B} USDC\t\tto\u{0000} 0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed") == "send 5 USDC to 0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed")
        let sentence = "swap $1.32 worth of ETH to USDC on base"
        #expect(try askText(sentence) == AskLink(url: try #require(AskLink.url(text: sentence)))?.text)
        #expect(throws: ReachIntentError.tooLong) {
            try ReachIntentRequest.ask(String(repeating: "a", count: AskReader.maxLength + 1))
        }
    }

    @Test func aChartIsASymbolTheAppChartsOrItsOneName() throws {
        for typed in ["ETH", "eth", " Eth ", "$ETH", "$eth", "Ethereum", "ethereum", "ETH\n"] {
            #expect(try symbol(typed, in: catalog) == "ETH", "\(typed)")
        }
        #expect(try symbol("brk.b", in: catalog) == "BRK.B")
        #expect(try symbol("apple", in: catalog) == "AAPL")
        #expect(try ReachIntentRequest.chart("btc", in: catalog) == .chart(symbol: "BTC"))
    }

    @Test func anythingElseOpensNothing() {
        for typed in ["", " ", "$", "NOPE", "ETHUSD", "eth usd", "buy ETH", "ETH/../pair", "ETH?x=1", "x/dcinvestor/ETH",
                      "Alphabet",          // two markets have that name: never guess
                      "Ether", "pair", "connect", "ask", "../t/ETH", "pantessa://t/ETH"] {
            #expect(throws: ReachIntentError.noSuchMarket, "\(typed)") {
                try ReachIntentRequest.chart(typed, in: catalog)
            }
        }
    }

    /// Against the list the app ships: every market opens by its symbol, and only by a
    /// symbol the list itself holds (never the typed words).
    @Test func everyBundledMarketOpensBySymbol() throws {
        let bundled = MarketCatalog.bundled
        #expect(bundled.all.count > 100)
        for market in bundled.all {
            #expect(try ReachIntentRequest.chart(market.symbol.lowercased(), in: bundled) == .chart(symbol: market.symbol), "\(market.symbol)")
        }
    }
}
