import SwiftUI

// Squad ios-seamless, lane shell. The app's frame: two tabs in the bar (Markets, Wallet)
// and one menu at the left edge for the rest (the account, Links, About).
//
// This file is the part with no view in it: where a tab value puts a person, how wide the
// menu is, and where a drag settles. `ShellFrame` draws it; the tests pin it.
//
// Nothing here signs, sends or opens a link. The menu and its pages are drawn inside the
// app's own root view, never as a sheet, so they cannot cover a sheet: a trade or send on
// its review is always above them.

enum Shell {
    /// A screen behind the menu. It covers the app and goes back to where the person was.
    enum Page: String, Equatable, Sendable {
        case links, about

        var tab: RootView.Tab {
            switch self {
            case .links: return .links
            case .about: return .about
            }
        }
    }

    /// Where a value of `AppRouter.tab` puts a person: on a tab in the bar, or on a page
    /// over it. `router.tab = .links` still works for every caller; it opens the page.
    static func page(for tab: RootView.Tab) -> Page? {
        switch tab {
        case .markets, .wallet: return nil
        case .links: return .links
        case .about: return .about
        }
    }

    /// The menu's width on a screen that wide: most of the screen, never wider than a
    /// phone's menu should be, and always leaving a strip of the app to press.
    static func menuWidth(screen: CGFloat) -> CGFloat {
        min(320, max(240, (screen * 0.82).rounded()))
    }

    /// How far a finger that moved `translation` points has pulled something `extent`
    /// points wide: 0 to 1, then a little further against resistance (the pull past the
    /// end that tells a person there is no more).
    static func pull(_ translation: CGFloat, extent: CGFloat) -> CGFloat {
        guard extent > 0 else { return 0 }
        let raw = translation / extent
        if raw <= 0 { return 0 }
        if raw <= 1 { return raw }
        return 1 + min(0.06, (raw - 1) * 0.12)
    }

    /// Where a drag settles when the finger lifts: `true` is the far end (open for the
    /// menu, gone for a page). A flick decides by its direction; a slow drag by where it
    /// stopped. `velocity` is points per second along the drag, positive toward the far end.
    static func settles(progress: CGFloat, velocity: CGFloat, extent: CGFloat) -> Bool {
        guard extent > 0 else { return progress >= 0.5 }
        if velocity > 420 { return true }
        if velocity < -420 { return false }
        // Where it would coast to in the next fifth of a second.
        return progress + velocity * 0.2 / extent >= 0.5
    }

    /// The settle: quick, heavy, no bounce you can see.
    static let settle: Animation = .interpolatingSpring(mass: 1, stiffness: 320, damping: 32)
    /// Under Reduce Motion nothing slides: a short fade.
    static let fade: Animation = .easeOut(duration: 0.18)

    static func motion(reduce: Bool) -> Animation { reduce ? fade : settle }

    /// The dim over the app while the menu is fully open.
    static let dim = 0.56

    /// "1.0 (1)": the version and the build, for the menu's foot.
    static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    /// Who is connected, for the menu's head: the handle when the account has one, and
    /// the short address. Nil when nobody is.
    static func who(handle: String?, address: String?) -> (name: String, detail: String?)? {
        let handle = handle?.trimmingCharacters(in: .whitespacesAndNewlines)
        let short = address.map(WalletAddress.short)
        if let handle, !handle.isEmpty { return (handle, short) }
        if let short { return (short, nil) }
        return nil
    }
}

/// What the screens behind the menu tell the frame, so the right swipe wins.
@MainActor @Observable
final class ShellState {
    /// How many screens are pushed on the open page's own stack. Above zero, a swipe
    /// from the left edge is that stack's back swipe, not the page's.
    var pageDepth = 0
    /// The last `Account.attention` Links answered. Links is made each time it opens, so
    /// without this one pair link would bring the account flow up on every visit.
    var attentionSeen = 0
}

private struct ShellCloseKey: EnvironmentKey {
    static let defaultValue: (@MainActor () -> Void)? = nil
}

extension EnvironmentValues {
    /// Inside a page opened from the menu: goes back to where the person was. Nil when the
    /// screen is shown some other way (a harness, a preview).
    var shellClose: (@MainActor () -> Void)? {
        get { self[ShellCloseKey.self] }
        set { self[ShellCloseKey.self] = newValue }
    }
}

/// The top-left button of a page opened from the menu: back to where the person was.
struct ShellBackButton: View {
    @Environment(\.shellClose) private var close

    var body: some View {
        if let close {
            Button { close() } label: {
                // The system's own Back, as on a chart or the Apps list: the same glyph,
                // weight and colour in the same round button the bar draws for one icon.
                Image(systemName: "chevron.backward")
                    .fontWeight(.semibold)
                    .foregroundStyle(Palette.text)
            }
            .accessibilityLabel("Back")
            .accessibilityIdentifier("shell-back")
        }
    }
}
