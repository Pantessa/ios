import Foundation

// Squad ios-plan (2026-12-15), lane moves. THE APPS COME TO YOU.
//
// A person should not have to know that Morpho exists, that it is on Base, or what to
// type. The phone knows what the wallet holds and what its recipes can do, so it composes
// the whole sentence, with the real amount, and puts it where the money is.
//
// This file is pure: holdings, positions and offers in, moves out. Nothing here reads the
// network, signs or sends. A move is typed into the prompt (never run); the person reads
// it, can change the amount, and presses Go.
//
// The rules, in one place (`MovesTests` pins each):
//   lend       a holding on Base of a token a recipe lends, worth `leastUsd` or more:
//              "Lend 120 USDC on Morpho". The amount is the holding rounded DOWN.
//   withdraw   a position in an app a recipe can take back: "Withdraw all my USDC from Morpho".
//              On the app's page, where the money is. An app the wallet has money in is
//              listed on the Apps screen even when it is switched off (`appsHeld`).
//   unwrap     WETH on Base, when a recipe unwraps: "Unwrap all my WETH".
//   wrap       never a row. Nobody needs WETH for its own sake, and the swap sheet takes ETH.
//   nothing    another chain, a token no recipe takes, dust, a token that only wears a
//              name, ETH itself (it pays the network fee). No offers: no moves anywhere.
// Nothing here is advice. A move says what CAN be done, in the voice of "Send" and
// "Receive". No "best", no "earn", no rate.

/// One thing the phone can do with what the wallet holds: a whole sentence, ready.
struct Move: Equatable, Hashable, Identifiable, Sendable {
    /// The sentence, in the phone's own words (`PlanWords.sentence`). It is the row's
    /// title and exactly what is typed into the prompt.
    let title: String
    /// The app it goes through: an `AppCatalog` id, or `PlanWish.wrapped`.
    let app: String
    /// The same thing as a wish, made with `PlanWords.wish`.
    let wish: PlanWish

    var id: String { title }

    /// The app's catalog entry, for its mark. Nil for a wrap or an unwrap: the WETH
    /// contract is nobody's app and gets no mark.
    var catalogApp: WalletApp? { AppCatalog.app(app) }

    init(_ verb: PlanWish.Verb, app: String, token: String, amount: PlanWish.Amount) {
        let wish = PlanWords.wish(verb, app: app, token: token, amount: amount)
        self.title = wish.words
        self.app = app
        self.wish = wish
    }
}

/// A token in the wallet, as `Moves` needs it: the name it is shown under, where, and the
/// exact amount (the Wallet tab's row keeps only a short text).
struct MovesHolding: Equatable, Hashable, Sendable {
    /// The Wallet tab's row id for the same holding (`WalletHoldingRow.id`).
    let id: String
    /// Uppercase.
    let symbol: String
    let chainId: Int
    /// Whole units, exact.
    let balance: Decimal
    let valueUsd: Double?
    /// The chain's own coin (ETH on Base).
    var native = false
}

/// Something the wallet can take back from an app.
struct MovesPosition: Equatable, Hashable, Sendable {
    /// An `AppCatalog` id.
    let app: String
    /// Uppercase.
    let token: String

    init(app: String, token: String) {
        self.app = app
        self.token = token.uppercased()
    }
}

enum Moves {
    /// Below this many dollars a holding gets no move: the fee and the bother outweigh it.
    static let leastUsd = 1.0
    /// The most rows one page shows. A page is not a menu.
    static let most = 3

    // MARK: The amount

    /// A balance as the amount a person would type, rounded DOWN, never more than is held:
    /// whole units from a hundred up ("120"), three figures below that ("12.5", "1.95",
    /// "0.00421"). Plain ASCII digits. Nil for nothing, or for less than a millionth.
    static func amount(_ balance: Decimal) -> String? {
        guard balance > 0 else { return nil }
        var places = 0
        if balance < 100 {
            var scaled = balance
            if scaled >= 1 {
                places = 2
                while scaled >= 10 { scaled /= 10; places -= 1 }
            } else {
                places = 2
                while scaled < 1, places < 8 { scaled *= 10; places += 1 }
            }
        }
        var input = balance
        var rounded = Decimal()
        NSDecimalRound(&rounded, &input, min(max(places, 0), 6), .down)
        guard rounded > 0, rounded <= balance else { return nil }
        let text = NSDecimalNumber(decimal: rounded).description(withLocale: Locale(identifier: "en_US_POSIX"))
        guard isAmount(text) else { return nil }
        return text
    }

    /// "120", "0.004": digits, at most one point, a digit on each side of it.
    static func isAmount(_ text: String) -> Bool {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        return (1...2).contains(parts.count)
            && parts.allSatisfy { !$0.isEmpty && $0.unicodeScalars.allSatisfy(StrictASCII.isDigit) }
    }

    // MARK: The holdings

    /// The holdings a move may be made from, read off the wallet's view by the Wallet tab's
    /// own rules: a token that only wears a name is never a row there and is none here.
    /// On Base a token must also sit at the phone's own pinned address for its name.
    static func holdings(in view: WalletView) -> [MovesHolding] {
        var out: [MovesHolding] = []
        for chain in view.chains {
            for holding in chain.holdings {
                guard let symbol = WalletSymbol.clean(holding.symbol)?.uppercased(),
                      WalletSymbol.isGenuine(holding, chainId: chain.id),
                      holding.balance.unicodeScalars.allSatisfy({ StrictASCII.isDigit($0) || $0 == "." }),
                      let balance = Decimal(string: holding.balance, locale: Locale(identifier: "en_US_POSIX")), balance > 0
                else { continue }
                let native = holding.native == true
                if chain.id == WalletChain.base, !native {
                    // The name alone is not the token: "WETH" at any other address is not WETH.
                    guard let pinned = PinnedBase.swapTokens[symbol], !pinned.isNative,
                          StrictASCII.address(holding.address) == pinned.address else { continue }
                }
                out.append(MovesHolding(
                    id: "\(chain.id):\(holding.address.lowercased()):\(holding.symbol)",
                    symbol: symbol, chainId: chain.id, balance: balance, valueUsd: holding.valueUsd, native: native))
            }
        }
        return out
    }

    // MARK: The moves

    /// What can be done with one holding, for that holding's page: lend it, or unwrap it.
    /// Only what spends THIS holding: what sits in an app is on the app's page. At most `most`.
    static func forHolding(_ holding: MovesHolding, offers: [PlanOffer] = PlanRecipes.offers) -> [Move] {
        capped(spend(holding, offers: offers))
    }

    /// The apps the wallet has something to take back from that are not among `on`, in the
    /// catalog's order: money in an app is reason enough to list the app.
    static func appsHeld(_ positions: [MovesPosition], on: [WalletApp], offers: [PlanOffer] = PlanRecipes.offers) -> [WalletApp] {
        let held = Set(positions.filter { !withdraw($0, offers: offers).isEmpty }.map(\.app))
        return AppCatalog.all.filter { held.contains($0.id) && !on.contains($0) }
    }

    /// What can be done through one app, for that app's page: lend what the wallet holds,
    /// then take back what it has there. At most `most`.
    static func forApp(_ app: String, holdings: [MovesHolding], positions: [MovesPosition] = [],
                       offers: [PlanOffer] = PlanRecipes.offers) -> [Move] {
        let mine = offers.filter { $0.app == app }
        guard !mine.isEmpty else { return [] }
        let out = holdings.flatMap { spend($0, offers: mine) }
        let back = positions.filter { $0.app == app }.flatMap { withdraw($0, offers: mine) }
        return capped(out + back)
    }

    /// A holding that leaves the wallet: lent through each app that lends it, or unwrapped.
    private static func spend(_ holding: MovesHolding, offers: [PlanOffer]) -> [Move] {
        // Base only; never the chain's own coin (it pays the fee); never dust or a token
        // with no price.
        guard holding.chainId == WalletChain.base, !holding.native,
              let value = holding.valueUsd, value.isFinite, value >= leastUsd else { return [] }
        var out: [Move] = []
        for offer in offers where offer.tokens.contains(holding.symbol) {
            switch offer.verb {
            case .supply:
                guard let amount = amount(holding.balance) else { continue }
                out.append(Move(.supply, app: offer.app, token: holding.symbol, amount: .exact(amount)))
            case .unwrap:
                out.append(Move(.unwrap, app: offer.app, token: holding.symbol, amount: .all))
            case .wrap, .withdraw:
                continue
            }
        }
        return out
    }

    private static func withdraw(_ position: MovesPosition, offers: [PlanOffer]) -> [Move] {
        offers.contains { $0.verb == .withdraw && $0.app == position.app && $0.tokens.contains(position.token) }
            ? [Move(.withdraw, app: position.app, token: position.token, amount: .all)] : []
    }

    /// Each sentence once, in order, at most `most`.
    private static func capped(_ moves: [Move]) -> [Move] {
        var seen = Set<String>()
        return Array(moves.filter { seen.insert($0.title).inserted }.prefix(most))
    }

    // MARK: Beside the site's sentences

    /// An app's other sentences (the site's, the starters) with the ones a move already
    /// says taken out: beside "Lend 120 USDC on Morpho" the starter "Lend 100 USDC on
    /// Morpho" is the same row with a made-up number.
    static func others(_ asks: [AppAsk], beside moves: [Move]) -> [AppAsk] {
        guard !moves.isEmpty else { return asks }
        let verbs = Set(moves.map(\.wish.verb))
        let titles = Set(moves.map { $0.title.lowercased() })
        return asks.filter { ask in
            let prompt = ask.prompt.lowercased()
            if titles.contains(prompt) { return false }
            return !verbs.contains { verb in said(verb).contains { prompt.hasPrefix($0 + " ") } }
        }
    }

    /// The first words a sentence for this verb starts with.
    private static func said(_ verb: PlanWish.Verb) -> [String] {
        switch verb {
        case .supply: return ["lend", "supply"]
        case .withdraw: return ["withdraw"]
        case .wrap: return ["wrap"]
        case .unwrap: return ["unwrap"]
        }
    }
}

// MARK: - The sentence is the receipt

/// One line of the wallet's activity: a finished plan, or a transfer the site listed.
enum MovesActivityRow: Equatable, Identifiable, Sendable {
    case plan(PlanReceipt)
    case transfer(WalletActivity)

    var id: String {
        switch self {
        case .plan(let receipt): return "plan-\(receipt.id)"
        case .transfer(let item): return item.id
        }
    }
}

enum MovesActivity {
    /// The activity list with the finished plans in it, newest first. A transaction that is
    /// a step of a plan is shown ONCE, as the plan's sentence: the site's line for the same
    /// hash is left out. Receipts are for this wallet only. The site's own order is kept.
    static func rows(receipts: [PlanReceipt], activity: [WalletActivity], wallet: String?) -> [MovesActivityRow] {
        let mine = receipts
            .filter { receipt in wallet.map { receipt.wallet.lowercased() == $0.lowercased() } ?? false }
            .sorted { $0.date > $1.date }
        guard !mine.isEmpty else { return activity.map(MovesActivityRow.transfer) }
        let planned = Set(mine.flatMap(\.hashes).map { $0.lowercased() })
        var waiting = mine[...]
        var out: [MovesActivityRow] = []
        for item in activity where !planned.contains(item.hash.lowercased()) {
            // A transfer with no time keeps its place; plans go above the first older one.
            while let next = waiting.first, item.timestamp > 0, next.date.timeIntervalSince1970 >= TimeInterval(item.timestamp) {
                out.append(.plan(next))
                waiting = waiting.dropFirst()
            }
            out.append(.transfer(item))
        }
        // What is left is older than everything listed. Beside transfers that carry no time
        // at all, the plans lead: they are what this phone did.
        let rest = waiting.map(MovesActivityRow.plan)
        return activity.contains(where: { $0.timestamp > 0 }) ? out + rest : rest + out
    }

    /// The person's own sentence, as one plain line.
    static func title(_ receipt: PlanReceipt) -> String {
        AppText.line(receipt.words, max: 120) ?? AppText.line(receipt.line, max: 120) ?? "A plan"
    }

    /// "Base · Dec 15". The app's name leads ("Morpho · Base · Dec 15") only when the
    /// sentence does not already say it.
    static func detail(_ receipt: PlanReceipt) -> String {
        var parts: [String] = []
        let name = PlanWords.appName(receipt.app)
        if receipt.app != PlanWish.wrapped, !title(receipt).lowercased().contains(name.lowercased()) { parts.append(name) }
        parts.append("Base")
        parts.append(receipt.date.formatted(Date.FormatStyle(locale: Locale(identifier: "en_US"), timeZone: .current).month(.abbreviated).day()))
        return parts.joined(separator: " \u{00B7} ")
    }

    /// Basescan, for the plan's last transaction. Built here from the hash: never a link
    /// anyone sent. Nil unless the hash is a transaction hash.
    static func link(_ receipt: PlanReceipt) -> URL? {
        guard let base = WalletExplorer.transactionBase["Base"], let last = receipt.hashes.last,
              let body = StrictASCII.hexBody(last), body.utf8.count == 64 else { return nil }
        return URL(string: base + "0x" + body)
    }
}
