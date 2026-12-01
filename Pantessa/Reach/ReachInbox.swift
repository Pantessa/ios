#if DEBUG
import SwiftUI

// Squad ios-act, lane reach: how the Home Screen action and the intents reach the app.
//
// They do not get a road of their own. Each one makes a LINK (`pantessa://ask?q=…` or
// `pantessa://t/<SYMBOL>`) and leaves it here; `RootView` takes it and hands it to
// `route(_:)`, the same function a link from Safari or the Camera goes through. So there
// is one reading of what comes from outside, and it is the one pinned in the tests.

/// The one link waiting to be routed. The newest wins: nothing queues up.
@MainActor @Observable
final class ReachInbox {
    static let shared = ReachInbox()

    private(set) var pending: URL?

    /// Only the two kinds of link this lane makes are let in: an ask link and a market
    /// link. A sign-in return, a pair link or anything else is dropped here, so the inbox
    /// can never be a second way to the account or the wallet.
    func deliver(_ url: URL) {
        guard AskLink(url: url) != nil || MarketLink(url: url) != nil else { return }
        pending = url
    }

    /// The waiting link, once.
    func take() -> URL? {
        defer { pending = nil }
        return pending
    }
}

extension View {
    /// Hands whatever the Home Screen action or an intent left in the inbox to `route`,
    /// at launch and while the app runs.
    func reachInbox(_ route: @escaping (URL) -> Void) -> some View {
        modifier(ReachInboxModifier(route: route))
    }
}

private struct ReachInboxModifier: ViewModifier {
    let route: (URL) -> Void
    @Environment(AppRouter.self) private var router: AppRouter?
    /// `-reachProbe YES`: the last Ask request the router was given, for UI tests.
    @State private var lastAsk: String?

    func body(content: Content) -> some View {
        content
            .onChange(of: ReachInbox.shared.pending, initial: true) { _, waiting in
                guard waiting != nil, let url = ReachInbox.shared.take() else { return }
                route(url)
            }
            .onChange(of: router?.ask?.id, initial: true) { _, _ in
                if DebugLaunch.reachProbe, let ask = router?.ask { lastAsk = ask.text }
            }
            .overlay(alignment: .topLeading) {
                if DebugLaunch.reachProbe {
                    // Nothing to see: one point, clear. It only speaks to a UI test.
                    Color.clear
                        .frame(width: 1, height: 1)
                        .accessibilityElement()
                        .accessibilityIdentifier("reach-probe")
                        .accessibilityLabel(lastAsk.map { "ask=\($0)" } ?? "ask=nil")
                }
            }
    }
}
#endif
