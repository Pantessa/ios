import Foundation

/// The first-run flows, and the switch that picks one.
/// steps: the stepped flow (welcome, tiles, account, done), the default.
/// A: pick your tiles. B: bring your account. C: arrive from a link.
enum OnboardingFlow: String, CaseIterable, Equatable {
    case steps, a, b, c, off
}

/// A link that opens one market: `pantessa://t/ETH` opens its chart, and the
/// "Called it" shape `pantessa://x/<handle>/ETH` opens that account's record on
/// that market. The same paths on `https://www.pantessa.com` (or the bare
/// `pantessa.com`) parse too: that is what universal links will deliver once
/// the app has the Associated Domains entitlement (it does not yet).
/// Anything else is not ours to handle here (`Account.open(_:)` keeps
/// `connect` and `pair`).
struct MarketLink: Equatable {
    let symbol: String
    /// The X account whose call the link came from, when it had one.
    let handle: String?

    /// Where the link lands: the chart, or a "Called it" record.
    enum Destination: Equatable {
        case chart(symbol: String)
        case record(handle: String, symbol: String)
    }

    var destination: Destination {
        if let handle { return .record(handle: handle, symbol: symbol) }
        return .chart(symbol: symbol)
    }

    static let webHosts: Set<String> = ["www.pantessa.com", "pantessa.com"]

    init?(url: URL) {
        let scheme = url.scheme?.lowercased()
        let path = url.path.split(separator: "/").map(String.init).filter { !$0.isEmpty }
        let parts: [String]
        switch scheme {
        case "pantessa":
            parts = (url.host.map { [$0] } ?? []) + path
        case "https":
            guard let host = url.host?.lowercased(), Self.webHosts.contains(host) else { return nil }
            parts = path
        default:
            return nil
        }
        guard let kind = parts.first?.lowercased() else { return nil }
        let symbolRaw: String
        switch (kind, parts.count) {
        case ("t", 2):
            symbolRaw = parts[1]
            handle = nil
        case ("x", 3):
            let rawHandle = parts[1].hasPrefix("@") ? String(parts[1].dropFirst()) : parts[1]
            guard rawHandle.range(of: "^[A-Za-z0-9_]{1,15}$", options: .regularExpression) != nil else { return nil }
            handle = rawHandle.lowercased()
            symbolRaw = parts[2]
        default:
            return nil
        }
        let symbol = symbolRaw.uppercased()
        guard symbol.range(of: "^[A-Z0-9.\\-]{1,20}$", options: .regularExpression) != nil else { return nil }
        self.symbol = symbol
    }
}

/// Whether this launch shows a first-run flow, and which.
enum OnboardingGate {
    static let flagKey = "onboarding.done.v1"

    /// - Parameters:
    ///   - hasOnboarded: the person finished or skipped a flow before.
    ///   - requested: the debug switch `-onboarding steps|a|b|c|off`, nil without it.
    ///   - openedByLink: the app was opened by a `t/` or `x/` market link.
    /// - Returns: the flow to show, or nil for none.
    static func flow(hasOnboarded: Bool, requested: OnboardingFlow?, openedByLink: Bool) -> OnboardingFlow? {
        // A market link always goes straight to its chart. The first-run card
        // rides on that only for a first launch.
        if openedByLink { return hasOnboarded ? nil : .c }
        guard !hasOnboarded else { return nil }
        if let requested { return requested == .off ? nil : requested }
        return .steps
    }

    static func hasOnboarded(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: flagKey)
    }

    static func markDone(_ defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: flagKey)
    }

    static func reset(_ defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: flagKey)
        OnboardingSteps.clear(defaults)
    }
}

/// The tiles flow A offers: majors, a few stocks, a few perps. Each group is
/// alphabetical on purpose: the order must not read as a ranking.
enum StarterTiles {
    static let groups: [(title: String, kind: MarketKind, symbols: [String])] = [
        ("Crypto", .crypto, ["BTC", "DOGE", "ETH", "LINK", "SOL", "XRP"]),
        ("Stocks", .equities, ["AAPL", "AMZN", "MSFT", "NVDA", "SPY", "TSLA"]),
        ("Perps", .perps, ["HYPE", "PAXG", "TAO"]),
    ]

    /// The groups with only the symbols this catalog knows.
    static func markets(in catalog: MarketCatalog) -> [(title: String, markets: [Market])] {
        groups.map { group in
            (group.title, group.symbols.compactMap { catalog.market($0) })
        }.filter { !$0.markets.isEmpty }
    }

    /// Toggling a tile: picked tiles keep the order they were picked in.
    static func toggle(_ symbol: String, in picked: [String]) -> [String] {
        picked.contains(symbol) ? picked.filter { $0 != symbol } : picked + [symbol]
    }
}

/// Flow C's "Keep ETH on your watchlist" (lane extras). Someone who still has
/// the untouched starter list came for this market: it goes first, and their
/// other rows stay. Anyone who has shaped their own list gets it at the end.
enum KeepLinked {
    static func watchlist(keeping symbol: String, current: [String], starter: [String] = MarketCatalog.starterWatchlist) -> [String] {
        if current.contains(symbol) { return current }
        return current == starter ? [symbol] + current : current + [symbol]
    }
}
