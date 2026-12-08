import Foundation

// Squad ios-seamless (2026-12-08): the apps behind the prompt.
//
// The prompt shows the person's apps as one row of marks (`AppStrip`, lane apps). A mark
// picked shows that app's sentences where the examples were: the site's starters, which
// are on the phone (`AppStarters`), and above them the ones the site offers THIS wallet
// (`AppsStore`, from `POST /api/splash`, public, no token) once they arrive.
//
// A sentence from an app is TYPED into the field, like every other suggestion. It never
// runs: the person reads the line above the field and presses Go. Every sentence passes
// `AppAskRule` again here, whoever offered it: no address, no name that could stand for
// one, no link, no send to someone, no recurring buy.

@MainActor
enum AskApps {
    /// The apps that are on, and what the wallet holds in each, as the prompt reads them.
    ///
    /// Today the Wallet tab makes its own store, so an app switched on here shows there
    /// after the next launch (asked for in the squad's `requests.md`: one shared store).
    /// This is the one line to change when there is one.
    static let store: AppsStore = AppsDebug.store()
}

/// Which of an app's sentences the prompt offers, and in what order.
enum AskAppSentences {
    /// The most starters shown: they are on the phone, so they are there at once.
    static let starterLimit = 3
    /// The most sentences about this wallet shown above them.
    static let liveLimit = 3

    /// Top to bottom: the sentences about this wallet, then the starters. The list sits on
    /// the field, so the starters stay under the thumb when the live ones arrive above
    /// them; a live sentence that says what a starter says is dropped, never the starter.
    static func list(live: [AppAsk], starters: [AppAsk]) -> [AppAsk] {
        let base = Array(checked(starters).prefix(starterLimit))
        let both = checked(base + live)
        return Array(both.dropFirst(base.count).prefix(liveLimit)) + base
    }

    /// The sentences the site offers this wallet for one app, in the cards' own order.
    @MainActor
    static func live(_ app: WalletApp, in store: AppsStore, address: String?) -> [AppAsk] {
        guard let address else { return [] }
        return store.section(app, for: address).tiles.flatMap(\.asks)
    }

    /// Each sentence through `AppAskRule` again, one row per sentence and per label.
    private static func checked(_ asks: [AppAsk]) -> [AppAsk] {
        var prompts = Set<String>()
        var labels = Set<String>()
        return asks.compactMap { ask in
            guard let prompt = AppAskRule.carried(ask.prompt), let label = AppAskRule.label(ask.label, for: prompt),
                  prompts.insert(prompt.lowercased()).inserted, labels.insert(label.lowercased()).inserted else { return nil }
            return AppAsk(label: label, prompt: prompt)
        }
    }
}

// A recovery phrase or a private key pasted into the prompt by mistake.
//
// Before this squad, a sentence the phone did not understand went nowhere until a second
// tap opened pantessa.com. Now Go sends it to Pantessa's chat. So the one thing that must
// never be sent is caught on the phone first: the reader calls it a problem, the line
// above the field says so before Go, and Go sends nothing.
enum AskSecret {
    static let sentence = "That looks like a recovery phrase or a private key. Pantessa never needs one. Nothing was sent."

    /// The lengths a recovery phrase comes in.
    private static let phraseLengths: Set<Int> = [12, 15, 18, 21, 24]

    static func looksLike(_ text: String) -> Bool {
        let words = text.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" || $0 == "," })
        guard !words.isEmpty else { return false }
        // A private key: 64 hex characters and nothing else, with or without "0x".
        if words.count == 1 {
            var word = Substring(words[0])
            if word.hasPrefix("0x") || word.hasPrefix("0X") { word = word.dropFirst(2) }
            return word.count == 64 && word.unicodeScalars.allSatisfy(isHex)
        }
        // A recovery phrase: 12 to 24 words, every one 3 to 8 plain letters (every word of
        // the standard list is). A real sentence that long has an "a", an "is" or a number.
        guard phraseLengths.contains(words.count) else { return false }
        return words.allSatisfy { word in
            (3...8).contains(word.unicodeScalars.count) && word.unicodeScalars.allSatisfy(isLetter)
        }
    }

    private static func isHex(_ scalar: Unicode.Scalar) -> Bool {
        (48...57).contains(scalar.value) || (65...70).contains(scalar.value) || (97...102).contains(scalar.value)
    }

    private static func isLetter(_ scalar: Unicode.Scalar) -> Bool {
        (65...90).contains(scalar.value) || (97...122).contains(scalar.value)
    }
}
