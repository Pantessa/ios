import Foundation
import Testing
@testable import Pantessa

@MainActor
struct WatchlistTests {
    private func freshDefaults() -> UserDefaults {
        let name = "watchlist-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private let catalog = MarketCatalog(sections: [
        MarketSection(id: .crypto, title: "Crypto", rows: [
            Market(symbol: "BTC", name: "Bitcoin"), Market(symbol: "ETH", name: "Ethereum"),
        ]),
    ])

    @Test func decodesTheSiteResponseAndIgnoresWhatItDoesNotUse() throws {
        let json = #"{"lists":[{"id":"a1","owner":"0xabc","name":"Majors","slug":null,"symbols":["BTC","SKY"],"sections":[{"name":"Coins","symbols":["BTC"]}],"isPublic":false,"forkOf":null,"createdAt":"2026-11-30T10:00:00.000Z"}]}"#
        let lists = try JSONDecoder().decode(WatchlistsResponse.self, from: Data(json.utf8)).lists
        #expect(lists == [AccountWatchlist(id: "a1", name: "Majors", symbols: ["BTC", "SKY"])])
    }

    @Test func aNewInstallShowsThePhoneList() {
        let store = MarketsStore(catalog: catalog, defaults: freshDefaults())
        #expect(store.activeAccountList == nil)
        #expect(store.accountLists.isEmpty)
    }

    @Test func theFirstReadShowsTheFirstAccountListThatHasMarkets() {
        let store = MarketsStore(catalog: catalog, defaults: freshDefaults())
        store.setAccountLists([
            AccountWatchlist(id: "empty", name: "Empty", symbols: []),
            AccountWatchlist(id: "a1", name: "Majors", symbols: ["ETH", "SKY"]),
        ])
        #expect(store.activeAccountList?.id == "a1")
        // In the site's order, and a symbol the bundled list does not name still gets a row.
        #expect(store.watched.map(\.symbol) == ["ETH", "SKY"])
        #expect(store.watched.first?.name == "Ethereum")
    }

    @Test func choosingThePhoneListSticksAcrossReadsAndLaunches() {
        let defaults = freshDefaults()
        let store = MarketsStore(catalog: catalog, defaults: defaults)
        let lists = [AccountWatchlist(id: "a1", name: "Majors", symbols: ["ETH"])]
        store.setAccountLists(lists)
        store.chooseList(MarketsStore.phoneListID)
        store.setAccountLists(lists)
        #expect(store.activeAccountList == nil)

        let relaunched = MarketsStore(catalog: catalog, defaults: defaults)
        #expect(relaunched.accountLists == lists)
        #expect(relaunched.activeAccountList == nil)
    }

    @Test func aChosenListThatWasDeletedFallsBackToAnotherAccountList() {
        let store = MarketsStore(catalog: catalog, defaults: freshDefaults())
        store.setAccountLists([AccountWatchlist(id: "a1", name: "One", symbols: ["BTC"]), AccountWatchlist(id: "b2", name: "Two", symbols: ["ETH"])])
        store.chooseList("b2")
        store.setAccountLists([AccountWatchlist(id: "a1", name: "One", symbols: ["BTC"])])
        #expect(store.activeAccountList?.id == "a1")
    }

    @Test func signingOutGoesBackToThePhoneListAndForgetsTheAccountLists() async {
        let defaults = freshDefaults()
        let store = MarketsStore(catalog: catalog, defaults: defaults)
        store.setAccountLists([AccountWatchlist(id: "a1", name: "Majors", symbols: ["ETH"])])
        await store.loadAccountLists(key: nil)
        #expect(store.accountLists.isEmpty)
        #expect(store.activeAccountList == nil)
        #expect(MarketsStore(catalog: catalog, defaults: defaults).accountLists.isEmpty)
    }
}
