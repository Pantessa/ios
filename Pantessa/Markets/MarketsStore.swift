import Foundation
import Observation

/// Live prices for the markets list, and the person's watchlist.
@MainActor
@Observable
final class MarketsStore {
    private(set) var quotes: [String: Quote] = [:]
    private(set) var sparks: [String: [Double]] = [:]
    private(set) var watchlist: [String]
    private(set) var lastUpdated: Date?
    private(set) var error: APIError?

    let catalog: MarketCatalog
    private let api: APIClient
    private let defaults: UserDefaults
    private static let watchlistKey = "watchlist.v1"
    private static let accountListsKey = "watchlist.account.v1"
    private static let chosenListKey = "watchlist.choice.v1"

    /// The id the list picker uses for the list kept on this iPhone.
    static let phoneListID = "phone"

    /// The connected account's watchlists from pantessa.com, last read. Empty
    /// when signed out. Kept on disk so the list shows before the network answers.
    private(set) var accountLists: [AccountWatchlist]
    /// Which list the Watchlist tab shows: an account list's id, or `phoneListID`.
    /// Nil until the person or the first account read picks one.
    private(set) var chosenList: String?

    init(catalog: MarketCatalog = .bundled, api: APIClient = .shared, defaults: UserDefaults = .standard) {
        self.catalog = catalog
        self.api = api
        self.defaults = defaults
        watchlist = defaults.stringArray(forKey: Self.watchlistKey) ?? MarketCatalog.starterWatchlist
        accountLists = defaults.data(forKey: Self.accountListsKey)
            .flatMap { try? JSONDecoder().decode([AccountWatchlist].self, from: $0) } ?? []
        chosenList = defaults.string(forKey: Self.chosenListKey)
        foundNames = defaults.dictionary(forKey: Self.foundNamesKey) as? [String: String] ?? [:]
    }

    // MARK: Watchlist

    /// The account list on screen, or nil when the phone's own list is.
    var activeAccountList: AccountWatchlist? {
        guard let chosenList else { return nil }
        return accountLists.first { $0.id == chosenList }
    }

    var watched: [Market] {
        if let list = activeAccountList {
            // The site charts more than the bundled list names (any Hyperliquid
            // listing), so a symbol the catalog does not know still gets a row.
            return list.symbols.map(market(for:))
        }
        // The phone's own list keeps a symbol the bundled list does not name
        // (one found by live search), the same way.
        return watchlist.map(market(for:))
    }

    /// The catalog's market, else one live search found (with its remembered
    /// name), else the symbol standing as its own name.
    func market(for symbol: String) -> Market {
        catalog.market(symbol) ?? Market(symbol: symbol, name: foundNames[symbol] ?? symbol)
    }

    /// Names of markets found outside the bundled list, kept across launches.
    private(set) var foundNames: [String: String] = [:]
    private static let foundNamesKey = "markets.found.v1"

    /// Remembers a market live search found, so its row keeps its name.
    func remember(_ market: Market) {
        guard catalog.market(market.symbol) == nil, market.name != market.symbol else { return }
        foundNames[market.symbol] = market.name
        defaults.set(foundNames, forKey: Self.foundNamesKey)
    }

    func chooseList(_ id: String) {
        chosenList = id
        defaults.set(id, forKey: Self.chosenListKey)
    }

    /// Reads the account's watchlists. With no key (signed out) it forgets them
    /// and goes back to the phone's list. Returns the error, if any, so the
    /// caller can act on a 401; the last good lists stay on screen.
    @discardableResult
    func loadAccountLists(key: String?) async -> APIError? {
        guard let key else {
            clearAccountLists()
            return nil
        }
        do {
            setAccountLists(try await api.watchlists(key: key))
            return nil
        } catch is CancellationError {
            return nil
        } catch let apiError as APIError {
            if apiError == .unauthorized { setAccountLists([]) }
            return apiError
        } catch {
            return .offline
        }
    }

    /// Signed out: forget the account's lists and go back to the phone's own.
    func clearAccountLists() {
        setAccountLists([])
        chosenList = nil
        defaults.removeObject(forKey: Self.chosenListKey)
    }

    /// Keeps the lists and settles the choice: the first read picks the
    /// account's first list that has markets; a chosen list that is gone falls
    /// back the same way; "On this iPhone" stays chosen.
    func setAccountLists(_ lists: [AccountWatchlist]) {
        accountLists = lists
        if let data = try? JSONEncoder().encode(lists) {
            defaults.set(data, forKey: Self.accountListsKey)
        }
        guard !lists.isEmpty else { return }
        let stillThere = chosenList == Self.phoneListID || lists.contains { $0.id == chosenList }
        if !stillThere, let first = lists.first(where: { !$0.symbols.isEmpty }) ?? lists.first {
            chooseList(first.id)
        }
    }

    func isWatched(_ symbol: String) -> Bool {
        watchlist.contains(symbol)
    }

    func toggleWatch(_ symbol: String) {
        if let index = watchlist.firstIndex(of: symbol) {
            watchlist.remove(at: index)
        } else {
            watchlist.append(symbol)
        }
        defaults.set(watchlist, forKey: Self.watchlistKey)
    }

    /// Replaces the phone's own list in one go (first-run tile picker, lane onboarding).
    func setWatchlist(_ symbols: [String]) {
        watchlist = symbols
        defaults.set(watchlist, forKey: Self.watchlistKey)
    }

    func moveWatched(from source: IndexSet, to destination: Int) {
        var symbols = watched.map(\.symbol)
        symbols.move(fromOffsets: source, toOffset: destination)
        watchlist = symbols
        defaults.set(watchlist, forKey: Self.watchlistKey)
    }

    func removeWatched(at offsets: IndexSet) {
        var symbols = watched.map(\.symbol)
        symbols.remove(atOffsets: offsets)
        watchlist = symbols
        defaults.set(watchlist, forKey: Self.watchlistKey)
    }

    // MARK: Prices

    /// Re-reads prices for `symbols`. Keeps the last good prices on a failure.
    func refresh(_ symbols: [String]) async {
        guard !symbols.isEmpty else { return }
        do {
            let fresh = try await api.quotes(for: symbols)
            quotes.merge(fresh) { _, new in new }
            lastUpdated = Date()
            error = nil
        } catch is CancellationError {
            return
        } catch let apiError as APIError {
            error = apiError
        } catch {
            self.error = .offline
        }
    }

    /// Fetches the eight-day sparkline for symbols that do not have one yet.
    func loadSparks(_ symbols: [String]) async {
        let missing = symbols.filter { sparks[$0] == nil }
        guard !missing.isEmpty else { return }
        if let fresh = try? await api.sparks(for: missing) {
            sparks.merge(fresh) { _, new in new }
        }
    }

    /// Polls prices for `symbols` every 20 seconds until the task is cancelled.
    func poll(_ symbols: [String]) async {
        while !Task.isCancelled {
            await refresh(symbols)
            try? await Task.sleep(for: .seconds(20))
        }
    }
}
