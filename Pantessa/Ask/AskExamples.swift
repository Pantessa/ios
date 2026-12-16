import Foundation

// What the prompt offers before anything is typed. It depends on where the prompt was
// opened from (`AskContext`): on a chart the examples are about that market, from a
// holding about that holding. Pure. An example only ever fills the field; the line
// under the field then says what Go would do with it, as for typed words.
//
// A symbol arrives from another screen (and, for a holding, from the site), so it is
// checked here before it is put into a sentence: plain capitals and digits only.
// Anything else gets the plain examples.

enum AskExamples {
    struct List: Equatable {
        /// The small label above the examples: "Try", or the market or holding they are about.
        let title: String
        /// Sentences. One that ends in a space is waiting for an address.
        let sentences: [String]
    }

    static let plain = List(title: "Try", sentences: ["Swap $5 of ETH to USDC", "Send 5 USDC to ", "Show me BTC", "Buy $10 of AAPL"])

    /// Squad ios-plan: the one sentence that is a wish, offered from a USDC holding on
    /// Base, and only when a recipe on the phone lends USDC. The phone's own words for it
    /// (`PlanWords`), so the reader reads it back. Nil with no such offer.
    static func lend(_ symbol: String, offers: [PlanOffer]) -> String? {
        guard let offer = offers.first(where: { $0.verb == .supply && $0.tokens.contains(symbol) }) else { return nil }
        return PlanWords.sentence(.supply, app: offer.app, token: symbol, amount: .exact("5"))
    }

    static func list(for context: AskContext?, markets: AskMarkets = .bundled, offers: [PlanOffer] = PlanSay.offers) -> List {
        switch context {
        case nil:
            return plain
        case .market(let raw, _):
            guard let symbol = clean(raw) else { return plain }
            // The app trades ETH (against USDC, on Base). Any other market: the same two
            // sentences, which pantessa.com reads. The line under the field says which.
            let dollars = symbol == "ETH" ? "$5" : "$10"
            return List(title: symbol, sentences: ["Buy \(dollars) of \(symbol)", "Sell \(dollars) of \(symbol)"])
        case .holding(let raw, let chainId):
            guard let symbol = clean(raw) else { return plain }
            let chart = markets.symbols.contains(symbol) ? ["Chart \(symbol)"] : []
            if chainId == base {
                if symbol == "ETH" { return List(title: "Your ETH", sentences: ["Sell $5 of ETH", "Send 0.001 ETH to "] + chart) }
                if symbol == "USDC" {
                    // The list does not grow: lending takes the place of a dollar's chart,
                    // which shows a flat line.
                    let last = lend(symbol, offers: offers).map { [$0] } ?? chart
                    return List(title: "Your USDC", sentences: ["Buy $5 of ETH", "Send 5 USDC to "] + last)
                }
            }
            // Held on another chain, or another token: the site moves it. Naming the chain
            // keeps the sentence about THIS holding, not the same token somewhere else.
            // A chain with no name here gets no sentence about moving it: without the
            // chain, "Sell $5 of ETH" would be read as the ETH on Base.
            guard let chain = chainName(chainId) else {
                return chart.isEmpty ? plain : List(title: "Your \(symbol)", sentences: chart)
            }
            let sell = symbol == "USDC" ? "Swap 5 USDC to ETH on \(chain)" : "Sell $5 of \(symbol) on \(chain)"
            return List(title: "Your \(symbol) on \(chain)", sentences: [sell] + chart)
        }
    }

    static let base = 8453

    /// The chains whose names the site's chat is known to read. Others are not named.
    static func chainName(_ chainId: Int) -> String? {
        switch chainId {
        case 1: return "Ethereum"
        case 8453: return "Base"
        case 42161: return "Arbitrum"
        case 10: return "Optimism"
        default: return nil
        }
    }

    /// A ticker fit to put in a sentence: 1 to 10 ASCII letters and digits, in capitals.
    static func clean(_ symbol: String) -> String? {
        let trimmed = symbol.trimmingCharacters(in: .whitespaces).uppercased()
        guard (1...10).contains(trimmed.unicodeScalars.count),
              trimmed.unicodeScalars.allSatisfy({ (65...90).contains($0.value) || (48...57).contains($0.value) }) else { return nil }
        return trimmed
    }
}

/// Words put into the prompt by something other than the keyboard (the router, a link,
/// a launch argument). They are typed in and nothing more: line breaks become spaces,
/// because Return is what runs a sentence. Words longer than the reader's own limit are
/// refused whole, never cut: half a sentence can mean something else.
enum AskSeed {
    static func clean(_ text: String) -> String {
        let trimmed = flat(text).trimmingCharacters(in: .whitespaces)
        return trimmed.count <= AskReader.maxLength ? trimmed : ""
    }

    /// Every line break and control character as a space. Nothing else is touched.
    static func flat(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { isBreak($0) ? " " : $0 }))
    }

    static func hasBreak(_ text: String) -> Bool { text.unicodeScalars.contains(where: isBreak) }

    private static func isBreak(_ scalar: Unicode.Scalar) -> Bool {
        CharacterSet.newlines.contains(scalar) || CharacterSet.controlCharacters.contains(scalar)
    }
}

/// What a change to the prompt's field means (security M4, 2026-12-01). Return, typed at
/// the end of the words, runs them. A line break that arrives any other way (a paste of
/// several lines, a paste that ends in one, Return in the middle) is not a decision to
/// run anything: it becomes a space and the words wait for Go.
enum AskField {
    enum Change: Equatable {
        /// No line break: ordinary typing.
        case typed
        /// Return at the end of these words: run them.
        case run(String)
        /// Line breaks turned into spaces. Nothing runs.
        case flattened(String)
    }

    static func change(from old: String, to new: String) -> Change {
        guard AskSeed.hasBreak(new) else { return .typed }
        // Exactly one "\n" added at the very end of words that had none: the Return key.
        // (Compared as text: "\r\n" is one character in Swift and is not "\n".)
        if new == old + "\n", !AskSeed.hasBreak(old), !old.trimmingCharacters(in: .whitespaces).isEmpty {
            return .run(old)
        }
        return .flattened(AskSeed.flat(new))
    }
}
