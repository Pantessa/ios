#if DEBUG
// Apps (2026-12-08): compiled into Debug builds only and reached only from the Wallet tab,
// which exists only while `Features.wallet` is on. A Release build has no apps.
import Foundation

// The apps a wallet can use through Pantessa, the same first-party set the site offers
// (website `lib/home-apps.ts HOME_APPS`). The site's "Pantessa wallet" app is left out:
// on the phone that is the Wallet tab itself.
//
// SLICE 1 READS. An app's page shows what the wallet holds in that app and the sentences
// the site offers for it. Nothing here builds, signs or sends: a sentence is typed into
// the app's own prompt (Ask), which runs what the phone can already do (an ETH and USDC
// swap on Base, behind its review and Face ID) and offers the rest to pantessa.com.

struct WalletApp: Identifiable, Hashable, Sendable {
    /// The app's family on the site (`lib/apps-page.ts APP_FAMILIES`).
    let id: String
    /// Every spelling of the app's slug in the site's directory. Production and the test
    /// database differ on some; the site ignores a slug it does not have.
    let slugs: [String]
    let name: String
    /// One line: what it does here.
    let does: String

    /// The mark in `Assets.xcassets/Apps`, a one-colour template drawn in the text colour.
    var mark: String { "app-\(id)" }

    func owns(slug: String) -> Bool { slugs.contains(slug) }
}

enum AppCatalog {
    /// In the order a person should meet them: where money moves, where it earns, the rest.
    static let all: [WalletApp] = [
        WalletApp(id: "uniswap", slugs: ["uniswap-free"], name: "Uniswap", does: "Swap tokens"),
        WalletApp(id: "cow", slugs: ["cow-free"], name: "CoW Swap", does: "Protected swaps and limit orders"),
        WalletApp(id: "aave", slugs: ["aave", "aave-free"], name: "Aave", does: "Supply, borrow, repay"),
        WalletApp(id: "morpho", slugs: ["morpho-free"], name: "Morpho", does: "Lend on curated markets"),
        WalletApp(id: "lido", slugs: ["lido-free"], name: "Lido", does: "Stake ETH"),
        WalletApp(id: "hyperliquid", slugs: ["hyperliquid-free"], name: "Hyperliquid", does: "Perps, with a stop"),
        WalletApp(id: "robinhood", slugs: ["robinhood-free"], name: "Robinhood Chain", does: "Tokenized stocks"),
        WalletApp(id: "near", slugs: ["near-intents-mcp-yeetful", "near-intents", "near-intents-free"], name: "NEAR Intents", does: "Any chain to any chain"),
        WalletApp(id: "opensea", slugs: ["opensea-free"], name: "OpenSea", does: "NFTs: list, buy, send"),
        WalletApp(id: "snapshot", slugs: ["snapshot-free"], name: "Snapshot", does: "DAO votes, signed by you"),
    ]

    /// On before the person has picked anything.
    static let startingIds = ["uniswap", "cow", "aave"]

    static func app(_ id: String) -> WalletApp? { all.first { $0.id == id } }

    /// The app a slug the site named belongs to.
    static func app(slug: String) -> WalletApp? { all.first { $0.owns(slug: slug) } }
}

/// Which apps are on. Pure: the stored list in, the apps out, always in the catalog's order.
enum AppPicks {
    static let key = "apps.on"

    /// `stored` nil means the person never picked: the starting set. An empty list is a pick.
    static func on(stored: [String]?) -> [WalletApp] {
        let ids = Set(stored ?? AppCatalog.startingIds)
        return AppCatalog.all.filter { ids.contains($0.id) }
    }

    static func toggled(_ id: String, in on: [WalletApp]) -> [WalletApp] {
        guard AppCatalog.app(id) != nil else { return on }
        var ids = Set(on.map(\.id))
        if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
        return AppCatalog.all.filter { ids.contains($0.id) }
    }

    static func read(_ defaults: UserDefaults = .standard) -> [WalletApp] {
        on(stored: defaults.stringArray(forKey: key))
    }

    static func write(_ on: [WalletApp], to defaults: UserDefaults = .standard) {
        defaults.set(on.map(\.id), forKey: key)
    }
}
#endif
