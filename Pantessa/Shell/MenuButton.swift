import SwiftUI

// Squad ios-seamless, foundation. The top-left button on every root screen: it opens the
// left menu (account, Links, About). Lane `shell` owns this file and the menu itself; any
// lane may PLACE `MenuButton()` in a toolbar it owns, where `AccountButton()` used to be.

struct MenuButton: View {
    /// Optional: a harness that shows a screen by itself has no router.
    @Environment(AppRouter.self) private var router: AppRouter?

    var body: some View {
        Button { router?.openMenu() } label: {
            // The glyph alone: the bar gives one icon its round 44 point button, the same
            // one it gives Back, so the top left is one shape on every screen.
            Image(systemName: "line.3.horizontal")
        }
        .accessibilityLabel("Menu")
        .accessibilityIdentifier("menu-button")
    }
}
