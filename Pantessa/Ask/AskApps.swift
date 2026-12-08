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
    /// The apps that are on, and what the wallet holds in each, as the prompt reads them:
    /// the app's one list (`AppsStore.shared`, lane apps), so an app switched on in the
    /// prompt's picker is on in the Wallet tab and in the Markets bar at once. In a Debug
    /// build it is the stand-in aware store (the sample cards, which talk to nothing).
    static var store: AppsStore { .shared }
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
//
// Security L7 (squad ios-seamless): the look is for the thing itself, wherever it sits in
// the text, not for a text that is nothing else.
//   A recovery phrase: twelve or more neighbouring words that are all on the standard
//   list every wallet uses (`AskSecret.phraseWords`). Numbers and marks between them
//   ("1. legal 2. winner") do not hide it. No real sentence has twelve such words in a row.
//   A private key: 64 hex characters, alone, or beside a word that names a key. Beside
//   other words it is read as what it usually is, a transaction, and let through.
enum AskSecret {
    enum Kind: Equatable, Sendable { case phrase, key }

    static let phraseSentence = "That looks like a recovery phrase. Pantessa never needs one. Nothing was sent."
    static let keySentence = "That looks like a private key. Nothing was sent. If it is a transaction, say so first."

    /// The fewest words a recovery phrase has.
    static let phraseLength = 12
    /// Words that, beside 64 hex characters, say they are a key.
    /// (Security L7, round 2: "pk", "privatekey" and "private_key" name one too.)
    private static let keyWords: Set<String> = ["key", "keys", "private", "privkey", "privatekey", "private_key", "pk", "secret", "seed", "mnemonic"]

    /// What to say instead of sending these words, or nil when they are fine to send.
    /// For any field whose words leave the phone.
    static func sentence(for text: String) -> String? {
        switch found(in: text) {
        case .phrase: return phraseSentence
        case .key: return keySentence
        case nil: return nil
        }
    }

    static func looksLike(_ text: String) -> Bool { found(in: text) != nil }

    static func found(in text: String) -> Kind? {
        // Look-alike letters (fullwidth and the like) fold to their plain forms first.
        let folded = text.precomposedStringWithCompatibilityMapping.lowercased()
        if hasPhrase(folded) { return .phrase }
        if hasKey(folded) { return .key }
        return nil
    }

    /// Twelve neighbouring words from the list. A word is a run of letters: digits, dots,
    /// commas and line breaks only stand between words. A word not on the list ends a run.
    private static func hasPhrase(_ lower: String) -> Bool {
        var run = 0
        for word in lower.unicodeScalars.split(whereSeparator: { !isLetter($0) }) {
            run = phraseWords.contains(String(String.UnicodeScalarView(word))) ? run + 1 : 0
            if run >= phraseLength { return true }
        }
        return false
    }

    private static func hasKey(_ lower: String) -> Bool {
        let pieces = lower.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" || $0 == "," || $0 == ":" || $0 == "=" })
        let hex = pieces.filter { piece in
            // Quotes and a full stop around it do not hide it.
            let bare = piece.drop(while: { !$0.isLetter && !$0.isNumber }).reversed().drop(while: { !$0.isLetter && !$0.isNumber }).reversed()
            let plain = String(bare)
            let body = plain.hasPrefix("0x") ? plain.dropFirst(2) : plain[...]
            return body.unicodeScalars.count == 64 && body.unicodeScalars.allSatisfy(isHex)
        }
        guard !hex.isEmpty else { return false }
        if pieces.count == hex.count { return true }
        // A word that names a key counts with punctuation around it too ("key;", "(key)",
        // "key."): the same trimming the hex piece gets above (security L7, round 2).
        return pieces.contains { keyWords.contains(String($0).trimmingCharacters(in: CharacterSet.alphanumerics.inverted)) }
    }

    private static func isHex(_ scalar: Unicode.Scalar) -> Bool {
        (48...57).contains(scalar.value) || (97...102).contains(scalar.value)
    }

    private static func isLetter(_ scalar: Unicode.Scalar) -> Bool {
        (97...122).contains(scalar.value)
    }
}
