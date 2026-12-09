import Foundation

// The asset page's trade, slice 1. What the phone keeps of the site's route table, the one
// the site's own asset page shows on its Trade tab:
//
//   GET /api/markets/routes?symbol=&amount=&last=            every venue that can do it
//   GET /api/markets/routes/funding?symbol=&amount=&address=  which chains THIS wallet can pay from
//
// Both are public reads. Neither builds a transaction: a row is a venue, a chain, an
// estimate and a sentence (website `lib/symbol-venues.ts`, `lib/fund-routes.ts`). Nothing
// in an answer can be signed, and nothing here signs.
//
// The answer is still somebody else's text, so the phone keeps very little of it as written:
//   - a venue and a chain are kept only when the phone has them in its OWN table, and are
//     shown under the phone's own names;
//   - a row's title is the phone's own words; the site's `label` is never shown;
//   - the sentence a row hands to pantessa.com is composed HERE from the side, the digits
//     the person typed, the ticker and the phone's own name for the chain. The site's `ask`
//     is used only for a row that brings money from another chain, and only when the app's
//     rule for a sentence somebody else wrote keeps it (`AppAskRule.carried`);
//   - the estimates ("0.001050 BTC", "≈ 0.00003 ETH floor on Base") are shown as one line
//     of plain text each, cleaned and cut. Never a link.
// Pure, so the tests pin all of it.

/// A venue the phone knows by name.
enum IntentVenue: String, Equatable, Sendable, CaseIterable {
    case uniswap, cow, hyperliquid, robinhood, near, lifi

    var name: String {
        switch self {
        case .uniswap: return "Uniswap"
        case .cow: return "CoW Swap"
        case .hyperliquid: return "Hyperliquid"
        case .robinhood: return "Robinhood Chain"
        case .near: return "NEAR Intents"
        case .lifi: return "LiFi"
        }
    }

    /// The app in the phone's own catalog, for its mark. LiFi has none.
    var app: WalletApp? { AppCatalog.app(rawValue) }
}

/// The chains a way can sign on, under the phone's own names.
enum IntentChain {
    static let hyperliquid = 1337
    static let robinhood = 4663

    static func name(_ chainId: Int) -> String? {
        switch chainId {
        case 1: return "Ethereum"
        case 8453: return "Base"
        case 42161: return "Arbitrum"
        case 10: return "Optimism"
        case robinhood: return "Robinhood Chain"
        case hyperliquid: return "Hyperliquid"
        default: return nil
        }
    }

    /// The dollar token a buy spends on a chain (website `primaryStable`), by its ticker.
    static func dollarToken(_ chainId: Int) -> String? {
        switch chainId {
        case 1, 8453, 42161, 10: return "USDC"
        case robinhood: return "USDG"
        default: return nil
        }
    }

    // Slice 2 (2026-12-08). Bitcoin is not a token on these chains: what trades there is a
    // wrapped form. The phone names the form itself, from its own table, because the site's
    // sentence reader takes a ticker as written and on Base's open token lists the ticker
    // "BTC" is somebody else's token (website `lib/swap-exec.ts`, `WRAPPED_FORMS`: the same
    // fact, which the site applies on its panel builds). The table is the site's own order,
    // cbBTC where Uniswap's list has it (Ethereum, Base, Arbitrum), WBTC on Optimism;
    // read 2026-12-08 from https://tokens.uniswap.org.

    /// The token a swap of `market` moves on a chain, as people write it: "cbBTC" for BTC
    /// on Base. Every other market is its own ticker.
    static func token(_ market: String, on chainId: Int) -> String {
        guard market == "BTC" else { return market }
        switch chainId {
        case 1, 8453, 42161: return "cbBTC"
        case 10: return "WBTC"
        default: return market
        }
    }

    /// The tickers a wallet may hold `market` under, capitals: BTC itself and its wrapped forms.
    static func forms(_ market: String) -> Set<String> {
        market == "BTC" ? ["BTC", "CBBTC", "WBTC"] : [market]
    }
}

/// One way the site can do the wish.
struct IntentWay: Equatable, Identifiable, Sendable {
    enum Kind: String, Equatable, Sendable {
        /// A swap at the market on one chain.
        case spot
        /// A tokenized stock on Robinhood Chain.
        case stock
        /// A perp on Hyperliquid: a long or a short, not the coin itself.
        case perp
        /// Money this wallet holds on another chain, brought over and then spent.
        case bring
    }

    /// Where the wallet stands for this way, from the phone's own read of it.
    enum Standing: Equatable, Sendable {
        /// The wallet holds enough of what this way spends, on this chain.
        case covered(held: String)
        /// It holds some, worth less than the size asked for.
        case short(held: String, worthUsd: Double)
        /// It holds none of it on this chain.
        case missing
        /// The phone cannot tell (a perp's collateral sits on the venue; no wallet read yet).
        case unknown
    }

    let id: String
    let kind: Kind
    let venue: IntentVenue
    let chainId: Int
    let chain: String
    /// The site marked this the most token for the same dollars, among spot ways.
    let best: Bool
    /// "0.001050 BTC" · "≈ $49.90 USDC": what comes back, as the site estimates it.
    let out: String?
    /// The least the builder would accept.
    let least: String?
    /// Pantessa's fee in hundredths of a percent, and in dollars at this size.
    let feeBps: Int
    let feeUsd: Double?
    let gas: String?
    /// What the wallet would sign, in the site's words.
    let signs: String?
    /// The venue's price right now ("$47,531"), and what the site says beside it.
    let price: String?
    let priceNote: String?
    /// What this way spends: "USDC" on a buy, the market on a sell. Nil when it is not a
    /// token in the wallet (a perp's collateral).
    let spends: String?
    /// The sentence pantessa.com opens with.
    let sentence: String
    var standing: Standing = .unknown
    /// Slice 2: the token of the phone's own list this way trades (`PinnedBase.chartToken`:
    /// "CBBTC" for BTC), when this iPhone can build, check and sign the way itself. Only
    /// ever Uniswap on Base. Nil: the way ends on pantessa.com.
    var inApp: String? = nil

    /// "Uniswap on Base" · "Robinhood Chain" · "Long on Hyperliquid" · "From Arbitrum".
    var title: String {
        switch kind {
        case .spot: return "\(venue.name) on \(chain)"
        case .stock: return venue.name
        case .perp: return sentence.hasPrefix("Short") ? "Short on Hyperliquid" : "Long on Hyperliquid"
        case .bring: return "From \(chain)"
        }
    }

    /// The quiet word after the title: what kind of way this is, when the title does not say.
    var tag: String? {
        switch kind {
        case .perp: return "Perp"
        case .bring: return venue.name
        case .spot: return inApp == nil ? nil : "In the app"
        case .stock: return nil
        }
    }

    /// "0.2% ($0.10)", "0.1%", "0.25%", "No fee".
    var feeText: String {
        guard feeBps > 0 else { return "No fee" }
        let percent = Double(feeBps) / 100
        var text = String(format: "%.2f", percent)
        if text.hasSuffix("0") { text.removeLast() }
        let dollars = feeUsd.map { " (\(WalletBalanceText.usd($0)))" } ?? ""
        return "\(text)%\(dollars)"
    }

    /// One line under the title: where the wallet stands for this way.
    func standingText(need: Double) -> String? {
        guard let spends else {
            return kind == .perp ? "Uses the dollars on your Hyperliquid account" : nil
        }
        switch standing {
        case .covered(let held): return "You hold \(held) \(spends) here"
        case .short(let held, _): return "You hold \(held) \(spends) here, under \(WalletBalanceText.usd(need))"
        case .missing: return "No \(spends) on \(chain) yet"
        case .unknown: return "Spends \(spends) on \(chain)"
        }
    }

    var isCovered: Bool {
        if case .covered = standing { return true }
        return false
    }
}

/// The site's route table for one wish, as the phone shows it.
struct IntentWays: Equatable, Sendable {
    var ways: [IntentWay] = []
    /// What the site says about this market when it has something a person needs to know
    /// ("SOL lives on Solana…"). At most two lines.
    var notes: [String] = []
    /// Venues whose numbers did not arrive. Their rows are still listed, without estimates.
    var unquoted = false

    static let outMax = 48
    static let lineMax = 96
    static let noteMax = 220
    static let waysMax = 8

    // MARK: Reading the answers

    /// The route table (`RoutesResponse`), for this wish. Nil when it is not the answer
    /// for this market at all.
    static func read(_ data: Data, wish: IntentWish) -> IntentWays? {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              (object["symbol"] as? String)?.uppercased() == wish.symbol,
              let rows = object["routes"] as? [Any] else { return nil }
        var out = IntentWays()
        for case let row as [String: Any] in rows.prefix(64) {
            guard let way = way(row, wish: wish), !out.ways.contains(where: { $0.id == way.id }) else { continue }
            out.ways.append(way)
            if out.ways.count >= waysMax { break }
        }
        out.unquoted = !((object["failed"] as? [Any]) ?? []).isEmpty
        // The site's notes are about every kind of venue. One is worth a person's time
        // only when no swap exists for this market: it then says why.
        if !out.ways.contains(where: { $0.kind == .spot || $0.kind == .stock }) {
            out.notes = notes(object["notes"])
        }
        return out
    }

    /// The wallet's own funding rows (`FundRoutesResponse`): money on another chain that
    /// can be brought over for this buy. The site's notes beside them are written for its
    /// own page ("Pick a smaller size above") and are not read: the phone says where the
    /// wallet stands in its own words (`IntentFunds`).
    static func readFunding(_ data: Data, wish: IntentWish) -> [IntentWay]? {
        guard wish.side == .buy,
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              (object["symbol"] as? String)?.uppercased() == wish.symbol else { return nil }
        var ways: [IntentWay] = []
        for case let row as [String: Any] in ((object["routes"] as? [Any]) ?? []).prefix(16) {
            guard let way = bring(row, wish: wish), !ways.contains(where: { $0.id == way.id }) else { continue }
            ways.append(way)
            if ways.count >= 4 { break }
        }
        return ways
    }

    /// A spot, stock or perp row on the wish's side. Every other kind (a limit order, a
    /// loan, a stake, a stop, a card) is not a buy or a sell at the market: left out.
    static func way(_ row: [String: Any], wish: IntentWish) -> IntentWay? {
        guard let kind = (row["kind"] as? String).flatMap(IntentWay.Kind.init(rawValue:)), kind != .bring,
              let venue = (row["venue"] as? String).flatMap(IntentVenue.init(rawValue:)),
              let chainId = row["chainId"] as? Int, let chain = IntentChain.name(chainId),
              (row["side"] as? String) == (wish.side == .buy ? "buy" : "sell"),
              // A row with no fee, or a fee no venue here charges, is not a row to show.
              let feeBps = fee(row["feeBps"]) else { return nil }
        let sentence: String
        let spends: String?
        var inApp: String?
        switch kind {
        case .spot:
            // A swap is on a chain a wallet holds money on; the venue is the one the site names.
            guard venue == .uniswap || venue == .cow, IntentChain.dollarToken(chainId) != nil,
                  chainId != IntentChain.robinhood else { return nil }
            // The token is named as it is on that chain ("cbBTC" for BTC on Base).
            let token = IntentChain.token(wish.symbol, on: chainId)
            sentence = "\(wish.side.rawValue) \(wish.amountText) of \(token) on \(chain)"
            spends = wish.side == .buy ? IntentChain.dollarToken(chainId) : token
            // The one way this iPhone signs itself: Uniswap on Base, for a market whose
            // token the phone has compiled in.
            if venue == .uniswap, chainId == PinnedBase.chainId { inApp = PinnedBase.chartToken(wish.symbol) }
        case .stock:
            guard venue == .robinhood, chainId == IntentChain.robinhood else { return nil }
            sentence = wish.sentence
            spends = wish.side == .buy ? IntentChain.dollarToken(chainId) : wish.symbol
        case .perp:
            guard venue == .hyperliquid, chainId == IntentChain.hyperliquid else { return nil }
            sentence = "\(wish.side == .buy ? "Long" : "Short") \(wish.amountText) of \(wish.symbol) on Hyperliquid"
            spends = nil
        case .bring:
            return nil
        }
        let ticket = row["ticket"] as? [String: Any]
        let quote = row["quote"] as? [String: Any]
        return IntentWay(
            id: "\(kind.rawValue):\(venue.rawValue):\(chainId)", kind: kind, venue: venue, chainId: chainId, chain: chain,
            best: (row["best"] as? Bool) == true,
            out: text(ticket?["out"], outMax), least: text(ticket?["minOut"], outMax),
            feeBps: feeBps, feeUsd: dollars(ticket?["feeUsd"]),
            gas: text(ticket?["gas"], lineMax), signs: text(ticket?["signs"], lineMax),
            price: text(quote?["label"], 24), priceNote: text(quote?["sub"], lineMax),
            spends: spends, sentence: sentence, inApp: inApp)
    }

    /// A funding row: money on another chain, through NEAR Intents or LiFi. Its sentence
    /// is the site's own (it carries an amount in the token being moved, which the phone
    /// cannot size), so it must pass the app's rule for a sentence it did not write.
    static func bring(_ row: [String: Any], wish: IntentWish) -> IntentWay? {
        guard (row["kind"] as? String) == "fund", (row["side"] as? String) == "buy",
              let venue = (row["venue"] as? String).flatMap(IntentVenue.init(rawValue:)), venue == .near || venue == .lifi,
              let chainId = row["chainId"] as? Int, let chain = IntentChain.name(chainId),
              chainId != IntentChain.hyperliquid, let feeBps = fee(row["feeBps"]),
              let sentence = AppAskRule.carried(TalkText.strip((row["ask"] as? String) ?? "")),
              // It has to be about this market: the ticker is one of its words.
              sentence.uppercased().split(whereSeparator: { !($0.isLetter || $0.isNumber) }).contains(Substring(wish.symbol))
        else { return nil }
        let ticket = row["ticket"] as? [String: Any]
        let quote = row["quote"] as? [String: Any]
        return IntentWay(
            id: "bring:\(venue.rawValue):\(chainId)", kind: .bring, venue: venue, chainId: chainId, chain: chain, best: false,
            out: text(ticket?["out"], lineMax), least: text(ticket?["minOut"], lineMax),
            feeBps: feeBps, feeUsd: dollars(ticket?["feeUsd"]),
            gas: text(ticket?["gas"], lineMax), signs: text(ticket?["signs"], lineMax),
            // "$36 ETH": what the site read in the wallet on that chain.
            price: text(quote?["label"], 24), priceNote: nil, spends: nil, sentence: sentence)
    }

    // MARK: Small readers

    private static func text(_ raw: Any?, _ max: Int) -> String? {
        guard let raw = raw as? String else { return nil }
        let line = TalkText.line(raw, max: max)
        // Never a link, in any spelling, and never the product the phone does not offer.
        guard !line.isEmpty, !line.contains("://"), !line.lowercased().contains("www."),
              !AppAskRule.namesRecurring(line) else { return nil }
        return line
    }

    /// Hundredths of a percent, 0 to 100 (the site's highest is 50). Anything else is nil.
    static let feeMax = 100

    private static func fee(_ raw: Any?) -> Int? {
        guard let bps = raw as? Int, (0...feeMax).contains(bps) else { return nil }
        return bps
    }

    private static func dollars(_ raw: Any?) -> Double? {
        guard let value = (raw as? NSNumber)?.doubleValue, value.isFinite, value >= 0, value < 1_000_000 else { return nil }
        return value
    }

    /// Up to two of the site's notes, each one line. A note about lending or staking is
    /// not about a buy or a sell and is dropped.
    static func notes(_ raw: Any?) -> [String] {
        var out: [String] = []
        for case let note as String in ((raw as? [Any]) ?? []).prefix(8) {
            guard let line = text(note, noteMax) else { continue }
            let lower = line.lowercased()
            if lower.contains("aave") || lower.contains("lido") || lower.contains("card") { continue }
            out.append(line)
            if out.count >= 2 { break }
        }
        return out
    }

    // MARK: With the wallet

    /// The ways in the order the page lists them, each marked with where the wallet stands:
    /// the ones the wallet can pay for now, then money brought from another chain, then
    /// the rest in the site's own order.
    func placed(with rows: [WalletHoldingRow]?, bring: [IntentWay], wish: IntentWish, price: Double?) -> [IntentWay] {
        let marked = ways.map { way -> IntentWay in
            var way = way
            way.standing = Self.standing(of: way, rows: rows, wish: wish, price: price)
            return way
        }
        let covered = marked.filter(\.isCovered)
        let rest = marked.filter { !$0.isCovered }
        return Array((covered + bring + rest).prefix(Self.waysMax))
    }

    static func standing(of way: IntentWay, rows: [WalletHoldingRow]?, wish: IntentWish, price: Double?) -> IntentWay.Standing {
        guard let spends = way.spends, let rows else { return .unknown }
        let held = rows.filter { $0.chainId == way.chainId && $0.symbol.uppercased() == spends.uppercased() }
        // A sell counts only a holding the chart's own price agrees with (`IntentFunds`).
        let funds = IntentFunds.of(held, wish: IntentWish(symbol: wish.side == .sell ? wish.symbol : "", side: wish.side, digits: wish.digits), price: price)
        guard let line = funds.lines.first else { return .missing }
        return line.covers ? .covered(held: line.amount) : .short(held: line.amount, worthUsd: line.valueUsd)
    }
}
