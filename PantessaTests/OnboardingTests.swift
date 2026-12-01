import Foundation
import Testing
@testable import Pantessa

struct MarketLinkTests {
    @Test func readsATradeLink() {
        #expect(MarketLink(url: URL(string: "pantessa://t/ETH")!) == MarketLink(url: URL(string: "pantessa://t/eth")!))
        let link = MarketLink(url: URL(string: "pantessa://t/eth")!)
        #expect(link?.symbol == "ETH")
        #expect(link?.handle == nil)
    }

    @Test func readsACalledItLink() {
        let link = MarketLink(url: URL(string: "pantessa://x/nategeier/BTC")!)
        #expect(link?.symbol == "BTC")
        #expect(link?.handle == "nategeier")
        #expect(MarketLink(url: URL(string: "pantessa://x/@nategeier/btc")!)?.handle == "nategeier")
    }

    @Test func leavesConnectAndPairLinksAlone() {
        #expect(MarketLink(url: URL(string: "pantessa://pair?code=ABCD2345")!) == nil)
        #expect(MarketLink(url: URL(string: "pantessa://connect?code=abc&state=x")!) == nil)
    }

    @Test func refusesMalformedLinks() {
        #expect(MarketLink(url: URL(string: "pantessa://t/")!) == nil)
        #expect(MarketLink(url: URL(string: "pantessa://t/ETH/extra")!) == nil)
        #expect(MarketLink(url: URL(string: "pantessa://x/BTC")!) == nil)
        #expect(MarketLink(url: URL(string: "pantessa://x/not-a-handle!/BTC")!) == nil)
        #expect(MarketLink(url: URL(string: "pantessa://t/%3Cscript%3E")!) == nil)
    }
}

struct OnboardingGateTests {
    @Test func aFirstLaunchGetsTheStepsByDefault() {
        #expect(OnboardingGate.flow(hasOnboarded: false, requested: nil, openedByLink: false) == .steps)
        #expect(OnboardingGate.flow(hasOnboarded: false, requested: .a, openedByLink: false) == .a)
        #expect(OnboardingGate.flow(hasOnboarded: false, requested: .steps, openedByLink: false) == .steps)
    }

    @Test func theDebugSwitchPicksTheFlow() {
        #expect(OnboardingGate.flow(hasOnboarded: false, requested: .b, openedByLink: false) == .b)
        #expect(OnboardingGate.flow(hasOnboarded: false, requested: .c, openedByLink: false) == .c)
        #expect(OnboardingGate.flow(hasOnboarded: false, requested: .off, openedByLink: false) == nil)
    }

    @Test func aLinkAlwaysWinsOnAFirstLaunch() {
        #expect(OnboardingGate.flow(hasOnboarded: false, requested: nil, openedByLink: true) == .c)
        #expect(OnboardingGate.flow(hasOnboarded: false, requested: .b, openedByLink: true) == .c)
    }

    @Test func aReturningPersonNeverSeesItAgain() {
        for requested in [nil] + OnboardingFlow.allCases.map(Optional.some) {
            #expect(OnboardingGate.flow(hasOnboarded: true, requested: requested, openedByLink: false) == nil)
            #expect(OnboardingGate.flow(hasOnboarded: true, requested: requested, openedByLink: true) == nil)
        }
    }

    @Test func theFlagIsSetAndCleared() {
        let name = "onboarding-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(!OnboardingGate.hasOnboarded(defaults))
        OnboardingGate.markDone(defaults)
        #expect(OnboardingGate.hasOnboarded(defaults))
        OnboardingGate.reset(defaults)
        #expect(!OnboardingGate.hasOnboarded(defaults))
    }
}

struct StarterTilesTests {
    @Test func eachGroupIsAlphabeticalSoNothingIsRanked() {
        for group in StarterTiles.groups {
            #expect(group.symbols == group.symbols.sorted())
        }
    }

    @Test func onlyKnownMarketsShow() {
        let catalog = MarketCatalog(sections: [
            MarketSection(id: .crypto, title: "Crypto", rows: [Market(symbol: "ETH", name: "Ethereum")]),
        ])
        let groups = StarterTiles.markets(in: catalog)
        #expect(groups.count == 1)
        #expect(groups.first?.markets.map(\.symbol) == ["ETH"])
    }

    @Test func togglingKeepsPickOrder() {
        var picked: [String] = []
        picked = StarterTiles.toggle("SOL", in: picked)
        picked = StarterTiles.toggle("AAPL", in: picked)
        picked = StarterTiles.toggle("BTC", in: picked)
        #expect(picked == ["SOL", "AAPL", "BTC"])
        picked = StarterTiles.toggle("AAPL", in: picked)
        #expect(picked == ["SOL", "BTC"])
    }
}

@MainActor
struct SetWatchlistTests {
    @Test func replacesThePhoneList() {
        let name = "setwatch-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let store = MarketsStore(defaults: defaults)
        store.setWatchlist(["ETH", "AAPL"])
        #expect(store.watchlist == ["ETH", "AAPL"])
        #expect(MarketsStore(defaults: defaults).watchlist == ["ETH", "AAPL"])
    }
}
