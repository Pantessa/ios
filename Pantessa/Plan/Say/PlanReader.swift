import Foundation

// Squad ios-plan (2026-12-15), lane say. A typed sentence into a WISH. Pure, no network.
//
// The phone's reader (`AskReader`) claims a swap, a send or a place to go. This is the
// third thing it can claim: a wish, for whatever the phone's recipes can do
// (`PlanRecipes.offers`). The same strictness: a sentence is claimed only when EVERY word
// of it is understood. One word left over (another chain, "every week", "when it hits", a
// third token, a rate it should reach) and the answer is nil, and the sentence goes on to
// Pantessa's chat as it does today. A sentence is never nearly understood and run anyway.
//
// The vocabulary is the site's for the same sentences (website `lib/morpho-supply.ts`
// `parseMorphoLend` and `parseMorphoOp`, `lib/core-actions/wrap.ts`), without its
// looseness: the site finds a lend anywhere inside a message; this reads the whole
// sentence or nothing.
//
//   lend | supply | deposit            MUCH TOKEN  on | to | in | into  APP
//   withdraw | take out | pull [out] | redeem
//                                      MUCH TOKEN  from | out of        APP
//   wrap                               MUCH TOKEN  [to | into | as | for  WETH]
//   unwrap                             MUCH TOKEN  [[back] to | into | as | for  ETH]
//
//   MUCH   50 · 0.004 · .5                    the token's own units, digits as typed
//          $50 · 50 dollars                   dollars of a dollar token, to the cent;
//                                             with no token named, USDC
//          all · all my · all of my · everything · max        everything there is
//   then, before or after: polite words, and "on Base" (any other chain: nil).
//
// It reads ONLY what an offer takes. The verb, the app and the token must match an offer;
// with no offers it reads nothing. An app is any name or id that has an offer, so the
// next recipe needs no change here.

enum PlanReader {
    /// The wish these words ask for, or nil when the phone's recipes do not take every
    /// word of them.
    static func read(_ text: String, offers: [PlanOffer] = PlanRecipes.offers) -> PlanWish? {
        guard !offers.isEmpty else { return nil }
        let said = words(text)
        guard !said.isEmpty, said.count <= AskReader.maxLength else { return nil }
        // Plain ASCII only. A look-alike letter is not the letter ("K" the kelvin sign
        // folds to "k"), and the words go on the card and the receipt as they are.
        // (An arrow is the one thing kept: "wrap 0.01 ETH \u{2192} WETH", read as "to".)
        guard said.unicodeScalars.allSatisfy({ (32...126).contains($0.value) || $0 == "\u{2192}" }) else { return nil }
        // A question mark asks; it does not tell. Pantessa's chat answers a question.
        guard !said.contains("?") else { return nil }
        guard AskSecret.sentence(for: said) == nil else { return nil }

        var rest = AskReader.tokens(said).map(\.lower)[...]
        while let first = rest.first, AskReader.opening.contains(first) { rest = rest.dropFirst() }
        rest = dropTails(rest)

        if let named = name(rest, said: said, offers: offers) { return named }
        guard let verb = verb(&rest), let much = much(&rest) else { return nil }
        // "50 of my USDC", "all of the USDC", "$50 worth of USDC", "$50 in USDC".
        var named = false
        if let next = rest.first, next == "of" || (much.isDollars && next == "in" && offered(rest.dropFirst().first, offers)) {
            rest = rest.dropFirst()
            named = true
        }
        if let next = rest.first, next == "my" || next == "the" { rest = rest.dropFirst(); named = true }

        var token = self.token(&rest)
        if token == nil {
            // "lend $50 on Morpho": dollars with no token named are USDC.
            guard much.isDollars, !named else { return nil }
            token = "USDC"
        }
        guard let token, let amount = amount(much, of: token) else { return nil }

        let app: String
        switch verb {
        case .supply:
            guard let found = place(&rest, after: [["on"], ["to"], ["in"], ["into"]], verb: verb, token: token, offers: offers) else { return nil }
            app = found
        case .withdraw:
            guard let found = place(&rest, after: [["from"], ["out", "of"]], verb: verb, token: token, offers: offers) else { return nil }
            app = found
        case .register:
            return nil
        case .wrap, .unwrap:
            // No app is named: the one contract that offers it for this token.
            let apps = Set(offers.filter { $0.verb == verb && $0.tokens.contains(token) }.map(\.app))
            guard apps.count == 1, let only = apps.first else { return nil }
            guard becomes(&rest, verb: verb, token: token) else { return nil }
            app = only
        }
        guard rest.isEmpty else { return nil }

        let wish = PlanWish(verb: verb, app: app, token: token, amount: amount, words: said)
        // The last word is the offers': nothing is a wish that no recipe takes.
        return offers.contains { $0.takes(wish) } ? wish : nil
    }

    /// The person's own sentence as the card keeps it: trimmed, and flattened to one line
    /// (a line break, a tab or a run of spaces is one space).
    static func words(_ text: String) -> String {
        AskSeed.flat(text).split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
    }

    // MARK: A Base name

    //   register | get | claim | buy  [me]  [the name | the base name | base name]
    //                                 LABEL.base.eth  [for N year | years]
    //
    // The whole name is typed, ending ".base.eth": "buy eth" and "get nate" are not this.
    private static func name(_ words: ArraySlice<String>, said: String, offers: [PlanOffer]) -> PlanWish? {
        guard offers.contains(where: { $0.verb == .register && $0.app == NameRecipe.app }) else { return nil }
        var rest = words
        guard let first = rest.first, ["register", "get", "claim", "buy"].contains(first) else { return nil }
        rest = rest.dropFirst()
        if rest.first == "me" { rest = rest.dropFirst() }
        for lead in [["the", "base", "name"], ["the", "name"], ["base", "name"]] where rest.starts(with: lead) {
            rest = rest.dropFirst(lead.count)
            break
        }
        let ending = "." + NameRecipe.root
        guard let full = rest.first, full.hasSuffix(ending), let label = NameRecipe.label(String(full.dropLast(ending.count))) else { return nil }
        rest = rest.dropFirst()
        var years = 1
        if rest.first == "for" {
            let term = Array(rest.dropFirst())
            guard term.count == 2, StrictASCII.digits(term[0]) == term[0], let n = Int(term[0]),
                  term[1] == (n == 1 ? "year" : "years") else { return nil }
            years = n
            rest = []
        }
        guard rest.isEmpty, let wish = NameRecipe.wish(label: label, years: years, words: said) else { return nil }
        return offers.contains { $0.takes(wish) } ? wish : nil
    }

    // MARK: The verb

    /// Longest first, so "pull out" is not "pull" with a word left over.
    private static let verbs: [(words: [String], verb: PlanWish.Verb)] = [
        (["take", "out"], .withdraw), (["pull", "out"], .withdraw),
        (["withdraw"], .withdraw), (["pull"], .withdraw), (["redeem"], .withdraw),
        (["lend"], .supply), (["supply"], .supply), (["deposit"], .supply),
        (["unwrap"], .unwrap), (["wrap"], .wrap),
    ]

    private static func verb(_ rest: inout ArraySlice<String>) -> PlanWish.Verb? {
        guard let found = verbs.first(where: { rest.starts(with: $0.words) }) else { return nil }
        rest = rest.dropFirst(found.words.count)
        return found.verb
    }

    // MARK: How much

    private enum Much {
        case units(String)
        case dollars(String)
        case all

        var isDollars: Bool { if case .dollars = self { return true } else { return false } }
    }

    private static let everything: Set<String> = ["all", "everything", "max", "maximum"]
    private static let dollarWords: Set<String> = ["dollar", "dollars", "usd", "bucks", "buck"]

    private static func much(_ rest: inout ArraySlice<String>) -> Much? {
        guard var word = rest.first else { return nil }
        if everything.contains(word) {
            rest = rest.dropFirst()
            return .all
        }
        var after = rest.dropFirst()
        var dollars = false
        if word == "$", let next = after.first {
            // "$ 50"
            word = next
            after = after.dropFirst()
            dollars = true
        } else if word.hasPrefix("$") {
            word = String(word.dropFirst())
            dollars = true
        }
        guard let digits = AskReader.canonical(word), digits.contains(where: { $0 != "0" && $0 != "." }) else { return nil }
        if !dollars, let next = after.first, dollarWords.contains(next) {
            after = after.dropFirst()
            dollars = true
        }
        if dollars, after.first == "worth" { after = after.dropFirst() }
        rest = after
        return dollars ? .dollars(digits) : .units(digits)
    }

    /// The amount in the token's own units. Dollars are an amount only of a dollar token
    /// (a dollar of USDC is one USDC), and only to the cent, as the swap reads them.
    /// Dollars of anything else need a price, which this reader does not have: nil.
    private static func amount(_ much: Much, of token: String) -> PlanWish.Amount? {
        switch much {
        case .all:
            return .all
        case .units(let digits):
            return .exact(digits)
        case .dollars(let digits):
            guard PinnedBase.dollarTokens.contains(token) else { return nil }
            let parts = digits.split(separator: ".", omittingEmptySubsequences: false)
            guard parts.count < 2 || parts[1].count <= 2 else { return nil }
            return .exact(digits)
        }
    }

    // MARK: The token

    /// One word that is a ticker: 2 to 10 plain letters, "$" allowed in front. In capitals.
    private static func token(_ rest: inout ArraySlice<String>) -> String? {
        guard var word = rest.first else { return nil }
        if word.hasPrefix("$") { word = String(word.dropFirst()) }
        guard (2...10).contains(word.count), word.unicodeScalars.allSatisfy({ (97...122).contains($0.value) }) else { return nil }
        // A word of the sentence is not a token: "lend $50 on morpho".
        guard !notTokens.contains(word) else { return nil }
        rest = rest.dropFirst()
        return word == "ether" ? "ETH" : word.uppercased()
    }

    /// Is this word a token some offer takes? Tells "$50 in USDC" from "$50 in Morpho".
    private static func offered(_ word: String?, _ offers: [PlanOffer]) -> Bool {
        guard let word else { return false }
        var one = [word][...]
        guard let symbol = token(&one) else { return false }
        return offers.contains { $0.tokens.contains(symbol) }
    }

    private static let notTokens: Set<String> = ["on", "to", "in", "into", "from", "out", "of", "my", "the", "as", "for", "back", "worth"]

    // MARK: The app

    /// PREPOSITION APP, to the end of the sentence. The app is one that has an offer for
    /// this verb and this token, said by its id ("morpho") or its name ("Morpho", "CoW Swap").
    private static func place(_ rest: inout ArraySlice<String>, after prepositions: [[String]], verb: PlanWish.Verb,
                              token: String, offers: [PlanOffer]) -> String? {
        guard let preposition = prepositions.first(where: { rest.starts(with: $0) }) else { return nil }
        let named = rest.dropFirst(preposition.count).joined(separator: " ")
        guard !named.isEmpty else { return nil }
        let apps = Set(offers.filter { $0.verb == verb && $0.tokens.contains(token) }.map(\.app))
        let said = apps.filter { spellings(of: $0).contains(named) }
        guard said.count == 1, let app = said.first else { return nil }
        rest = []
        return app
    }

    /// How an app is said, in small letters: its id, its name, its name as one word.
    static func spellings(of app: String) -> Set<String> {
        var out: Set<String> = [app.lowercased(), PlanWords.appName(app).lowercased()]
        if let name = AppCatalog.app(app)?.name.lowercased() {
            out.insert(name)
            out.insert(name.replacingOccurrences(of: " ", with: ""))
        }
        return out
    }

    // MARK: Wrap and unwrap

    /// What may follow "wrap 0.01 ETH": nothing, or what it becomes. Said only of ETH and
    /// WETH, which become each other.
    private static func becomes(_ rest: inout ArraySlice<String>, verb: PlanWish.Verb, token: String) -> Bool {
        guard !rest.isEmpty else { return true }
        let targets: [[String]]
        switch (verb, token) {
        case (.wrap, "ETH"): targets = [["weth"], ["wrapped", "eth"], ["wrapped", "ether"]]
        case (.unwrap, "WETH"): targets = [["eth"], ["ether"], ["native", "eth"], ["native", "ether"]]
        default: return false
        }
        var words = rest
        if verb == .unwrap, words.first == "back" { words = words.dropFirst() }
        guard let first = words.first, ["to", "into", "as", "for"].contains(first) else { return false }
        guard targets.contains(Array(words.dropFirst())) else { return false }
        rest = []
        return true
    }

    // MARK: What may follow

    /// Polite words and "on Base", which change nothing: the phone's plans are on Base
    /// anyway. Any other chain stays in the sentence, and the sentence is then not read.
    private static let tails: [[String]] = [
        ["on", "base"], ["on", "base", "chain"], ["on", "the", "base", "chain"], ["on", "base", "network"],
    ]

    private static func dropTails(_ words: ArraySlice<String>) -> ArraySlice<String> {
        var words = words
        var dropped = true
        while dropped {
            dropped = false
            while let last = words.last, AskReader.closing.contains(last) { words = words.dropLast() }
            for tail in tails where words.count > tail.count && Array(words.suffix(tail.count)) == tail {
                words = words.dropLast(tail.count)
                dropped = true
                break
            }
        }
        return words
    }
}

/// What the phone's reader may read as a wish right now: the recipes' own offers.
enum PlanSay {
    static var offers: [PlanOffer] {
        #if DEBUG
        // `-planSayOffers demo`: the reader reads this run's four sentences whatever the
        // recipes offer, so the prompt can be seen and tested before a recipe lands. A
        // wish no recipe takes still ends on the card's own "cannot do that itself yet".
        if UserDefaults.standard.string(forKey: "planSayOffers") == "demo" {
            return demo + PlanRecipes.offers.filter { !demo.contains($0) }
        }
        #endif
        return PlanRecipes.offers
    }

    #if DEBUG
    static let demo: [PlanOffer] = [
        PlanOffer(verb: .supply, app: "morpho", tokens: ["USDC"]),
        PlanOffer(verb: .withdraw, app: "morpho", tokens: ["USDC"]),
        PlanOffer(verb: .wrap, app: PlanWish.wrapped, tokens: ["ETH"]),
        PlanOffer(verb: .unwrap, app: PlanWish.wrapped, tokens: ["WETH"]),
    ]
    #endif
}
