import SwiftUI

@main
struct PantessaApp: App {
    @State private var markets = MarketsStore()
    @State private var account = Account()
    @State private var links = LinksStore()
    // Onboarding (lane onboarding): first-run flows and market links.
    @State private var onboarding = Onboarding()
    // BEGIN lane reach (squad ios-act): the Home Screen "Ask" action needs an app delegate.
    @UIApplicationDelegateAdaptor(ReachAppDelegate.self) private var reach
    // END lane reach

    init() {
        // Lane extras: Geist labels on the system tab bar.
        TabBarLook.apply()
        #if DEBUG
        if DebugLaunch.resetAccount {
            KeychainVault().delete()
            _account = State(initialValue: Account())
        }
        if DebugLaunch.demoLinks, let sample = DebugLaunch.sampleLinks {
            let account = Account(demoHandle: "sample")
            let links = LinksStore(demo: sample)
            _account = State(initialValue: account)
            _links = State(initialValue: links)
        }
        // BEGIN stepped onboarding: `-onboardingConnected YES` = the demo account, to see steps 3/4 connected.
        if DebugLaunch.onboardingConnected, !DebugLaunch.demoLinks {
            _account = State(initialValue: Account(demoHandle: "sample"))
        }
        // END stepped onboarding
        // BEGIN lane account-flow: `-accountRemoved YES` = signed out, with the removed-phone notice.
        if DebugLaunch.accountRemoved {
            _account = State(initialValue: Account(removedForDebug: true))
        }
        // END lane account-flow
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(markets)
                .environment(account)
                .environment(links)
                .environment(onboarding)
                .tint(Palette.violet)
                // The launch moment: a mosaic assembles around the Cut P, then gets out of the way.
                .launchMosaic()
                // BEGIN lane kit: `-kitGallery YES` covers the app with the TESSERA kit gallery (debug only).
                #if DEBUG
                .overlay {
                    if DebugLaunch.kitGallery { KitGallery() }
                }
                #endif
                // END lane kit
                // BEGIN lane read (squad ios-chart): `-readDemo YES` / `-readFixture <name>` (debug only).
                #if DEBUG
                .overlay {
                    if DebugLaunch.readDemo || DebugLaunch.readFixture != nil { ReadDemo(fixture: DebugLaunch.readFixture) }
                }
                #endif
                // END lane read
                // BEGIN lane studies (squad ios-chart): `-studiesDemo YES` covers the app with the studies harness.
                #if DEBUG
                .overlay {
                    if DebugLaunch.studiesDemo { StudiesDemo() }
                }
                #endif
                // END lane studies
                // BEGIN lane levels: `-levelsDemo YES` covers the app with the levels harness (debug only).
                #if DEBUG
                .overlay {
                    if DebugLaunch.levelsDemo { LevelsDemo() }
                }
                #endif
                // END lane levels
                // BEGIN spike cdp-wallet: `-walletSpike YES` covers the app with the wallet spike (debug only).
                #if DEBUG
                .overlay {
                    if DebugLaunch.walletSpike {
                        NavigationStack { WalletSpikeView() }
                    }
                }
                #endif
                // END spike cdp-wallet
                // BEGIN lane calls: `-callsDemo YES` covers the app with the calls harness (debug only).
                #if DEBUG
                .overlay {
                    if DebugLaunch.callsDemo { CallsDemo(symbol: DebugLaunch.chart ?? "ETH") }
                }
                #endif
                // END lane calls
                // BEGIN lane history: `-historyDemo YES` covers the app with the history harness (debug only).
                #if DEBUG
                .overlay {
                    if DebugLaunch.historyDemo { HistoryDemo() }
                }
                #endif
                // END lane history
                // BEGIN lane talk (squad ios-seamless): `-talk "<question>"` covers the app with the
                // Talk screen alone (debug only). While the old hook is still in the build
                // (`Talk/TalkBoot.m`, lane fix deletes it), that one shows the harness and this
                // line stands back, so the harness is never up twice.
                #if DEBUG
                .overlay {
                    if let question = DebugLaunch.talk, NSClassFromString("TalkBoot") == nil {
                        TalkHarness(question: question)
                    }
                }
                #endif
                // END lane talk
        }
    }
}

struct RootView: View {
    /// Where a person is. Markets and Wallet are the tabs in the bar. Links and About are
    /// not tabs any more (squad ios-seamless): they are pages behind the left menu, and
    /// `router.tab = .links` opens that page over the app (`ShellFrame`).
    enum Tab: String {
        case markets, wallet, links, about
    }

    @Environment(Account.self) private var account
    @Environment(Onboarding.self) private var onboarding
    // Lane account-flow: the stores a sign-out clears.
    @Environment(MarketsStore.self) private var markets
    @Environment(LinksStore.self) private var links
    #if DEBUG
    @State private var debugFlow = DebugLaunch.accountFlowReason != nil
    #endif
    /// Lane join: THE app's in-app sign-in, the wallet. In every build.
    @State private var walletSignIn: WalletSignIn? = RootView.makeWalletSignIn()
    /// What the account flow is given: the wallet, or in a debug launch the stand-in.
    @State private var native: (any NativeSignIn)? = RootView.makeNative()

    static func makeWalletSignIn() -> WalletSignIn? {
        #if DEBUG
        // `-walletPreview ready|mfa|signedout`, and a simulator with no `-wallet YES`
        // (`Features.walletStandIn`): the same AppWallet on a backend that talks to nothing.
        if let mode = Features.walletStandIn {
            return WalletSignIn(wallet: AppWallet(isOn: { true }, makeBackend: { PreviewWalletBackend(mode) }))
        }
        #endif
        return WalletSignIn(wallet: .shared)
    }

    private static func makeNative() -> (any NativeSignIn)? {
        #if DEBUG
        // `-accountFlowNative email|code|working|failed|…`: a stand-in that never talks to anything.
        if let name = DebugLaunch.accountFlowNative { return PreviewNativeSignIn(name) }
        #endif
        return nil
    }

    /// Squad ios-act: every "take me to that screen" goes through the router.
    @State private var router: AppRouter = {
        #if DEBUG
        // `-tab links|about` opens that page; `-menu YES` opens the left menu at launch.
        if let raw = DebugLaunch.tab, let tab = Tab(rawValue: raw) {
            let router = AppRouter(tab: tab)
            router.menu = DebugLaunch.menu
            return router
        }
        if DebugLaunch.menu {
            let router = AppRouter()
            router.menu = true
            return router
        }
        #endif
        return AppRouter()
    }()
    /// The tab on screen lives in the router.
    private var tab: Tab {
        get { router.tab }
        nonmutating set { router.tab = newValue }
    }
    /// Squad ios-act: ONE read of what the wallet holds, shared by the Wallet tab and any
    /// screen that says what is yours.
    @State private var walletStore: WalletStore? = WalletStore.forApp()

    /// Lane extras: our own glyph (filled when picked), the system bar does the rest.
    private func tabLabel(_ title: String, _ glyph: TabGlyph, picked: Bool) -> some View {
        Label { Text(title) } icon: { Image(uiImage: glyph.image(filled: picked)) }
    }

    /// Every link the app receives. `t/<SYM>` opens a chart and `x/<handle>/<SYM>`
    /// a "Called it" record (lane extras); everything else (`connect`, `pair`) goes
    /// to the account exactly as before, which ignores what it does not know.
    private func route(_ url: URL) {
        // BEGIN lane wallet-core: the wallet's sign-in sheet coming back through the app,
        // `<bundle id>://cdp-oauth-callback` only.
        // fix-ios #3: the callback URL is always consumed here; the wallet honours it only
        // while a sign-in it started is pending, and drops it silently otherwise.
        if AppWallet.isOAuthCallback(url) {
            if let wallet = walletSignIn?.wallet { Task { await wallet.handleOAuthCallback(url) } }
            return
        }
        // END lane wallet-core
        // BEGIN lane reach (squad ios-act): `pantessa://ask?q=<sentence>` types the words into
        // the Ask prompt and never runs them.
        if let ask = AskLink(url: url) {
            router.open(ask)
            return
        }
        // END lane reach
        if let link = MarketLink(url: url) {
            tab = .markets
            onboarding.arrive(link)
        } else if url.scheme?.lowercased() == "pantessa" {
            Task { await account.open(url) }
        }
    }

    var body: some View {
        // The bar holds what a person does: Markets and Wallet. The account, Links and
        // About are in the left menu (`ShellFrame` draws it, and the pages behind it).
        ShellFrame(start: router.tab, menu: router.menu) { selection in
            TabView(selection: selection) {
                MarketsView()
                    .tabItem { tabLabel("Markets", .markets, picked: selection.wrappedValue == .markets) }
                    .tag(Tab.markets)
                // Wallet tab: balances, send and receive.
                WalletTabView()
                    .tabItem { tabLabel("Wallet", .wallet, picked: selection.wrappedValue == .wallet) }
                    .tag(Tab.wallet)
            }
        }
        // The prompt's one presenter (squad ios-seamless): every `router.openAsk`, from the
        // bar's Return, an app's sentence, a link or the Home Screen action, is answered
        // here, over whatever is on screen (a tab, a chart, the menu, Links or About).
        // No screen needs an Ask icon for the prompt to open on it.
        .answersAsk()
        // MARK: Onboarding (lane onboarding) ---------------------------------
        // `pantessa://t/ETH` or `pantessa://x/<handle>/ETH`: straight to that chart.
        // Everything else as before: `pantessa://pair?code=…` from the Camera app,
        // or the sign-in page coming back outside the sign-in sheet.
        .onOpenURL { url in route(url) }
        // BEGIN lane reach (squad ios-act): the Home Screen action and the intents leave a
        // request in the inbox (the prompt, or a chart); the router shows it.
        .reachInbox()
        // END lane reach
        #if DEBUG
        // Lane extras: `-open pantessa://x/dcinvestor/ETH` runs the same routing
        // a link does (the simulator's "Open in Pantessa?" prompt cannot be pressed).
        .task {
            if let url = DebugLaunch.openURL { route(url) }
        }
        #endif
        .task {
            // A beat, so a link that opened the app cold claims the first screen.
            try? await Task.sleep(for: .milliseconds(400))
            onboarding.startPlanned()
        }
        .fullScreenCover(isPresented: Binding(
            get: { [.steps, .a, .b].contains(onboarding.showing) },
            set: { if !$0 { onboarding.finish() } }
        )) {
            Group {
                if onboarding.showing == .b {
                    BringAccountView { tab = .markets; onboarding.finish() }
                } else if onboarding.showing == .steps {
                    OnboardingStepsView { tab = .markets; onboarding.finish() }
                } else {
                    PickTilesView { tab = .markets; onboarding.finish() }
                }
            }
            .tint(Palette.violet)
        }
        .fullScreenCover(item: Binding(
            get: { onboarding.arrival.map(ArrivalItem.init) },
            set: { if $0 == nil { onboarding.arrival = nil } }
        )) { item in
            ArrivalView(link: item.link).tint(Palette.violet)
        }
        .overlay(alignment: .bottom) {
            if let symbol = onboarding.arrivalCardSymbol, onboarding.arrival == nil {
                KeepCard(symbol: symbol) { onboarding.dismissCard() }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 58)
                    .transition(Motion.reduce ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        // MARK: end onboarding -------------------------------------------------
        .onChange(of: account.attention) {
            tab = .links
        }
        // BEGIN lane account-flow ---------------------------------------------
        // One signed-out state: whatever ended the connection (Sign out anywhere,
        // the phone removed on the site, a dead key), the account's watchlists and
        // links are cleared here, once.
        .onAppear {
            account.onSignedOut = { [markets, links] in
                markets.clearAccountLists()
                links.clearMine()
            }
        }
        #if DEBUG
        // `-accountFlow <reason>`: the flow as a sheet.
        .accountFlow(isPresented: $debugFlow, reason: DebugLaunch.accountFlowReason ?? .manual)
        #endif
        // Lane join: the wallet joins the one account flow.
        .nativeSignIn(native ?? walletSignIn)
        .environment(walletSignIn?.wallet)
        .environment(router)
        .environment(walletStore)
        .task {
            // A relaunch brings the wallet session back with no screen; the account
            // stays connected whatever Coinbase says (read-only needs only the token).
            await walletSignIn?.restore()
        }
        // END lane account-flow -------------------------------------------------
        #if DEBUG
        .task {
            if let code = DebugLaunch.pairCode {
                await account.pairFromLaunch(code: code)
            }
        }
        #endif
    }
}
