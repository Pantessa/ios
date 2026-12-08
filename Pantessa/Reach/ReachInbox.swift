import SwiftUI

// Squad ios-act, lane reach: how the Home Screen action and the intents reach the app.
//
// Each leaves ONE typed request here, and `RootView` hands it to the router:
//   .ask(AskLink)      → `router.open(_:)`, exactly what an ask link does: words typed, never run
//   .chart(symbol:)    → `router.openChart(_:)`: Markets, on that chart
// A request cannot carry a URL, so nothing left here can reach the account, the wallet's
// sign-in return or any other link the app handles. The router only puts a person in front
// of a screen.

/// What can be asked of the app from outside it, other than by a link.
enum ReachRequest: Equatable {
    /// The prompt, with these words typed in (cleaned and capped: `AskLink`).
    case ask(AskLink)
    /// A market's chart, by a symbol the app's catalog has.
    case chart(symbol: String)
}

/// The one request waiting to be shown. The newest wins: nothing queues up.
@MainActor @Observable
final class ReachInbox {
    static let shared = ReachInbox()

    private(set) var pending: ReachRequest?

    func deliver(_ request: ReachRequest) {
        pending = request
    }

    /// The waiting request, once.
    func take() -> ReachRequest? {
        defer { pending = nil }
        return pending
    }
}

extension AppRouter {
    /// A request from the Home Screen or an intent. Nothing here can do more than a tap
    /// on the Ask icon or on a market's row.
    func open(_ request: ReachRequest) {
        switch request {
        case .ask(let link): open(link)
        case .chart(let symbol): openChart(symbol)
        }
    }
}

extension View {
    /// Hands whatever the Home Screen action or an intent left in the inbox to the router,
    /// at launch and while the app runs.
    func reachInbox() -> some View {
        modifier(ReachInboxModifier())
    }
}

private struct ReachInboxModifier: ViewModifier {
    @Environment(AppRouter.self) private var router: AppRouter?
    /// `-reachProbe YES`: the last Ask request and the last chart the router was given.
    @State private var lastAsk: String?
    @State private var lastChart: String?
    /// Debug builds only: a Release build has no probe.
    private var probe: Bool {
        #if DEBUG
        return DebugLaunch.reachProbe
        #else
        return false
        #endif
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: ReachInbox.shared.pending, initial: true) { _, waiting in
                guard waiting != nil, let router, let request = ReachInbox.shared.take() else { return }
                router.open(request)
            }
            .onChange(of: router?.ask?.id, initial: true) { _, _ in
                if probe, let ask = router?.ask { lastAsk = ask.text }
            }
            .onChange(of: router?.chart, initial: true) { _, chart in
                if probe, let chart { lastChart = chart }
            }
            .overlay(alignment: .topLeading) {
                if probe {
                    // Nothing to see: two clear points. They only speak to a UI test.
                    VStack(spacing: 0) {
                        Color.clear
                            .frame(width: 1, height: 1)
                            .accessibilityElement()
                            .accessibilityIdentifier("reach-probe")
                            .accessibilityLabel(lastAsk.map { "ask=\($0)" } ?? "ask=nil")
                        Color.clear
                            .frame(width: 1, height: 1)
                            .accessibilityElement()
                            .accessibilityIdentifier("reach-probe-chart")
                            .accessibilityLabel(lastChart.map { "chart=\($0)" } ?? "chart=nil")
                    }
                }
            }
    }
}
