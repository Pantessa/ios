import Foundation

// Ask (2026-12-01): one typed sentence, read on the phone. Pure, no network.
//
// The site's apps page has a chat that turns "swap $1.32 worth of ETH to USDC on base"
// into a trade (website lib/swap-intent.ts holds its grammar). The app can only sign
// what its own guards can check: a swap on Base between two tokens of the guard's own list
// (`PinnedBase.swapTokens`, since Apps slice 2), and a send of ETH or USDC
// on Base. So this reader is deliberately NARROW: it claims a sentence only when it
// understands every word of it. One word left over (a venue, another chain, "when it
// hits", "every week", a third token) and the sentence is not the app's to run: it is
// handed to pantessa.com with the words typed in, where the full chat reads it.
// A sentence is never "nearly" understood and run anyway.
//
// Squad ios-act (2026-12-01): the reader also knows sentences that only GO somewhere:
// a market's chart ("chart BTC", "ETH", "price of SOL", "show me AAPL"), Receive, the
// wallet, its activity. Same strictness: every word understood, and a market the app's
// own list does not have is handed off. Going somewhere trades nothing and signs nothing.
//
// Squad ios-plan (2026-12-15): a third thing the reader claims, a WISH: whatever the
// phone's recipes can do themselves (lend on Morpho and take it back, wrap and unwrap ETH).
// `PlanReader` reads it, as strictly as the rest, and Go opens it as a plan. The order:
// a place to go is read first ("deposit" alone is still Receive), then a wish, then a
// swap, a buy or a send. Their verbs are different words, so no sentence is two things.

/// How much, as typed. The digits are kept as text: nothing is rounded here.
enum AskAmount: Equatable, Sendable {
    /// Dollars: "$1.32", "5 dollars".
    case usd(String)
    /// The token's own units: "0.001" ETH.
    case token(String)

    var digits: String {
        switch self {
        case .usd(let d), .token(let d): return d
        }
    }
}

/// A swap between two of the tokens the app swaps on Base (`PinnedBase.swapTokens`).
/// `spend` is the token that leaves the wallet, `receive` the one that arrives.
struct AskTrade: Equatable, Sendable {
    let spend: String
    let receive: String
    let amount: AskAmount

    /// With no `receive` named it is USDC, or ETH when USDC is what is spent.
    init(spend: String, receive: String? = nil, amount: AskAmount) {
        self.spend = spend
        self.receive = receive ?? (spend == "USDC" ? "ETH" : "USDC")
        self.amount = amount
    }
}

/// A send of ETH or USDC on Base.
struct AskSend: Equatable, Sendable {
    let symbol: String
    let amount: AskAmount
    /// The address exactly as typed, capitals kept (they carry its checksum).
    let to: String
}

/// A screen the app opens by itself. Nothing here trades or signs.
enum AskPlace: Equatable, Sendable {
    /// A market's chart, by the symbol the app's own list has.
    case chart(String)
    /// Receive: the wallet's address and its code.
    case receive
    /// The Wallet tab: what the wallet holds.
    case wallet
    /// The wallet's activity list.
    case activity
}

/// The markets a sentence may name: the app's own list (`MarketCatalog`), nothing else.
struct AskMarkets: Sendable {
    /// Tickers, in capitals.
    let symbols: Set<String>
    /// A market's whole name in small letters ("bitcoin") → its ticker. A name two
    /// markets share is nobody's.
    let names: [String: String]

    static let bundled = AskMarkets(MarketCatalog.bundled.all)

    init(_ markets: [Market]) {
        symbols = Set(markets.map { $0.symbol.uppercased() })
        var names: [String: String] = [:]
        var shared = Set<String>()
        for market in markets {
            let key = Self.nameKey(market.name)
            guard !key.isEmpty else { continue }
            if let taken = names[key], taken != market.symbol.uppercased() { shared.insert(key) }
            names[key] = market.symbol.uppercased()
        }
        for key in shared { names[key] = nil }
        self.names = names
    }

    /// The ticker these words name: one word that is a ticker ("eth", "$ETH"), or the
    /// words that are exactly one market's name ("meta platforms"). Nil for anything else.
    func symbol(_ words: [String]) -> String? {
        guard !words.isEmpty else { return nil }
        if words.count == 1 {
            var word = words[0]
            if word.hasPrefix("$") { word = String(word.dropFirst()) }
            let ticker = word.uppercased()
            if symbols.contains(ticker) { return ticker }
        }
        return names[Self.nameKey(words.joined(separator: " "))]
    }

    private static func nameKey(_ name: String) -> String {
        var key = name.lowercased().trimmingCharacters(in: .whitespaces)
        while key.hasSuffix(".") { key.removeLast() }
        return key
    }
}

enum AskCommand: Equatable, Sendable {
    case trade(AskTrade)
    case send(AskSend)
    /// Only goes somewhere in the app: a chart, Receive, the wallet, its activity.
    case go(AskPlace)
    /// Squad ios-plan: something a recipe on the phone does itself (lend, withdraw, wrap,
    /// unwrap). Go opens it as a plan: built, read back and signed on the phone.
    case wish(PlanWish)
    /// Understood, but something in it has to change. One plain sentence.
    case problem(String)
    /// Not the phone's to run: Pantessa's chat answers it, in the app (`TalkScreen`).
    case handOff
    /// Nothing typed.
    case empty

    static let pickTwo = "Pick two different tokens."
    static let sayHowMuchToSpend = "Say how much to spend, like \u{201C}buy $5 of ETH\u{201D}."
    static let centsOnly = cents("USDC")
    static func cents(_ symbol: String) -> String { "\(PinnedBase.label(symbol)) goes to the cent here. Use two decimal places at most." }
    static let needsRecipient = "Add who to send to: an address that starts with 0x."
}

enum AskReader {
    /// The longest sentence read. Longer is handed off unread.
    static let maxLength = 280

    private static let swapVerbs: Set<String> = ["swap", "sell", "convert", "trade", "exchange"]
    private static let sendVerbs: Set<String> = ["send", "transfer", "pay"]
    static let opening: Set<String> = ["please", "pls", "can", "could", "you", "i", "i'd", "id", "would", "like", "want", "wanna", "to", "let's", "lets", "hey", "pantessa"]
    static let closing: Set<String> = ["please", "pls", "thanks", "now"]
    private static let hedges: Set<String> = ["about", "around", "roughly", "approximately", "approx", "approx."]
    private static let dollarWords: Set<String> = ["dollar", "dollars", "usd", "bucks", "buck"]
    /// What may follow the sentence without changing it: where the app trades anyway.
    private static let tails: [[String]] = [
        ["on", "base"], ["on", "base", "chain"], ["on", "the", "base", "chain"], ["on", "base", "network"],
        ["on", "uniswap"], ["via", "uniswap"], ["using", "uniswap"], ["through", "uniswap"], ["with", "uniswap"],
    ]

    /// `offers` is what the phone's recipes can do themselves: a sentence one of them takes
    /// whole is a wish. With no offers nothing is.
    static func read(_ text: String, markets: AskMarkets = .bundled, offers: [PlanOffer] = PlanSay.offers) -> AskCommand {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }
        // Squad ios-seamless: what the phone does not run is now SENT to Pantessa's chat on
        // Go. A recovery phrase or a private key pasted here by mistake is caught first.
        if let secret = AskSecret.sentence(for: trimmed) { return .problem(secret) }
        guard trimmed.count <= maxLength else { return .handOff }
        var words = tokens(trimmed)
        // A sentence that only goes somewhere. Read as typed first, so a ticker that is
        // also a polite word ("NOW") is a ticker when it stands alone.
        if let place = place(words.map(\.lower), markets) { return .go(place) }
        let typed = words.count
        while let first = words.first, opening.contains(first.lower) { words.removeFirst() }
        while let last = words.last, closing.contains(last.lower) { words.removeLast() }
        // After the polite words are dropped a market must be asked for ("show me",
        // "chart", "price"): "I like AAPL" is not a request for its chart.
        if words.count < typed, let place = place(words.map(\.lower), markets, bareMarket: false) { return .go(place) }
        // A wish: a place was looked for first, so "deposit" alone is still Receive. It
        // reads the sentence whole and by itself, every word or nothing.
        if let wish = PlanReader.read(trimmed, offers: offers) { return .wish(wish) }
        guard let verb = words.first?.lower else { return .handOff }
        words.removeFirst()
        if swapVerbs.contains(verb) { return swap(dropTails(words)) }
        if verb == "buy" { return buy(dropTails(words)) }
        if sendVerbs.contains(verb) { return send(dropTails(words)) }
        return .handOff
    }

    // MARK: Sentences

    /// AMOUNT [of|in] TOKEN [ (for|to|into) TOKEN ]
    private static func swap(_ words: [Word]) -> AskCommand {
        var at = 0
        guard let amount = amount(words, &at) else { return .handOff }
        skip(["of", "in"], words, &at)
        guard let sell = token(words, &at) else { return .handOff }
        var buy: String?
        if at < words.count {
            guard ["for", "to", "into"].contains(words[at].lower) else { return .handOff }
            at += 1
            guard let named = token(words, &at) else { return .handOff }
            buy = named
        }
        guard at == words.count else { return .handOff }
        return trade(spend: sell, receive: buy, amount: amount)
    }

    /// AMOUNT [of|in] TOKEN [ (with|using|for) TOKEN ]
    private static func buy(_ words: [Word]) -> AskCommand {
        var at = 0
        guard let amount = amount(words, &at) else { return .handOff }
        skip(["of", "in"], words, &at)
        guard let wanted = token(words, &at) else { return .handOff }
        var spend: String?
        if at < words.count {
            guard ["with", "using", "for"].contains(words[at].lower) else { return .handOff }
            at += 1
            guard let named = token(words, &at) else { return .handOff }
            spend = named
        }
        guard at == words.count else { return .handOff }
        guard swaps(wanted), spend.map(swaps) ?? true else { return .handOff }
        // A buy is sized in what is spent. "buy 0.001 ETH" names what is received.
        guard case .usd = amount else { return .problem(AskCommand.sayHowMuchToSpend) }
        let paying = spend ?? other(wanted)
        guard paying != wanted else { return .problem(AskCommand.pickTwo) }
        return trade(spend: paying, receive: wanted, amount: amount)
    }

    /// AMOUNT [of|in] TOKEN to ADDRESS
    private static func send(_ words: [Word]) -> AskCommand {
        var at = 0
        guard let amount = amount(words, &at) else { return .handOff }
        skip(["of", "in"], words, &at)
        guard let symbol = token(words, &at) else { return .handOff }
        guard pinned(symbol) else { return .handOff }
        guard at < words.count else { return .problem(AskCommand.needsRecipient) }
        guard words[at].lower == "to", at + 2 == words.count else { return .handOff }
        let to = words[at + 1].raw
        // A name (vitalik.eth) is read on the site; the app sends to an address only.
        guard to.lowercased().hasPrefix("0x") else { return .handOff }
        do {
            _ = try TransferGuard.recipient(to)
        } catch let refusal as TransferRefusal {
            return .problem(refusal.sentence)
        } catch {
            return .problem(TransferRefusal.recipientUnreadable.sentence)
        }
        if case .usd(let dollars) = amount, symbol == "USDC" {
            // A dollar of USDC is one USDC.
            return .send(AskSend(symbol: symbol, amount: .token(dollars), to: to))
        }
        return .send(AskSend(symbol: symbol, amount: amount, to: to))
    }

    private static func trade(spend: String, receive: String?, amount: AskAmount) -> AskCommand {
        guard swaps(spend), receive.map(swaps) ?? true else { return .handOff }
        let receive = receive ?? other(spend)
        guard receive != spend else { return .problem(AskCommand.pickTwo) }
        // ETH for WETH is a wrap, not a swap. Said as a swap it is still the site's to read;
        // said as "wrap" or "unwrap" it is a wish (`PlanReader`, squad ios-plan).
        guard PinnedBase.swappable(spend, receive) else { return .handOff }
        if PinnedBase.dollarTokens.contains(spend) {
            // Dollars of a dollar token are that token, and the app's swap takes them to the cent.
            let parts = amount.digits.split(separator: ".", omittingEmptySubsequences: false)
            guard parts.count < 2 || parts[1].count <= 2 else { return .problem(AskCommand.cents(spend)) }
            return .trade(AskTrade(spend: spend, receive: receive, amount: .usd(amount.digits)))
        }
        return .trade(AskTrade(spend: spend, receive: receive, amount: amount))
    }

    // MARK: Going somewhere

    /// "show me", "open", "go to": what may come before a place. Nothing else may.
    private static let leadIns: [[String]] = [
        ["take", "me", "to"], ["show", "me"], ["go", "to"], ["look", "at"], ["pull", "up"],
        ["show"], ["open"], ["see"], ["view"], ["check"],
    ]
    /// A question the screen itself answers: "what is the price of ETH", "what's my balance".
    private static let questions: [[String]] = [
        ["what", "is"], ["what", "are"], ["where", "is"], ["what's"], ["whats"], ["where's"],
    ]
    /// The words for each screen, said whole. The flag: may it follow a question?
    private static let places: [(words: [String], place: AskPlace, asked: Bool)] = [
        (["receive"], .receive, false), (["deposit"], .receive, false), (["address"], .receive, true),
        (["wallet", "address"], .receive, true), (["deposit", "address"], .receive, true),
        (["receive", "address"], .receive, true), (["qr"], .receive, false), (["qr", "code"], .receive, false),
        (["wallet"], .wallet, false), (["balance"], .wallet, true), (["balances"], .wallet, true),
        (["wallet", "balance"], .wallet, true), (["holdings"], .wallet, true), (["portfolio"], .wallet, true),
        (["activity"], .activity, false), (["history"], .activity, false), (["transactions"], .activity, false),
        (["recent", "activity"], .activity, false), (["wallet", "activity"], .activity, false),
        (["transaction", "history"], .activity, false),
    ]

    /// [LEAD-IN | QUESTION] [the|my] PLACE, or one of the chart sentences below. Nil for
    /// anything else, which is then read as a trade or handed off.
    static func place(_ lower: [String], _ markets: AskMarkets, bareMarket: Bool = true) -> AskPlace? {
        var words = lower[...]
        var asked = false
        var led = false
        if let lead = leadIns.first(where: { words.starts(with: $0) }) {
            words = words.dropFirst(lead.count)
            led = true
        } else if let question = questions.first(where: { words.starts(with: $0) }) {
            words = words.dropFirst(question.count)
            asked = true
        }
        var article: String?
        if let first = words.first, first == "the" || first == "my" {
            article = first
            words = words.dropFirst()
        }
        guard !words.isEmpty else { return nil }
        let rest = Array(words)
        if let known = places.first(where: { $0.words == rest }) {
            return asked && !known.asked ? nil : known.place
        }
        // "my ETH" is a holding, not a chart: only "the" may stand before a market.
        guard article != "my" else { return nil }
        // A market alone is its chart ("ETH", "show me AAPL"); "the ETH" is not a sentence.
        return chart(rest, markets, asked: asked, bare: article == nil && (led || bareMarket)).map(AskPlace.chart)
    }

    /// chart [of|for] MARKET · MARKET chart · price [of|for] MARKET · MARKET price · MARKET.
    /// A question may only ask for a price. A market the list does not have: nil.
    private static func chart(_ words: [String], _ markets: AskMarkets, asked: Bool, bare: Bool) -> String? {
        guard let first = words.first, let last = words.last else { return nil }
        /// What follows "chart" or "price": [of|for] MARKET.
        var named: String? {
            var rest = words.dropFirst()
            if let next = rest.first, next == "of" || next == "for" { rest = rest.dropFirst() }
            return markets.symbol(Array(rest))
        }
        if first == "price", words.count > 1 { return named }
        if last == "price", words.count > 1 { return markets.symbol(Array(words.dropLast())) }
        guard !asked else { return nil }
        if first == "chart", words.count > 1 { return named }
        if last == "chart", words.count > 1 { return markets.symbol(Array(words.dropLast())) }
        return bare ? markets.symbol(words) : nil
    }

    // MARK: Words

    struct Word: Equatable {
        let raw: String
        let lower: String
    }

    /// Words split on spaces, arrows read as "to", a sentence's last full stop dropped,
    /// and "5usdc" read as "5 usdc". Addresses are left exactly as typed.
    static func tokens(_ text: String) -> [Word] {
        var s = text
        for arrow in ["→", "->", "=>"] { s = s.replacingOccurrences(of: arrow, with: " to ") }
        s = s.replacingOccurrences(of: "~", with: " ")
        while let last = s.last, ".!?".contains(last) { s.removeLast() }
        var out: [Word] = []
        for piece in s.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }) {
            let raw = String(piece)
            let lower = raw.lowercased()
            if !lower.hasPrefix("0x"), let split = glued(lower) {
                out.append(Word(raw: split.number, lower: split.number))
                out.append(Word(raw: split.unit, lower: split.unit))
            } else {
                out.append(Word(raw: raw, lower: lower))
            }
        }
        return out
    }

    /// "5usdc" → ("5", "usdc"). Nil for anything that is not digits then letters.
    private static func glued(_ word: String) -> (number: String, unit: String)? {
        guard let firstLetter = word.unicodeScalars.firstIndex(where: { (97...122).contains($0.value) }) else { return nil }
        let number = String(word.unicodeScalars[..<firstLetter])
        let unit = String(word.unicodeScalars[firstLetter...])
        guard isNumber(number), unit.unicodeScalars.allSatisfy({ (97...122).contains($0.value) }) else { return nil }
        return (number, unit)
    }

    private static func dropTails(_ words: [Word]) -> [Word] {
        var words = words
        var dropped = true
        while dropped {
            dropped = false
            while let last = words.last, closing.contains(last.lower) { words.removeLast() }
            for tail in tails where words.count > tail.count && words.suffix(tail.count).map(\.lower) == tail {
                words.removeLast(tail.count)
                dropped = true
                break
            }
        }
        return words
    }

    private static func skip(_ any: [String], _ words: [Word], _ at: inout Int) {
        if at < words.count, any.contains(words[at].lower) { at += 1 }
    }

    /// "$1.32 [worth]" · "1.32 dollars [worth]" · "0.001". A hedge before it is dropped.
    private static func amount(_ words: [Word], _ at: inout Int) -> AskAmount? {
        var i = at
        if i < words.count, hedges.contains(words[i].lower) { i += 1 }
        guard i < words.count else { return nil }
        var word = words[i].lower
        var dollars = false
        if word == "$", i + 1 < words.count {
            // "$ 5"
            i += 1
            word = words[i].lower
            dollars = true
        } else if word.hasPrefix("$") {
            word = String(word.dropFirst())
            dollars = true
        }
        guard let digits = canonical(word) else { return nil }
        i += 1
        if !dollars, i < words.count, dollarWords.contains(words[i].lower) {
            dollars = true
            i += 1
        }
        if dollars, i < words.count, words[i].lower == "worth" { i += 1 }
        at = i
        return dollars ? .usd(digits) : .token(digits)
    }

    /// A token word → its symbol in capitals ("ether" → "ETH"). Nil when the word is
    /// not a ticker at all; a ticker the app does not trade comes back as itself.
    private static func token(_ words: [Word], _ at: inout Int) -> String? {
        guard at < words.count else { return nil }
        var word = words[at].lower
        if word.hasPrefix("$") { word = String(word.dropFirst()) }
        guard (2...10).contains(word.count), word.unicodeScalars.allSatisfy({ (97...122).contains($0.value) }) else { return nil }
        at += 1
        switch word {
        case "eth", "ether": return "ETH"
        case "usdc": return "USDC"
        default: return word.uppercased()
        }
    }

    /// The tokens the app SENDS: ETH and USDC, nothing else.
    private static func pinned(_ symbol: String) -> Bool { symbol == "ETH" || symbol == "USDC" }
    /// The tokens the app SWAPS (Apps slice 2): the guard's own list.
    private static func swaps(_ symbol: String) -> Bool { PinnedBase.swapTokens[symbol] != nil }
    /// With one token named, the other side: USDC, or ETH when USDC is the one named.
    private static func other(_ symbol: String) -> String { symbol == "USDC" ? "ETH" : "USDC" }

    private static func isNumber(_ text: String) -> Bool { canonical(text) != nil }

    /// "1.32", "5", ".5" → the same number with a leading digit and no stray zeros in
    /// front ("0.5"). ASCII digits only, one point at most, at most 18 digits a side.
    static func canonical(_ text: String) -> String? {
        let scalars = text.unicodeScalars
        guard !text.isEmpty, scalars.allSatisfy({ StrictASCII.isDigit($0) || $0 == "." }),
              scalars.filter({ $0 == "." }).count <= 1 else { return nil }
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        let whole = String(parts[0])
        let fraction = parts.count == 2 ? String(parts[1]) : ""
        guard !(whole.isEmpty && fraction.isEmpty), whole.count <= 18, fraction.count <= 18 else { return nil }
        if parts.count == 2, fraction.isEmpty { return nil } // "5." is a typo, not a number
        var lead = String(whole.drop { $0 == "0" })
        if lead.isEmpty { lead = "0" }
        return fraction.isEmpty ? lead : lead + "." + fraction
    }
}

extension Site {
    /// The site's chat with the sentence typed in. It prefills; the person presses send
    /// there and signs in their own wallet (website: `/chat?prompt=` never sends by itself).
    static func ask(_ text: String) -> URL {
        var components = URLComponents(url: base.appending(path: "chat"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "prompt", value: String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(AskReader.maxLength)))]
        return components.url ?? base.appending(path: "chat")
    }
}
