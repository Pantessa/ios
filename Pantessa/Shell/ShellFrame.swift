import SwiftUI
import UIKit

// Squad ios-seamless, lane shell. The app's frame, drawn over the tabs:
//
//   the tabs (Markets, Wallet)
//   a dim                       while the menu is open
//   the menu                    slides in from the left, follows the finger
//   a page (Links or About)     slides in from the right over everything, like a push
//
// `router.menu` opens and closes the menu. `router.tab = .links` or `.about` opens that
// page from anywhere; a tab in the bar closes it. Back, or a drag from the left edge,
// returns to the tab the person was on.
//
// All of it is drawn inside the root view, not presented: a sheet (a trade or a send on
// its review, the prompt, the account flow) is always above it, and the menu refuses to
// open while one is up. Opening a page never touches a tab's own stack of screens.

struct ShellFrame<Tabs: View>: View {
    @ViewBuilder private let tabs: (Binding<RootView.Tab>) -> Tabs

    @Environment(AppRouter.self) private var router
    @Environment(Account.self) private var account
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    @State private var state = ShellState()
    /// The tab in the bar: where a page goes back to.
    @State private var barTab: RootView.Tab
    /// The menu as drawn. Follows `router.menu`.
    @State private var menuShown: Bool
    /// The menu under a finger: how open it is, 0 to 1 and a touch past.
    @State private var menuDrag: CGFloat?
    /// The page as drawn. Follows `router.tab`.
    @State private var page: Shell.Page?
    /// The page under a finger: points dragged toward the right edge.
    @State private var pageDrag: CGFloat?
    @State private var showAccount = false
    @State private var screenWidth: CGFloat = 393
    @AccessibilityFocusState private var menuFocused: Bool

    /// `start` and `menu` are where the router stands at launch, so the first frame is right.
    init(start: RootView.Tab, menu: Bool, @ViewBuilder tabs: @escaping (Binding<RootView.Tab>) -> Tabs) {
        self.tabs = tabs
        let page = Shell.page(for: start)
        _page = State(initialValue: page)
        _barTab = State(initialValue: page == nil ? start : .markets)
        _menuShown = State(initialValue: menu && page == nil)
    }

    private var motion: Animation { Shell.motion(reduce: reduceMotion) }
    private var menuWidth: CGFloat { Shell.menuWidth(screen: screenWidth) }
    /// How open the menu is right now.
    private var progress: CGFloat { menuDrag ?? (menuShown ? 1 : 0) }
    private var menuVisible: Bool { menuShown || menuDrag != nil }
    private var accountReason: AccountFlow.Reason {
        account.notice.map { .reconnect($0) } ?? .manual
    }

    var body: some View {
        ZStack(alignment: .leading) {
            tabs(Binding(
                get: { barTab },
                set: { barTab = $0; router.tab = $0 }
            ))
            .accessibilityHidden(menuVisible || page != nil)
            .zIndex(0)

            dim.zIndex(1)
            menu.zIndex(2)

            if let page {
                // The app steps back a little while a page is over it.
                Color.black
                    .opacity(0.32 * (1 - min(1, (pageDrag ?? 0) / max(screenWidth, 1))))
                    .ignoresSafeArea()
                    .transition(.opacity)
                    .zIndex(3)
                pageView(page)
                    .zIndex(4)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { screenWidth = $0 }
        .background {
            EdgePan(allowed: edgeAllowed, changed: edgeChanged, ended: edgeEnded)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
        .environment(state)
        .onChange(of: router.menu, initial: true) { _, open in menuAsked(open) }
        .onChange(of: router.tab) { _, tab in tabAsked(tab) }
        // Something else asked for the screen (a chart, a place on Wallet): the menu gets
        // out of its way.
        .onChange(of: router.chart, initial: true) { _, chart in if chart != nil { closeMenu() } }
        .onChange(of: router.wallet, initial: true) { _, place in if place != nil { closeMenu() } }
        // The menu never waits under a sheet. One that rises while it is open (the prompt
        // with words from a link, a chart that arrived) finds the menu gone when it closes.
        // Looked at, not observed: the Ask icon takes its request before this view hears of it.
        .task(id: menuShown) {
            while menuShown, !Task.isCancelled {
                if Presented.anything {
                    putMenuAway()
                    return
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        // The person left the app (a link in the menu's foot, another app): they come back
        // to the app, not to a menu left open over it.
        .onChange(of: scenePhase) { _, phase in if phase == .background { putMenuAway() } }
        .accountFlow(isPresented: $showAccount, reason: accountReason)
    }

    // MARK: The dim

    private var dim: some View {
        Color.black
            .opacity(Shell.dim * min(1, progress))
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture { closeMenu() }
            .gesture(closeDrag)
            .allowsHitTesting(menuVisible)
            .accessibilityElement()
            .accessibilityLabel("Close menu")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { closeMenu() }
            .accessibilityIdentifier("menu-scrim")
            .accessibilityHidden(!menuShown)
            .background {
                // Escape on a keyboard closes the menu.
                if menuShown {
                    Button("Close menu") { closeMenu() }
                        .keyboardShortcut(.cancelAction)
                        .opacity(0)
                        .accessibilityHidden(true)
                }
            }
    }

    // MARK: The menu

    private var menu: some View {
        SideMenu(pick: picked)
            .frame(width: menuWidth)
            .frame(maxHeight: .infinity)
            .background(alignment: .trailing) {
                // Wider than the panel on its left, so the pull past open shows no gap.
                Palette.background
                    .frame(width: menuWidth + 160)
                    .ignoresSafeArea()
            }
            .overlay(alignment: .trailing) {
                Rectangle().fill(Palette.hairline).frame(width: 1).ignoresSafeArea()
            }
            .offset(x: reduceMotion ? 0 : (progress - 1) * menuWidth)
            .opacity(reduceMotion ? min(1, progress) : 1)
            .simultaneousGesture(closeDrag)
            .allowsHitTesting(menuShown)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape) { closeMenu() }
            .accessibilityIdentifier("side-menu")
            .accessibilityFocused($menuFocused)
            .accessibilityHidden(!menuShown)
    }

    /// A drag left on the menu or on the dim closes it; it follows the finger.
    private var closeDrag: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .onChanged { value in
                // A drag that starts up or down belongs to the menu's own scroll.
                guard menuShown, menuDrag != nil || abs(value.translation.width) > abs(value.translation.height) else { return }
                menuDrag = Shell.pull(menuWidth + value.translation.width, extent: menuWidth)
            }
            .onEnded { value in
                guard let at = menuDrag else { return }
                let open = Shell.settles(progress: min(1, at), velocity: value.velocity.width, extent: menuWidth)
                settleMenu(open)
            }
    }

    private func picked(_ pick: SideMenu.Pick) {
        switch pick {
        case .account:
            showAccount = true
            closeMenu()
        case .page(let page):
            // The page slides over the menu; the menu is put away under it.
            router.tab = page.tab
        }
    }

    private func closeMenu() {
        router.menu = false
    }

    /// The finger lifted: finish the move from where it is.
    private func settleMenu(_ open: Bool) {
        withAnimation(motion) {
            menuShown = open
            menuDrag = nil
        }
        router.menu = open
        if open { menuOpened() }
    }

    private func menuOpened() {
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            if menuShown { menuFocused = true }
        }
    }

    /// `router.menu` changed: a button, a launch argument, or our own settle.
    private func menuAsked(_ open: Bool) {
        guard open != menuShown else { return }
        if open {
            // Never over a page, and never under a sheet.
            guard page == nil, !Presented.anything else {
                router.menu = false
                return
            }
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            withAnimation(motion) { menuShown = true }
            menuOpened()
        } else {
            withAnimation(motion) {
                menuShown = false
                menuDrag = nil
            }
        }
    }

    /// The menu goes away with no motion of its own (a page has covered it).
    private func putMenuAway() {
        guard menuShown || menuDrag != nil || router.menu else { return }
        var quiet = Transaction()
        quiet.disablesAnimations = true
        withTransaction(quiet) {
            menuShown = false
            menuDrag = nil
        }
        router.menu = false
    }

    // MARK: A page

    @ViewBuilder
    private func pageView(_ page: Shell.Page) -> some View {
        Group {
            switch page {
            case .links: LinksView()
            case .about: AboutView()
            }
        }
        .environment(\.shellClose) { closePage() }
        .background(Palette.background.ignoresSafeArea())
        .overlay(alignment: .leading) {
            Rectangle().fill(Palette.hairline).frame(width: 1).ignoresSafeArea().offset(x: -1)
        }
        .offset(x: pageDrag ?? 0)
        .id(page)
        .transition(reduceMotion ? .opacity : .move(edge: .trailing))
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { closePage() }
    }

    /// Back to the tab the person was on.
    private func closePage() {
        router.tab = barTab
    }

    /// `router.tab` changed: a tab in the bar, or a page over it.
    private func tabAsked(_ tab: RootView.Tab) {
        if let target = Shell.page(for: tab) {
            guard page != target else { return }
            // Security L3: a page never slides in under an open sheet (a pair link
            // followed while a trade or send is on its review). The screen stays as it
            // is; what asked is not lost (a pair code is offered when the person next
            // opens Links themselves). `menuAsked` and `edgeAllowed` refuse the same way.
            guard AppRouter.pageMayOpen(sheetUp: Presented.anything) else {
                router.tab = AppRouter.tabToKeep(page: page?.tab, bar: barTab)
                return
            }
            state.pageDepth = 0
            withAnimation(motion) {
                page = target
                pageDrag = nil
            } completion: {
                putMenuAway()
            }
        } else {
            barTab = tab
            if page != nil {
                withAnimation(motion) {
                    page = nil
                    pageDrag = nil
                }
            }
            // Something sent the person to a tab while the menu was open: get out of the way.
            if menuShown { closeMenu() }
        }
    }

    // MARK: The drag from the left edge

    /// Asked when a finger lands at the left edge.
    private func edgeAllowed() -> Bool {
        guard !Presented.anything else { return false }
        // On a page: its own stack's back swipe wins once something is pushed on it.
        if page != nil { return state.pageDepth == 0 }
        if menuShown { return false }
        // On a pushed screen (a chart, a holding) the back swipe wins.
        return !EdgePan.stackIsPushed()
    }

    private func edgeChanged(_ travelled: CGFloat) {
        if page != nil {
            pageDrag = max(0, travelled)
        } else {
            if menuDrag == nil {
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            }
            menuDrag = Shell.pull(travelled, extent: menuWidth)
        }
    }

    private func edgeEnded(_ travelled: CGFloat, _ velocity: CGFloat, _ cancelled: Bool) {
        if page != nil {
            let width = max(screenWidth, 1)
            if !cancelled, Shell.settles(progress: max(0, travelled) / width, velocity: velocity, extent: width) {
                closePage()
            } else {
                withAnimation(motion) { pageDrag = nil }
            }
        } else {
            guard let at = menuDrag else { return }
            settleMenu(!cancelled && Shell.settles(progress: min(1, at), velocity: velocity, extent: menuWidth))
        }
    }
}
