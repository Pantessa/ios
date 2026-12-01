import Foundation

// Wallet tab (2026-12-01): what `GET /api/wallet?address=0x…` answers, the same read
// the site's Wallet panel shows: every chain the site covers, each holding priced,
// and the recent transfers. Public by address; no token is sent with it.
// Decoding is lenient: a field the app does not need may be missing.

struct WalletView: Decodable, Equatable, Sendable {
    let address: String
    let totalUsd: Double
    let chains: [WalletViewChain]
    let activity: [WalletActivity]
    /// Chains whose read did not answer. Their balances are unknown, never zero.
    let failedChains: [String]

    private enum CodingKeys: String, CodingKey { case address, totalUsd, chains, activity, failedChains }

    init(address: String, totalUsd: Double, chains: [WalletViewChain], activity: [WalletActivity] = [], failedChains: [String] = []) {
        self.address = address
        self.totalUsd = totalUsd
        self.chains = chains
        self.activity = activity
        self.failedChains = failedChains
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        address = try c.decode(String.self, forKey: .address)
        totalUsd = try c.decodeIfPresent(Double.self, forKey: .totalUsd) ?? 0
        chains = try c.decode([WalletViewChain].self, forKey: .chains)
        activity = (try? c.decodeIfPresent([WalletActivity].self, forKey: .activity)) ?? []
        failedChains = (try? c.decodeIfPresent([String].self, forKey: .failedChains)) ?? []
    }
}

struct WalletViewChain: Decodable, Equatable, Sendable {
    let id: Int
    let name: String
    let holdings: [WalletHolding]

    private enum CodingKeys: String, CodingKey { case id, name, holdings }

    init(id: Int, name: String, holdings: [WalletHolding]) {
        self.id = id
        self.name = name
        self.holdings = holdings
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        holdings = try c.decodeIfPresent([WalletHolding].self, forKey: .holdings) ?? []
    }
}

struct WalletHolding: Decodable, Equatable, Sendable {
    let symbol: String
    let address: String
    /// Whole units as a decimal string: "0.02109036198732631".
    let balance: String
    let priceUsd: Double?
    let valueUsd: Double?
    let native: Bool?
}

struct WalletActivity: Decodable, Equatable, Sendable, Identifiable {
    let hash: String
    let chain: String
    /// "in", "out" or "self".
    let direction: String
    let asset: String
    let amount: String
    let counterparty: String
    /// Unix seconds, 0 when unknown.
    let timestamp: Int
    let explorerUrl: String?

    var id: String { "\(hash)-\(direction)-\(asset)-\(amount)" }

    /// The explorer page for this transaction, BUILT here from the chain's name and the
    /// hash. The site's own `explorerUrl` is never opened: a link is only ever to one of
    /// the explorers below.
    var link: URL? {
        guard let base = WalletExplorer.transactionBase[chain], let body = StrictASCII.hexBody(hash),
              body.utf8.count == 64 else { return nil }
        return URL(string: base + "0x" + body)
    }

    /// The other side as a short address ("0x2fb9…e574") or a whole one. Anything else
    /// the site might send in its place (a label, a name) is not shown.
    var counterpartyShown: String? {
        if let whole = StrictASCII.address(counterparty) { return WalletAddress.short(whole) }
        let parts = counterparty.components(separatedBy: "…")
        guard parts.count == 2, let head = StrictASCII.hexBody(parts[0]), (2...8).contains(head.utf8.count),
              (2...8).contains(parts[1].utf8.count), parts[1].unicodeScalars.allSatisfy(StrictASCII.isHex) else { return nil }
        return counterparty
    }
}

enum WalletExplorer {
    /// Where a transaction is read, by the chain name the site uses.
    static let transactionBase: [String: String] = [
        "Base": "https://basescan.org/tx/",
        "Ethereum": "https://etherscan.io/tx/",
        "Arbitrum": "https://arbiscan.io/tx/",
        "Optimism": "https://optimistic.etherscan.io/tx/",
        "Robinhood Chain": "https://robinhoodchain.blockscout.com/tx/",
    ]
}

// MARK: - Rows (pure)

/// One line of the wallet tab: a token on a chain.
struct WalletHoldingRow: Hashable, Identifiable, Sendable {
    let id: String
    let symbol: String
    let chain: String
    let chainId: Int
    /// "0.0211", "12.50": rounded down, never more than held.
    let amount: String
    let valueUsd: Double?
}

enum WalletSymbol {
    /// A token's ticker as the site sent it, or nil when it does not read as one. Anyone
    /// can send a wallet a token named like a web address or a sentence; those are never
    /// shown as written.
    static func clean(_ raw: String) -> String? {
        let trimmed = raw.hasPrefix("$") ? String(raw.dropFirst()) : raw
        guard (1...12).contains(trimmed.count),
              trimmed.unicodeScalars.allSatisfy({ StrictASCII.isDigit($0) || (65...90).contains($0.value) || (97...122).contains($0.value) || $0 == "_" || $0 == "-" })
        else { return nil }
        return trimmed
    }

    /// A chain's name: letters, digits and spaces, at most 24. Anything else reads "another chain".
    static func chain(_ raw: String) -> String {
        let ok = (1...24).contains(raw.count) && raw.unicodeScalars.allSatisfy {
            StrictASCII.isDigit($0) || (65...90).contains($0.value) || (97...122).contains($0.value) || $0 == " "
        }
        return ok ? raw : "another chain"
    }

    /// False for a token that wears a name it has no right to: on Base, "USDC" at any
    /// address but the real one; anywhere, "ETH" that is not the chain's own coin.
    static func isGenuine(_ holding: WalletHolding, chainId: Int) -> Bool {
        // Judged by the name as it will be SHOWN: "$USDC" is shown as "USDC", so it must
        // be the real one too (squad ios-act: a row named ETH or USDC on Base gets Send and Swap).
        let symbol = (clean(holding.symbol) ?? holding.symbol).uppercased()
        if symbol == "ETH" { return holding.native == true }
        if chainId == PinnedBase.chainId, let pinned = PinnedBase.token(symbol) {
            return StrictASCII.address(holding.address) == pinned.address
        }
        return true
    }
}

enum WalletHoldingRows {
    /// Below this many dollars a holding is dust: listed under "small balances".
    static let dustUsd = 0.01

    /// Every holding across every chain, richest first. `main` is what the tab shows
    /// at rest; `small` is dust and anything with no price, behind one tap.
    static func split(_ view: WalletView) -> (main: [WalletHoldingRow], small: [WalletHoldingRow]) {
        var main: [WalletHoldingRow] = []
        var small: [WalletHoldingRow] = []
        for chain in view.chains {
            for holding in chain.holdings {
                guard let amount = WalletBalanceText.display(holding.balance),
                      let symbol = WalletSymbol.clean(holding.symbol),
                      WalletSymbol.isGenuine(holding, chainId: chain.id) else { continue }
                let row = WalletHoldingRow(
                    id: "\(chain.id):\(holding.address.lowercased()):\(holding.symbol)",
                    symbol: symbol, chain: WalletSymbol.chain(chain.name), chainId: chain.id, amount: amount,
                    valueUsd: holding.valueUsd)
                if let value = holding.valueUsd, value >= dustUsd { main.append(row) } else { small.append(row) }
            }
        }
        let byValue: (WalletHoldingRow, WalletHoldingRow) -> Bool = { a, b in
            if (a.valueUsd ?? -1) != (b.valueUsd ?? -1) { return (a.valueUsd ?? -1) > (b.valueUsd ?? -1) }
            return a.id < b.id
        }
        return (main.sorted(by: byValue), small.sorted(by: byValue))
    }

    /// Dollars per token for the tokens the app can send, read off the view.
    static func sendPrices(_ view: WalletView) -> [String: Double] {
        var out: [String: Double] = [:]
        for chain in view.chains where chain.id == PinnedBase.chainId {
            for holding in chain.holdings {
                if let price = holding.priceUsd, price > 0, price.isFinite, PinnedBase.token(holding.symbol) != nil,
                   WalletSymbol.isGenuine(holding, chainId: chain.id) {
                    out[holding.symbol.uppercased()] = price
                }
            }
        }
        return out
    }
}

enum WalletBalanceText {
    /// A balance string from the site as a short amount, rounded DOWN: two places for
    /// a thousand or more, four from one up, six below one. Nil for zero or unreadable.
    static func display(_ balance: String) -> String? {
        guard let value = Decimal(string: balance, locale: Locale(identifier: "en_US_POSIX")), value > 0 else { return nil }
        let places = value >= 1000 ? 2 : (value >= 1 ? 4 : 6)
        var input = value
        var rounded = Decimal()
        NSDecimalRound(&rounded, &input, places, .down)
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = value >= 1 ? 2 : 0
        formatter.maximumFractionDigits = places
        let text = formatter.string(from: rounded as NSDecimalNumber) ?? "\(rounded)"
        // Smaller than the last place shown: say so instead of "0".
        return rounded == 0 ? "<0.000001" : text
    }

    /// Dollars with cents, always: "$37.30", "$1,204.00", "<$0.01".
    static func usd(_ value: Double) -> String {
        guard value.isFinite else { return "–" }
        if value > 0, value < 0.01 { return "<$0.01" }
        return "$" + Format.number(value, decimals: 2)
    }
}

// MARK: - The read

protocol WalletViewReading: Sendable {
    /// `fresh` skips the site's 45-second cache (right after a send, or a pull to refresh).
    func walletView(address: String, fresh: Bool) async throws -> WalletView
}
