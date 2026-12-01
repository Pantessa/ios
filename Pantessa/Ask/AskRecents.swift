#if DEBUG
// Ask, squad ios-act (2026-12-01). Debug builds only, like the prompt it serves.
import Foundation
import Observation

// The last few sentences that led somewhere, kept on this iPhone only (UserDefaults,
// never sent anywhere). They replace "Try" in the
// prompt. A tap types one back in; it never runs it.
//
// What is never kept: a sentence with an address or a name of a person in it. The
// rule is wide on purpose (`keepable`): anything that looks like an address on any
// chain, a transaction hash, an ENS or domain name, an email or an @handle.

enum AskRecents {
    /// How many are kept, and shown.
    static let limit = 4
    static let key = "ask.recents.v1"

    /// May this sentence be kept? False for anything that could name a person or a wallet.
    static func keepable(_ sentence: String) -> Bool {
        let trimmed = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= AskReader.maxLength else { return false }
        // One line of plain text. (A line break in the field is what runs a sentence.)
        guard !trimmed.unicodeScalars.contains(where: { CharacterSet.newlines.contains($0) || CharacterSet.controlCharacters.contains($0) }) else { return false }
        let lower = trimmed.lowercased()
        // "0x…" of any length: a whole address, a mistyped one, a hash.
        guard !lower.contains("0x"), !lower.contains("@") else { return false }
        for piece in lower.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }) {
            var word = String(piece)
            while let last = word.last, ".,!?".contains(last) { word.removeLast() }
            // A long unbroken run of letters and digits: an address on another chain
            // (Solana, Bitcoin), a hash, a key. No ticker or amount is this long.
            if word.count >= 20 { return false }
            // letters.letters: "vitalik.eth", "name.base.eth", a domain. "$1.32" is digits.
            let parts = word.split(separator: ".", omittingEmptySubsequences: false)
            if parts.count > 1, parts.dropFirst().contains(where: { $0.first?.isLetter == true }) { return false }
        }
        return true
    }

    /// The stricter rule for a sentence the app did NOT understand and handed to
    /// pantessa.com: it could be anything, pasted by mistake. Kept only when it is short
    /// like a command: two to eleven words. One word alone can be a password; twelve
    /// words or more can be a recovery phrase. Neither is ever kept.
    static let handOffWords = 2...11

    static func keepableHandOff(_ sentence: String) -> Bool {
        guard keepable(sentence) else { return false }
        let words = sentence.split(whereSeparator: { $0 == " " || $0 == "\t" }).count
        return handOffWords.contains(words)
    }

    /// The list with this sentence put first. The same words in other capitals count
    /// as the same sentence. An unkeepable sentence leaves the list as it was.
    static func adding(_ sentence: String, to list: [String], handedOff: Bool = false) -> [String] {
        let trimmed = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard handedOff ? keepableHandOff(trimmed) : keepable(trimmed) else { return list }
        let rest = list.filter { $0.caseInsensitiveCompare(trimmed) != .orderedSame }
        return Array(([trimmed] + rest).prefix(limit))
    }

    /// What was stored, cleaned again on the way in: storage is not trusted either.
    static func cleaned(_ stored: [String]) -> [String] {
        var out: [String] = []
        for sentence in stored where keepable(sentence) {
            let trimmed = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
            if !out.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) { out.append(trimmed) }
        }
        return Array(out.prefix(limit))
    }
}

@MainActor @Observable
final class AskRecentsStore {
    static let shared: AskRecentsStore = {
        // `-askRecents "Chart BTC|Buy $5 of ETH"` (or `none`): a list for this launch
        // only, never written to the phone, so screenshots and UI tests start the same.
        if let seed = DebugLaunch.askRecents {
            let list = seed.lowercased() == "none" ? [] : seed.split(separator: "|").map(String.init)
            return AskRecentsStore(defaults: nil, seed: list)
        }
        return AskRecentsStore(defaults: .standard)
    }()

    private(set) var list: [String]
    @ObservationIgnored private let defaults: UserDefaults?

    /// `defaults: nil` keeps the list in memory only.
    init(defaults: UserDefaults?, seed: [String] = []) {
        self.defaults = defaults
        list = AskRecents.cleaned(defaults?.stringArray(forKey: AskRecents.key) ?? seed)
    }

    /// A sentence that led somewhere. One with an address in it is dropped here.
    /// `handedOff`: the app did not understand it and the person tapped through to
    /// pantessa.com; the stricter rule applies (`AskRecents.keepableHandOff`).
    func remember(_ sentence: String, handedOff: Bool = false) {
        let next = AskRecents.adding(sentence, to: list, handedOff: handedOff)
        guard next != list else { return }
        list = next
        defaults?.set(next, forKey: AskRecents.key)
    }

    func clear() {
        list = []
        defaults?.removeObject(forKey: AskRecents.key)
    }
}
#endif
