import Foundation

// What the site says about one wallet in one app: `POST /api/splash`, the read behind the
// site's own apps page. Public by address, no token. The site sends several shapes of card
// (holdings, rows, proposals, NFTs, "nothing yet"); the phone folds them into one: a
// headline, a few rows and the sentences offered.
//
// Everything in a card is the site's text, and some of it is a stranger's (an NFT's name,
// a proposal's title, a token's symbol). It is shown as plain text, cut to one line, and
// never becomes a link. A sentence is carried to the prompt only if `AppAskRule` lets it.

struct AppAsk: Equatable, Identifiable, Sendable {
    let label: String
    /// The sentence typed into the prompt. Never run from here.
    let prompt: String
    var id: String { prompt }
}

struct AppRow: Equatable, Identifiable, Sendable {
    let id: Int
    let label: String
    var value: String?
    var sub: String?
    var tone: Tone?

    enum Tone: String, Sendable { case pos, neg }
}

struct AppTile: Equatable, Identifiable, Sendable {
    let id: String
    /// The app's slug in the site's directory.
    let slug: String
    let title: String
    var subtitle: String?
    /// The figure that leads the card ("$1,204"), and what it counts.
    var headline: String?
    var caption: String?
    /// "Nothing lent on Morpho yet …": a card with nothing in it, or one that failed.
    var message: String?
    var failed = false
    var rows: [AppRow] = []
    var asks: [AppAsk] = []
}

// MARK: - Text from the site

enum AppText {
    /// One line of plain text, at most `max` characters, or nil when nothing is left.
    static func line(_ raw: String?, max: Int = 120) -> String? {
        guard let raw else { return nil }
        let flat = raw.unicodeScalars
            .map { CharacterSet.newlines.contains($0) || CharacterSet.controlCharacters.contains($0) ? " " : String($0) }
            .joined()
            .split(separator: " ", omittingEmptySubsequences: true)
            .joined(separator: " ")
        guard !flat.isEmpty else { return nil }
        return cut(named(flat), max)
    }

    /// The company's former name never reaches a person: the site's own rule for a server's
    /// name (`cleanServerName`), applied to everything it sends.
    private static func named(_ text: String) -> String {
        text.replacingOccurrences(of: "yeetful", with: "Pantessa", options: .caseInsensitive)
    }

    private static func cut(_ flat: String, _ max: Int) -> String {
        flat.count > max ? String(flat.prefix(max - 1)) + "\u{2026}" : flat
    }

    /// A token amount the site sent as a long decimal string: "5.836636564042253" → "5.8366".
    static func amount(_ raw: String) -> String {
        guard let value = Double(raw), value.isFinite, value >= 0 else { return line(raw, max: 24) ?? "" }
        if value == 0 { return "0" }
        if value < 0.0001 { return "<0.0001" }
        return Format.number(value, decimals: value >= 1000 ? 2 : 4)
    }
}

/// Which of the site's sentences the phone carries to its prompt.
enum AppAskRule {
    private static let address = try! NSRegularExpression(pattern: "0x[0-9a-f]{8,}", options: [.caseInsensitive])
    /// A name that could stand for an address or a site: "bob.eth", "example.com".
    private static let name = try! NSRegularExpression(pattern: "[\\p{L}\\p{N}_-]\\.\\p{L}{2,}", options: [.caseInsensitive])
    /// The app does not offer recurring buys, so it does not show the site's words about
    /// them either: not a sentence, not a row, not a card.
    private static let recurring = try! NSRegularExpression(
        pattern: "\\b(dca|dcas|recurring|autopilot|autonomous|auto-?buy|schedule[ds]?|hourly|daily|weekly|monthly|(every|each)\\s+(day|week|month|hour))\\b",
        options: [.caseInsensitive])

    /// The same for a row, a title or a caption, where "daily" alone is innocent
    /// ("rebasing daily"): only the words that name the product.
    private static let recurringNamed = try! NSRegularExpression(
        pattern: "\\b(dca|dcas|recurring|autopilot|auto-?buy)\\b", options: [.caseInsensitive])
    /// A sentence that asks to move something to someone: "pay 5 USDC to bob".
    private static let toSomeone = try! NSRegularExpression(
        pattern: "^\\W*(please\\s+)?(send|transfer|pay)\\b.*\\bto\\b", options: [.caseInsensitive])

    /// Is this sentence or label about a recurring buy?
    static func isRecurring(_ text: String?) -> Bool { matches(recurring, text) }
    /// Does this row, title or caption name the recurring-buys product?
    static func namesRecurring(_ text: String?) -> Bool { matches(recurringNamed, text) }

    private static func matches(_ pattern: NSRegularExpression, _ text: String?) -> Bool {
        guard let text else { return false }
        return pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// The sentence as it will be typed, or nil when it is not carried:
    ///   - longer than the prompt reads, or empty
    ///   - the prompt would read it as a send, or it asks to move something to someone (a
    ///     card's text can come from a stranger; a sentence from a card must never arrive at
    ///     the send sheet, or at the site's chat, with a recipient in it)
    ///   - names an address, in any spelling: "0X…", fullwidth digits
    ///   - holds a link or a name that could stand for one ("bob.eth", "example.com")
    ///   - is about a recurring buy
    static func carried(_ raw: String?) -> String? {
        guard let text = AppText.line(raw, max: .max), text.count <= AskReader.maxLength else { return nil }
        // Decided by what the prompt would do with it, then by what it looks like.
        switch AskReader.read(text) {
        case .send, .empty, .problem(AskCommand.needsRecipient): return nil
        // Everything else the prompt reads (a trade, a page, a plan, a question) is carried.
        default: break
        }
        // Fullwidth and other look-alike letters fold to their plain forms before the look.
        let folded = text.precomposedStringWithCompatibilityMapping
        let range = NSRange(folded.startIndex..., in: folded)
        if address.firstMatch(in: folded, range: range) != nil { return nil }
        if name.firstMatch(in: folded, range: range) != nil { return nil }
        if isRecurring(folded) || matches(toSomeone, folded) { return nil }
        if folded.contains("://") { return nil }
        return text
    }

    /// What the row says. A sentence the phone itself would turn into a trade is shown as
    /// the sentence, whatever label came with it: the row is what will be typed.
    static func label(_ label: String?, for prompt: String) -> String? {
        if case .trade = AskReader.read(prompt) { return AppText.line(prompt, max: 80) }
        guard let label = AppText.line(label, max: 40), !isRecurring(label) else { return nil }
        return label
    }

    static func asks(_ raw: [RawAsk]?) -> [AppAsk] {
        // One row per sentence and per label: two rows that both say "Sell" tell nobody which.
        var seen = Set<String>()
        var labels = Set<String>()
        return (raw ?? []).compactMap { ask in
            guard let prompt = carried(ask.prompt), let label = label(ask.label, for: prompt),
                  !seen.contains(prompt), labels.insert(label.lowercased()).inserted else { return nil }
            seen.insert(prompt)
            return AppAsk(label: label, prompt: prompt)
        }
    }

    struct RawAsk: Decodable, Sendable {
        let label: String?
        let prompt: String?
    }
}

// MARK: - The wire

struct AppTilesResponse: Decodable, Sendable {
    let tiles: [AppTile]

    private enum CodingKeys: String, CodingKey { case tiles }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // One card the phone cannot read never costs the others.
        let raw = try container.decodeIfPresent([Lossy<RawTile>].self, forKey: .tiles) ?? []
        var seen = Set<String>()
        tiles = raw.compactMap { $0.value.flatMap(AppTile.init(raw:)) }.filter { seen.insert($0.id).inserted }
    }
}

private struct Lossy<T: Decodable & Sendable>: Decodable, Sendable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

private struct RawTile: Decodable, Sendable {
    let id: String
    let mcpSlug: String
    let render: String
    let title: String?
    let subtitle: String?
    let message: String?
    let prompts: [AppAskRule.RawAsk]?
    let headline: Headline?
    let totalUsd: Double?
    let rows: [Lossy<Row>]?
    let holdings: [Lossy<Holding>]?
    let proposals: [Lossy<Proposal>]?
    let nfts: [Lossy<Nft>]?

    struct Headline: Decodable, Sendable { let value: String?; let caption: String? }
    struct Row: Decodable, Sendable {
        let label: String?; let value: String?; let sub: String?; let tone: String?
        let actions: [AppAskRule.RawAsk]?
    }
    struct Holding: Decodable, Sendable {
        let symbol: String?; let balance: String?; let valueUsd: Double?; let chain: String?
        let actions: [AppAskRule.RawAsk]?
    }
    struct Proposal: Decodable, Sendable { let title: String?; let spaceName: String?; let leadingChoice: String? }
    struct Nft: Decodable, Sendable {
        let name: String?; let collectionName: String?; let chain: String?; let floor: String?
        let actions: [AppAskRule.RawAsk]?
    }
}

extension AppTile {
    /// The most rows one card shows. The site's own card shows five.
    static let rowLimit = 6
    /// The most sentences one card offers.
    static let askLimit = 6

    fileprivate init?(raw: RawTile) {
        // The site's recurring-buys card is not an app's, and the app does not offer them.
        guard !raw.id.lowercased().hasPrefix("dca"), raw.render != "activity" else { return nil }
        guard let title = AppText.line(raw.title, max: 60), !AppAskRule.namesRecurring(title) else { return nil }
        self.init(id: raw.id, slug: raw.mcpSlug, title: title)
        subtitle = AppText.line(raw.subtitle, max: 80)

        var rowAsks: [AppAskRule.RawAsk] = []
        var built: [(label: String, value: String?, sub: String?, tone: AppRow.Tone?)] = []
        switch raw.render {
        case "rows":
            headline = AppText.line(raw.headline?.value, max: 24)
            caption = AppText.line(raw.headline?.caption, max: 80)
            for row in (raw.rows ?? []).compactMap(\.value) {
                guard let label = AppText.line(row.label, max: 60) else { continue }
                built.append((label, AppText.line(row.value, max: 24), AppText.line(row.sub, max: 80), row.tone.flatMap { AppRow.Tone(rawValue: $0) }))
                rowAsks += row.actions ?? []
            }
        case "holdings":
            if let total = raw.totalUsd { headline = WalletBalanceText.usd(total) }
            caption = subtitle
            subtitle = nil
            for holding in (raw.holdings ?? []).compactMap(\.value) {
                guard let symbol = AppText.line(holding.symbol, max: 16) else { continue }
                let amount = holding.balance.map(AppText.amount)
                let place = AppText.line(holding.chain, max: 24)
                let sub = [amount, place.map { "on \($0)" }].compactMap { $0 }.joined(separator: " ")
                built.append((symbol, holding.valueUsd.map(WalletBalanceText.usd), sub.isEmpty ? nil : sub, nil))
                rowAsks += holding.actions ?? []
            }
        case "proposals":
            for proposal in (raw.proposals ?? []).compactMap(\.value) {
                guard let label = AppText.line(proposal.title, max: 80) else { continue }
                built.append((label, AppText.line(proposal.leadingChoice, max: 20), AppText.line(proposal.spaceName, max: 40), nil))
            }
        case "nfts":
            for nft in (raw.nfts ?? []).compactMap(\.value) {
                guard let label = AppText.line(nft.name, max: 60) else { continue }
                let sub = [AppText.line(nft.collectionName, max: 40), AppText.line(nft.chain, max: 24)].compactMap { $0 }.joined(separator: " \u{00B7} ")
                built.append((label, AppText.line(nft.floor, max: 24), sub.isEmpty ? nil : sub, nil))
                rowAsks += nft.actions ?? []
            }
        case "empty":
            message = AppText.line(raw.message, max: 240)
        case "error":
            message = AppText.line(raw.message, max: 240)
            failed = true
        default:
            // A shape this version does not know: the title and the sentences, no rows.
            break
        }
        built.removeAll { AppAskRule.namesRecurring($0.label) || AppAskRule.namesRecurring($0.sub) || AppAskRule.namesRecurring($0.value) }
        if AppAskRule.namesRecurring(caption) { caption = nil }
        if AppAskRule.namesRecurring(subtitle) { subtitle = nil }
        if AppAskRule.namesRecurring(message) { message = nil }
        rows = built.prefix(Self.rowLimit).enumerated().map { index, row in
            AppRow(id: index, label: row.label, value: row.value, sub: row.sub, tone: row.tone)
        }
        // The card's own sentences first, then the ones on its rows.
        asks = Array(AppAskRule.asks((raw.prompts ?? []) + rowAsks).prefix(Self.askLimit))
    }
}

// MARK: - The read

protocol AppsReading: Sendable {
    /// The cards for these apps (by slug) and this wallet. Public; no token goes with it.
    func appTiles(address: String, slugs: [String]) async throws -> [AppTile]
}

/// The body of `POST /api/splash`. `serversOnly` leaves out the site's wallet-wide cards
/// (its briefing and its recurring buys); `manualSlugs` asks for a card for every app
/// named, with or without a position.
struct AppTilesRequest: Encodable, Sendable {
    struct Server: Encodable, Sendable { let slug: String }
    let address: String
    let servers: [Server]
    let manualSlugs: [String]
    let serversOnly = true

    init(address: String, slugs: [String]) {
        self.address = address
        servers = slugs.map(Server.init)
        manualSlugs = slugs
    }
}
