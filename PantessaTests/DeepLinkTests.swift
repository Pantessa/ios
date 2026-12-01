import Foundation
import Testing
@testable import Pantessa

/// Lane extras: where every link the app can receive lands.
struct DeepLinkTests {
    private func link(_ raw: String) -> MarketLink? { URL(string: raw).flatMap(MarketLink.init(url:)) }

    @Test func aTradeLinkOpensTheChart() {
        #expect(link("pantessa://t/eth")?.destination == .chart(symbol: "ETH"))
    }

    @Test func aCalledItLinkOpensTheRecord() {
        #expect(link("pantessa://x/dcinvestor/ETH")?.destination == .record(handle: "dcinvestor", symbol: "ETH"))
        #expect(link("pantessa://x/@DCinvestor/eth")?.destination == .record(handle: "dcinvestor", symbol: "ETH"))
    }

    @Test func webLinksParseTheSamePaths() {
        #expect(link("https://www.pantessa.com/t/BTC")?.destination == .chart(symbol: "BTC"))
        #expect(link("https://pantessa.com/t/btc?ref=abc")?.destination == .chart(symbol: "BTC"))
        #expect(link("https://www.pantessa.com/x/nategeier/SOL")?.destination == .record(handle: "nategeier", symbol: "SOL"))
        #expect(link("https://WWW.PANTESSA.COM/t/ETH")?.destination == .chart(symbol: "ETH"))
    }

    @Test func webLinksElsewhereAreRefused() {
        #expect(link("http://www.pantessa.com/t/ETH") == nil)          // not https
        #expect(link("https://evil.example/t/ETH") == nil)
        #expect(link("https://pantessa.com.evil.example/t/ETH") == nil)
        #expect(link("https://www.pantessa.com/") == nil)
        #expect(link("https://www.pantessa.com/rebrand") == nil)
        #expect(link("https://www.pantessa.com/t/ETH/more") == nil)
        #expect(link("https://www.pantessa.com/x/nategeier") == nil)
    }

    @Test func connectAndPairStayWithTheAccount() {
        #expect(link("pantessa://connect?code=abc&state=x") == nil)
        #expect(link("pantessa://pair?code=ABCD2345") == nil)
        #expect(link("https://www.pantessa.com/connect") == nil)
    }

    @Test func malformedLinksNeverParse() {
        for raw in ["pantessa://", "pantessa:", "pantessa://t", "pantessa://x//ETH", "pantessa://x/a/b/c",
                    "pantessa://x/waytoolonghandle_16/ETH", "pantessa://t/" + String(repeating: "A", count: 21),
                    "pantessa://q/ETH", "mailto:hello@pantessa.com", "pantessa://t/%F0%9F%9A%80"] {
            #expect(link(raw) == nil, "\(raw)")
        }
    }
}

struct KeepLinkedTests {
    private let starter = ["BTC", "ETH", "SOL"]

    @Test func anUntouchedStarterListGetsTheLinkedMarketFirst() {
        #expect(KeepLinked.watchlist(keeping: "LINK", current: starter, starter: starter) == ["LINK", "BTC", "ETH", "SOL"])
    }

    @Test func aShapedListGetsItAtTheEnd() {
        #expect(KeepLinked.watchlist(keeping: "LINK", current: ["SOL", "BTC"], starter: starter) == ["SOL", "BTC", "LINK"])
    }

    @Test func aMarketAlreadyThereChangesNothing() {
        #expect(KeepLinked.watchlist(keeping: "ETH", current: starter, starter: starter) == starter)
    }

    @Test func theRealStarterListIsTheDefault() {
        let starter = MarketCatalog.starterWatchlist
        #expect(KeepLinked.watchlist(keeping: "ZZZ", current: starter).first == "ZZZ")
    }
}
