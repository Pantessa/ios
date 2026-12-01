#if DEBUG
import AppIntents
import Foundation

// Squad ios-act, lane reach: Pantessa in Spotlight, Siri, the Action button and Shortcuts.
//
// Two intents, and both only OPEN the app on a screen:
//   "Ask Pantessa"  → the prompt, with the sentence typed in. The person presses Go.
//   "Open a chart"  → that market's chart.
// Neither reads a sentence, builds a trade, signs or sends. Each leaves one typed request
// in the inbox (`ReachRequest`), and the router shows the screen: the same `router.open`
// an ask link goes through, and the same `router.openChart` a tap on a market leads to.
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
enum ReachIntentRequest {
    /// The prompt for a sentence, cleaned and capped as a link's is. Nothing typed is the
    /// blank prompt.
    static func ask(_ sentence: String?) throws -> ReachRequest {
        guard let link = AskLink(text: sentence ?? "") else { throw ReachIntentError.tooLong }
        return .ask(link)
    }

    /// The chart for what was typed or said: a symbol the app charts ("eth", "$ETH"), or a
    /// market's full name ("Ethereum") when exactly one market has it. Anything else opens
    /// nothing: the app never guesses a market near the one asked for.
    static func chart(_ spoken: String, in catalog: MarketCatalog = .bundled) throws -> ReachRequest {
        var typed = spoken.trimmingCharacters(in: .whitespacesAndNewlines)
        if typed.hasPrefix("$") { typed.removeFirst() }
        if let market = catalog.market(typed.uppercased()) { return .chart(symbol: market.symbol) }
        let named = catalog.all.filter { $0.name.caseInsensitiveCompare(typed) == .orderedSame }
        guard named.count == 1 else { throw ReachIntentError.noSuchMarket }
        return .chart(symbol: named[0].symbol)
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
        ReachInbox.shared.deliver(try ReachIntentRequest.ask(sentence))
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
        ReachInbox.shared.deliver(try ReachIntentRequest.chart(market))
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
