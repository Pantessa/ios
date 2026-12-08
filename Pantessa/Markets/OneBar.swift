import Foundation

// Squad ios-seamless, lane one-bar (2026-12-08). The search field on Markets is also the
// question field, with the site's rule (website `lib/symbol-search.ts`, the one bar of
// 2026-12-07): what is typed is a market while it still NAMES one, and a sentence once it
// does not. The test is never the length of the text.
//
// Everything here is pure. Nothing here sends anything: typing only ranks the bundled
// list; a question leaves the phone only when the person presses Return or the Ask row.

/// What Return does with the typed text: open the top market, or ask Pantessa.
enum SearchIntent: Equatable, Sendable {
    case market
    case ask
}

enum OneBar {
    /// The field's placeholder, the site's own words.
    static let placeholder = "Search a market, or ask anything"

    /// Text longer than this names no market (the site's `searchSymbols`).
    static let longestMarketText = 40
    /// The bar holds no more than the prompt reads (`AskReader.maxLength`, the length of
    /// a post): a longer question would arrive there as nothing.
    static let longestAsk = 280
    /// The Ask row shows from this many characters (the site's `canAsk`).
    static let shortestAsk = 2
    /// A match this good still NAMES a market in a text of several words: an exact symbol
    /// or name, a symbol or name prefix, or a word start inside the name (the site's 56).
    static let named = 56
    /// In ask mode the matches follow the Ask row quietly: no more than this many.
    static let quietMatches = 3

    /// A sentence opens with one of these: a money verb or a question word (the site's
    /// `ASK_LEAD`, word for word).
    static let askLead: Set<String> = [
        "buy", "sell", "swap", "long", "short", "send", "bridge", "wrap", "unwrap", "stake", "unstake",
        "lend", "borrow", "repay", "withdraw", "deposit", "close", "open", "revoke", "convert", "trade",
        "transfer", "pay", "dca", "alert", "set", "show", "chart", "compare", "explain", "tell", "find",
        "what", "whats", "what's", "why", "how", "when", "where", "who", "which", "should", "is", "are",
        "can", "could", "will", "does", "do", "did",
    ]

    // MARK: The site's score

    /// Lower case, every run of anything but a letter, a digit or "&" as one space.
    static func fold(_ text: String) -> String {
        var out = ""
        var gap = false
        for scalar in text.lowercased().unicodeScalars {
            let keep = ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) || scalar == "&"
            if keep {
                if gap, !out.isEmpty { out.append(" ") }
                gap = false
                out.unicodeScalars.append(scalar)
            } else {
                gap = true
            }
        }
        return out
    }

    /// The typed text as the rule reads it: no outer white space, line breaks as spaces.
    static func typed(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// How well a market answers the text; 0 means it does not. The site's `searchScore`.
    static func score(symbol: String, name: String, query raw: String) -> Int {
        var text = typed(raw)
        if text.hasPrefix("$") { text.removeFirst() }
        let q = fold(text)
        guard !q.isEmpty else { return 0 }
        let sym = symbol.lowercased()
        let tight = q.replacingOccurrences(of: " ", with: "")
        let nm = fold(name)
        if sym == tight { return 100 }
        if nm == q { return 92 }
        // A shorter ticker is the closer answer to a short prefix ("so": SOL before SOFI).
        if sym.hasPrefix(tight) { return 80 - min(sym.count - tight.count, 9) }
        if nm.hasPrefix(q) { return 66 }
        if " \(nm)".contains(" \(q)") { return 56 }
        if tight.count >= 3, nm.contains(q) { return 40 }
        if tight.count >= 2, sym.contains(tight) { return 30 }
        return 0
    }

    /// What the text finds in the list, best first (the site's order: score, then the
    /// shorter symbol, then the alphabet). Nothing for empty text or text over 40 characters.
    static func matches(_ raw: String, in markets: [Market]) -> [Market] {
        let text = typed(raw)
        guard !text.isEmpty, text.count <= longestMarketText else { return [] }
        return markets
            .map { (market: $0, score: score(symbol: $0.symbol, name: $0.name, query: text)) }
            .filter { $0.score > 0 }
            .sorted {
                if $0.score != $1.score { return $0.score > $1.score }
                if $0.market.symbol.count != $1.market.symbol.count { return $0.market.symbol.count < $1.market.symbol.count }
                return $0.market.symbol < $1.market.symbol
            }
            .map(\.market)
    }

    // MARK: The rule

    /// The site's `searchIntent`, in its order. `hits` is what the same text found.
    static func intent(_ raw: String, hits: [Market]) -> SearchIntent {
        let text = typed(raw)
        // 1. A letter is the start of a symbol.
        guard text.count >= shortestAsk else { return .market }
        // 2. Nothing matches, or it ends in a question mark.
        if hits.isEmpty || text.hasSuffix("?") { return .ask }
        // 3. One word is a market while anything matches it.
        let words = text.split(whereSeparator: \.isWhitespace)
        if words.count == 1 { return .market }
        // 4. A verb or a question word first.
        if let first = words.first, askLead.contains(first.lowercased()) { return .ask }
        // 5. Several words are a market only while they are the start of a symbol or a name.
        let stillNamed = hits.contains { score(symbol: $0.symbol, name: $0.name, query: text) >= named }
        return stillNamed ? .market : .ask
    }

    /// Does the Ask row show at all?
    static func canAsk(_ raw: String) -> Bool { typed(raw).count >= shortestAsk }

    // MARK: A ticker the bundled list lacks

    /// The one symbol the site may be asked about (`LiveSearch`), or nil. Only a single
    /// word that looks like a ticker, that the bundled list does not have, and that does
    /// not open a sentence: "why", "buy" and "what" are the first word of a question being
    /// typed, and a question is never sent anywhere by typing.
    static func lookup(_ raw: String, catalog: MarketCatalog) -> String? {
        guard let symbol = LiveSearch.symbolToAsk(raw, catalog: catalog) else { return nil }
        return askLead.contains(symbol.lowercased()) ? nil : symbol
    }

    /// What the site said about the lookup for THIS text. `subject` is the symbol the
    /// state is about (`LiveSearch.subject`), so an answer about "SK" is not read for "SKY".
    enum Looked: Equatable, Sendable {
        /// No lookup belongs to this text.
        case none
        /// Asked (or about to be): no answer yet.
        case waiting(String)
        case found(Market)
        case unknown(String)
        case failed(String)
    }

    static func looked(_ raw: String, catalog: MarketCatalog, state: LiveSearch.State, subject: String?) -> Looked {
        guard let symbol = lookup(raw, catalog: catalog) else { return .none }
        guard subject == symbol else { return .waiting(symbol) }
        switch state {
        case .idle, .looking: return .waiting(symbol)
        case .found(let market): return market.symbol == symbol ? .found(market) : .waiting(symbol)
        case .unknown: return .unknown(symbol)
        case .failed(let message): return .failed(message)
        }
    }

    // MARK: What the bar shows

    /// What Return does.
    enum Leading: Equatable, Sendable {
        case nothing
        case market(Market)
        /// The site is still being asked whether it charts this symbol: Return waits for
        /// the answer, then opens the chart or asks.
        case wait(String)
        case ask(String)
    }

    /// Return was pressed while the site was still being asked about `waited`. What the
    /// next reading means for that press.
    enum Waited: Equatable, Sendable {
        /// Still no answer.
        case keepWaiting
        /// The site charts it: open the chart, as Return meant.
        case open(Market)
        /// The site does not chart it (or could not be asked): it is a question after all.
        case ask(String)
        /// The person typed something else meanwhile: the press is forgotten.
        case forget
    }

    static func afterWaiting(for waited: String, leading: Leading) -> Waited {
        switch leading {
        case .wait(let symbol) where symbol == waited: return .keepWaiting
        case .market(let market) where market.symbol == waited: return .open(market)
        case .ask(let text) where text.uppercased() == waited: return .ask(text)
        default: return .forget
        }
    }

    /// One reading of the typed text: the rows, their order, and what Return does.
    struct Reading: Equatable, Sendable {
        /// The typed text, trimmed.
        var text = ""
        /// The markets to list, best first.
        var markets: [Market] = []
        /// The Ask row is on screen.
        var showsAsk = false
        /// The Ask row is first and Return asks.
        var askLeads = false
        /// The site is being asked about this symbol and nothing else matched: a loader
        /// stands where the first market would.
        var waiting: String?
        /// A quiet line under the rows: the site does not chart it, or could not be asked.
        var note: String?

        var leading: Leading {
            if askLeads { return .ask(text) }
            if let first = markets.first { return .market(first) }
            if let waiting { return .wait(waiting) }
            return .nothing
        }
    }

    /// `bundled` is `matches(_:in:)` for the same text; `looked` is what the site said about
    /// a ticker the bundled list lacks.
    static func reading(_ raw: String, bundled: [Market], looked: Looked = .none) -> Reading {
        let text = typed(raw)
        guard !text.isEmpty else { return Reading() }
        var reading = Reading(text: text, markets: bundled, showsAsk: canAsk(text))
        switch looked {
        case .none:
            break
        case .found(let market):
            // The exact ticker is the best answer there is: first.
            if !reading.markets.contains(where: { $0.symbol == market.symbol }) { reading.markets.insert(market, at: 0) }
        case .waiting(let symbol):
            // Token first: one word that looks like a ticker stays a market until the site
            // says it is not one. Without this the Ask row would lead for half a second
            // and then jump under the market that was found.
            if reading.markets.isEmpty {
                reading.waiting = symbol
                return reading
            }
        case .unknown(let symbol):
            if reading.markets.isEmpty { reading.note = LiveSearch.unknownMessage(symbol) }
        case .failed(let message):
            if reading.markets.isEmpty { reading.note = message }
        }
        reading.askLeads = reading.showsAsk && intent(text, hits: reading.markets) == .ask
        if reading.askLeads { reading.markets = Array(reading.markets.prefix(quietMatches)) }
        return reading
    }
}
