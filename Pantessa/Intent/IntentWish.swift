import Foundation

// The asset page's trade, slice 1 (2026-12-08). Nate: "allow users to input what they want
// to buy or sell, then we take them to the page on how to get it done with their holdings."
//
// This file is the first half: what a person says they want of the market on screen, and
// the one sentence that says it. Pure, no network.
//
// The sentence is the site's own grammar ("Buy $50 of BTC"), the same words the prompt's
// examples offer on a chart (`AskExamples`). It is composed from a side, digits the person
// typed and the market's ticker: nothing in it comes from anywhere else, so it can never
// carry an address, a name or a second instruction.

/// What a person wants of one market: a side and a size in dollars.
struct IntentWish: Equatable, Sendable {
    enum Side: String, CaseIterable, Sendable {
        case buy = "Buy"
        case sell = "Sell"
    }

    /// The market's ticker: capitals and digits only (`IntentWish.symbol`).
    let symbol: String
    let side: Side
    /// Dollars as canonical digits ("50", "12.5"): ASCII, one point at most.
    let digits: String

    /// "Buy $50 of BTC" · "Sell $12.50 of SOL".
    var sentence: String { "\(side.rawValue) $\(digits) of \(symbol)" }

    /// "$50"
    var amountText: String { "$\(digits)" }

    /// The size as a number. The digits were checked when the wish was made.
    var dollars: Double { Double(digits) ?? 0 }

    // MARK: Reading what was typed

    /// The site's route table sizes an order between these (`/api/markets/routes`: an
    /// amount outside them is silently read as $50, so the phone never sends one).
    static let least = 1.0
    static let most = 100_000.0
    static let places = 2

    /// Why typed digits are not an amount yet.
    enum Problem: Error, Equatable, Sendable {
        /// Nothing typed, or only zeros so far: no sentence, and nothing to say about it.
        case empty
        /// Not a plain number.
        case notANumber
        case tooManyPlaces
        case tooSmall
        case tooLarge

        var sentence: String? {
            switch self {
            case .empty: return nil
            case .notANumber: return "Use digits and one decimal point."
            case .tooManyPlaces: return "Dollars go to the cent here."
            case .tooSmall: return "The smallest size here is $1."
            case .tooLarge: return "The largest size here is $100,000."
            }
        }
    }

    /// A ticker fit to put in a sentence, or nil: 1 to 10 ASCII capitals and digits. The
    /// prompt's own rule (`AskExamples.clean`), so the two never disagree about a market.
    static func symbol(_ raw: String) -> String? { AskExamples.clean(raw) }

    /// The wish these digits make. `decimalMark` is the mark this iPhone's keyboard types:
    /// a comma is read as the point only where the keyboard types one, as on the trade
    /// sheet. Elsewhere "1,234" is refused, not guessed.
    static func read(symbol raw: String, side: Side, typed: String,
                     decimalMark: String = Locale.current.decimalSeparator ?? ".") -> Result<IntentWish, Problem> {
        guard let symbol = symbol(raw) else { return .failure(.notANumber) }
        var text = typed.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return .failure(.empty) }
        if decimalMark == ",", !text.contains("."), text.filter({ $0 == "," }).count == 1 {
            text = text.replacingOccurrences(of: ",", with: ".")
        }
        // "5." while the cents are still being typed is five so far.
        if text.count > 1, text.hasSuffix("."), text.filter({ $0 == "." }).count == 1 { text.removeLast() }
        guard let digits = AskReader.canonical(text) else { return .failure(.notANumber) }
        let parts = digits.split(separator: ".", omittingEmptySubsequences: false)
        if parts.count == 2, parts[1].count > places { return .failure(.tooManyPlaces) }
        guard digits.contains(where: { $0 != "0" && $0 != "." }) else { return .failure(.empty) }
        guard parts[0].count <= 6, let value = Double(digits), value <= most else { return .failure(.tooLarge) }
        guard value >= least else { return .failure(.tooSmall) }
        return .success(IntentWish(symbol: symbol, side: side, digits: digits))
    }

    /// Dollars as digits for the field, rounded DOWN to the cent ("36.06"), or nil under $1.
    /// Used to fill the field with what a holding is worth: never more than is held.
    static func digits(forDollars value: Double) -> String? {
        guard value.isFinite, value >= least else { return nil }
        let cents = (min(value, most) * 100).rounded(.down)
        let whole = Int(cents) / 100
        let rest = Int(cents) % 100
        if rest == 0 { return "\(whole)" }
        return rest % 10 == 0 ? "\(whole).\(rest / 10)" : "\(whole).\(rest < 10 ? "0" : "")\(rest)"
    }
}
