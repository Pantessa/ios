#if DEBUG
import AppIntents
import Foundation

// Squad ios-act, lane reach: Pantessa in Spotlight, Siri, the Action button and Shortcuts.
//
// Two intents, and both only OPEN the app on a screen:
//   "Ask Pantessa"  → the prompt, with the sentence typed in. The person presses Go.
//   "Open a chart"  → that market's chart.
// Neither reads a sentence, builds a trade, signs or sends. Each makes the same link a
// person could tap (`pantessa://ask?q=…`, `pantessa://t/<SYMBOL>`) and leaves it in the
// inbox for `route(_:)`, so an intent can do nothing a link cannot.
//
// The whole file is inside `#if DEBUG`: no Release build declares an intent.

/// What an intent says when it cannot open what was asked for.
enum ReachIntentError: Error, Equatable, CustomLocalizedStringResourceConvertible {
    case tooLong
    case noSuchMarket

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .tooLong: return "That is too long for the prompt. Keep it under 280 characters."
        case .noSuchMarket: return "Pantessa does not chart that market."
        }
    }
}

/// The pure half of the intents, so every case can be tested without the system.
enum ReachIntentLink {
    /// The ask link for a sentence. Nothing typed is the blank prompt.
    static func ask(_ sentence: String?) throws -> URL {
        guard let url = AskLink.url(text: sentence ?? "") else { throw ReachIntentError.tooLong }
        return url
    }

    /// The chart link for what was typed or said: a symbol the app charts ("eth", "$ETH"),
    /// or a market's full name ("Ethereum") when exactly one market has it. Anything else
    /// opens nothing: the app never guesses a market near the one asked for.
    static func chart(_ spoken: String, in catalog: MarketCatalog = .bundled) throws -> URL {
        var typed = spoken.trimmingCharacters(in: .whitespacesAndNewlines)
        if typed.hasPrefix("$") { typed.removeFirst() }
        let symbol: String
        if let market = catalog.market(typed.uppercased()) {
            symbol = market.symbol
        } else {
            let named = catalog.all.filter { $0.name.caseInsensitiveCompare(typed) == .orderedSame }
            guard named.count == 1 else { throw ReachIntentError.noSuchMarket }
            symbol = named[0].symbol
        }
        // The link is read back by the app's own parser: what it refuses, the intent refuses.
        guard let url = URL(string: "pantessa://t/\(symbol)"),
              MarketLink(url: url)?.destination == .chart(symbol: symbol)
        else { throw ReachIntentError.noSuchMarket }
        return url
    }
}

struct AskPantessaIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask Pantessa"
    static let description = IntentDescription(
        "Opens Pantessa with your sentence typed in. Nothing runs until you press Go."
    )
    static let openAppWhenRun = true

    @Parameter(title: "Sentence", description: "What you want to do, in your own words.")
    var sentence: String?

    @MainActor
    func perform() async throws -> some IntentResult {
        ReachInbox.shared.deliver(try ReachIntentLink.ask(sentence))
        return .result()
    }
}

struct OpenChartIntent: AppIntent {
    static let title: LocalizedStringResource = "Open a chart"
    static let description = IntentDescription("Opens a market's chart in Pantessa.")
    static let openAppWhenRun = true

    @Parameter(title: "Market", description: "A symbol, like ETH or AAPL.", requestValueDialog: "Which market?")
    var market: String

    @MainActor
    func perform() async throws -> some IntentResult {
        ReachInbox.shared.deliver(try ReachIntentLink.chart(market))
        return .result()
    }
}

/// What makes the two intents show up without any setup: in Spotlight, in the Shortcuts
/// app, as choices for the Action button, and to Siri by these phrases.
struct ReachShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AskPantessaIntent(),
            phrases: ["Ask \(.applicationName)", "Ask \(.applicationName) something"],
            shortTitle: "Ask",
            systemImageName: "text.cursor"
        )
        AppShortcut(
            intent: OpenChartIntent(),
            phrases: ["Open a chart in \(.applicationName)", "Show a chart in \(.applicationName)"],
            shortTitle: "Open a chart",
            systemImageName: "chart.xyaxis.line"
        )
    }
}
#endif
