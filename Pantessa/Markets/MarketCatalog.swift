import Foundation

struct Market: Decodable, Hashable, Identifiable {
    let symbol: String
    let name: String

    var id: String { symbol }
}

enum MarketKind: String, Decodable {
    case equities, crypto, perps
}

struct MarketSection: Decodable, Identifiable {
    let id: MarketKind
    let title: String
    let rows: [Market]
}

/// The list of markets the site charts. The site has no market-list API (the
/// list is static code there too), so the app ships a copy in `markets.json`.
/// Refresh it with `node Scripts/update-markets.mjs`.
struct MarketCatalog {
    let sections: [MarketSection]

    /// What a new install watches until the person stars their own.
    static let starterWatchlist = ["BTC", "ETH", "SOL", "HYPE", "AAPL", "NVDA", "TSLA", "SPY"]

    static let bundled: MarketCatalog = {
        guard
            let url = Bundle.main.url(forResource: "markets", withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let catalog = try? MarketCatalog(data: data)
        else {
            assertionFailure("markets.json is missing or unreadable")
            return MarketCatalog(sections: [])
        }
        return catalog
    }()

    init(sections: [MarketSection]) {
        self.sections = sections
    }

    init(data: Data) throws {
        struct File: Decodable { let sections: [MarketSection] }
        sections = try JSONDecoder().decode(File.self, from: data).sections
    }

    func section(_ kind: MarketKind) -> [Market] {
        sections.first { $0.id == kind }?.rows ?? []
    }

    /// Every market once, in section order.
    var all: [Market] {
        var seen = Set<String>()
        return sections.flatMap(\.rows).filter { seen.insert($0.symbol).inserted }
    }

    func market(_ symbol: String) -> Market? {
        all.first { $0.symbol == symbol }
    }

    func kind(of symbol: String) -> MarketKind? {
        sections.first { $0.rows.contains { $0.symbol == symbol } }?.id
    }

    /// Symbol matches first (prefix before substring), then name matches.
    func search(_ text: String) -> [Market] {
        let query = text.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return [] }
        let markets = all
        let prefix = markets.filter { $0.symbol.lowercased().hasPrefix(query) }
        let symbol = markets.filter { !$0.symbol.lowercased().hasPrefix(query) && $0.symbol.lowercased().contains(query) }
        let name = markets.filter { !$0.symbol.lowercased().contains(query) && $0.name.lowercased().contains(query) }
        return prefix + symbol + name
    }
}
