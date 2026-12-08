#if DEBUG
import Foundation

/// Launch arguments for screenshots and manual checks. Debug builds only: none
/// of this is compiled into the App Store build.
///
///   xcrun simctl launch booted com.pantessa.app -tab links -demoLinks YES
///   xcrun simctl launch booted com.pantessa.app -chart BTC
///   xcrun simctl launch booted com.pantessa.app -called dcinvestor/ETH
///   xcrun simctl launch booted com.pantessa.app -section stocks
///   xcrun simctl launch booted com.pantessa.app -tab links -connectSheet YES
///   xcrun simctl launch booted com.pantessa.app -tab links -connectScreen pair -typedCode ABCD2
///   xcrun simctl launch booted com.pantessa.app -kitGallery YES
///   xcrun simctl launch booted com.pantessa.app -studiesDemo YES -studiesSymbol AAPL -studiesTF 1d -studies ma20,ma50,vol,rsi
///   xcrun simctl launch booted com.pantessa.app -open pantessa://x/dcinvestor/ETH
///   xcrun simctl launch booted com.pantessa.app -apiBase http://localhost:3000 -pairCode ABCD2345
enum DebugLaunch {
    private static let defaults = UserDefaults.standard

    static var tab: String? { defaults.string(forKey: "tab") }
    static var chart: String? { defaults.string(forKey: "chart") }
    static var section: String? { defaults.string(forKey: "section") }
    static var link: String? { defaults.string(forKey: "link") }
    static var demoLinks: Bool { defaults.bool(forKey: "demoLinks") }
    static var connectSheet: Bool { defaults.bool(forKey: "connectSheet") }
    // BEGIN lane engine (squad ios-chart)
    /// `-chartDemo layers`: the chart draws the engine's sample layer, pane and marks.
    static var chartDemo: String? { defaults.string(forKey: "chartDemo")?.lowercased() }
    /// `-chartCrosshair 150`: show the crosshair on that candle (negative counts from the end).
    static var chartCrosshair: Int? { defaults.object(forKey: "chartCrosshair") == nil ? nil : defaults.integer(forKey: "chartCrosshair") }
    /// `-chartZoom 12`: candles across the chart (12...240), at the latest candle.
    static var chartZoom: Double? { defaults.object(forKey: "chartZoom") == nil ? nil : defaults.double(forKey: "chartZoom") }
    /// `-chartScrollTo 0`: the candle index at the left edge.
    static var chartScrollTo: Double? { defaults.object(forKey: "chartScrollTo") == nil ? nil : defaults.double(forKey: "chartScrollTo") }
    /// `-chartFPS YES`: frame timing over the chart.
    static var chartFPS: Bool { defaults.bool(forKey: "chartFPS") }
    // Asset chat (2026-12-07)
    /// `-chartChat YES`: with `-chart SYM`, open that market's chat sheet.
    static var chartChat: Bool { defaults.bool(forKey: "chartChat") }
    /// `-chatDemo sample|writer|empty`: the chat sheet on fixed sample messages that talk to
    /// nothing. `writer` shows the composer as a connected account sees it.
    static var chatDemo: String? { defaults.string(forKey: "chatDemo")?.lowercased() }
    // engine2: `-chartPrependTest YES` (with `-levelsDemo YES`): after 2 s, 300 older synthetic
    // candles are prepended (the caller does not touch the viewport, as history paging).
    static var chartPrependTest: Bool { defaults.bool(forKey: "chartPrependTest") }
    /// `-chartLog YES`: the levels harness chart starts on a log price scale.
    static var chartLog: Bool { defaults.bool(forKey: "chartLog") }
    /// `-chartSyntheticPan YES`: ten display-link-driven pans inside the app (frame study).
    static var chartSyntheticPan: Bool { defaults.bool(forKey: "chartSyntheticPan") }
    // END lane engine
    // BEGIN lane kit
    /// `-kitGallery YES`: open the TESSERA kit gallery instead of the app.
    static var kitGallery: Bool { defaults.bool(forKey: "kitGallery") }
    // END lane kit
    // BEGIN lane read (squad ios-chart)
    /// `-readDemo YES`: cover the app with THE READ for real markets, one under another.
    static var readDemo: Bool { defaults.bool(forKey: "readDemo") }
    /// `-readFixture flat|giant|closed|novolume|five|run|quiet|athigh|gap|subcent`: one edge case,
    /// in the read HARNESS over the app (not the real chart screen, whose candles are live).
    static var readFixture: String? { defaults.string(forKey: "readFixture") }
    // END lane read
    // BEGIN lane trade (squad app-transact)
    /// `-tradeDemo review`: with `-chart ETH`, open the trade sheet in
    /// that state from fixtures with `MockSigner`. Nothing is sent. See `Trade/TradeDemo.swift`.
    static var tradeDemo: String? { defaults.string(forKey: "tradeDemo") }
    // END lane trade
    // BEGIN spike cdp-wallet
    /// `-walletSpike YES`: cover the app with the CDP embedded-wallet spike screen.
    static var walletSpike: Bool { defaults.bool(forKey: "walletSpike") }
    // END spike cdp-wallet

    /// `-apiBase http://localhost:3000`: every API request and the sign-in page
    /// go there instead of www.pantessa.com. Debug builds also allow plain http
    /// to local addresses (`Info-Debug.plist`); Release builds do neither.
    static var apiBase: URL? {
        guard let raw = defaults.string(forKey: "apiBase"),
              let url = URL(string: raw),
              let scheme = url.scheme, ["http", "https"].contains(scheme), url.host != nil
        else { return nil }
        return url
    }

    /// `-pairCode ABCD2345`: pair with that code as soon as the app opens.
    static var pairCode: String? { defaults.string(forKey: "pairCode") }
    /// `-resetAccount YES`: forget any saved connection before the app starts (signed out).
    static var resetAccount: Bool { defaults.bool(forKey: "resetAccount") }
    /// `-connectScreen pair` or `key`: open the connect sheet on that screen.
    static var connectScreen: String? { defaults.string(forKey: "connectScreen") }
    /// `-typedCode ABCD2`: put a half-typed code in the pair screen's field.
    static var typedCode: String? { defaults.string(forKey: "typedCode") }

    // MARK: Lane parity (squad ios-tessera)
    /// `-called dcinvestor/ETH`: open that account's "Called it" record on that market.
    static var called: PlottedRow? {
        guard let raw = defaults.string(forKey: "called") else { return nil }
        let parts = raw.split(separator: "/").map(String.init)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
        return PlottedRow(handle: parts[0].lowercased(), symbol: parts[1].uppercased(), name: nil, verified: false, calls: 0)
    }
    // MARK: End lane parity

    // BEGIN lane calls (squad ios-chart)
    /// `-chartCalls dcinvestor`: pin that account's calls on the chart.
    static var chartCalls: String? { defaults.string(forKey: "chartCalls")?.lowercased() }
    /// `-chartCall <postId>` (or `hit`, `miss`, `stack`): select that call on the chart.
    static var chartCall: String? { defaults.string(forKey: "chartCall") }
    /// `-callsDemo YES`: cover the app with the calls harness (engine canvas + pins + card), on `-chart` (default ETH).
    static var callsDemo: Bool { defaults.bool(forKey: "callsDemo") }
    /// `-callsTf 4h`: the harness's timeframe (default 1d).
    static var callsTimeframe: String? { defaults.string(forKey: "callsTf") }
    /// `-callsStandIn YES`: draw the harness on a plain stand-in canvas (until the engine draws).
    static var callsStandIn: Bool { defaults.bool(forKey: "callsStandIn") }
    /// `-callsVisible 60`: candles across the stand-in canvas (default 180).
    static var callsVisible: Double? { let v = defaults.double(forKey: "callsVisible"); return v > 0 ? v : nil }
    // END lane calls

    // MARK: Onboarding (lane onboarding) ---------------------------------
    /// `-onboarding steps|a|b|c|off`: which first-run flow a first launch shows (default steps).
    static var onboarding: String? { defaults.string(forKey: "onboarding")?.lowercased() }
    /// `-resetOnboarding YES`: forget that this iPhone finished onboarding.
    static var resetOnboarding: Bool { defaults.bool(forKey: "resetOnboarding") }
    /// `-arrive ETH`: behave as if `pantessa://t/ETH` opened the app.
    static var arrive: String? { defaults.string(forKey: "arrive") }
    /// `-pickTiles ETH,SOL,AAPL`: flow A drops these into the tray, one by one, as if tapped.
    static var pickTiles: [String] {
        (defaults.string(forKey: "pickTiles") ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).uppercased() }
    }
    // Stepped first run (`-onboarding steps`, the default):
    /// `-onboardingStep 1|2|3|4`: open the stepped flow at that step (for screenshots).
    static var onboardingStep: OnboardingSteps.Step? {
        OnboardingSteps.Step(rawValue: defaults.integer(forKey: "onboardingStep"))
    }
    /// `-onboardingConnected YES`: the demo account (as `-demoLinks`), so steps 3/4 render as connected.
    static var onboardingConnected: Bool { defaults.bool(forKey: "onboardingConnected") }
    /// `-onboardingAccountState waiting|finishing|cancelled|failed`: show step 3's inline state
    /// without running a sign-in (the view only; `Account` is untouched).
    static var onboardingAccountState: String? { defaults.string(forKey: "onboardingAccountState")?.lowercased() }
    /// `-onboardingNext 1.5`: press the step's primary button once after that many seconds (slide frames).
    static var onboardingNext: Double? {
        let value = defaults.double(forKey: "onboardingNext")
        return value > 0 ? value : nil
    }
    /// `-slowMotion 0.1`: slow every Core Animation animation (the navigation slide) for frame grabs.
    static var slowMotion: Float? {
        let value = defaults.float(forKey: "slowMotion")
        return value > 0 ? value : nil
    }
    // MARK: end onboarding

    // MARK: Lane account-flow (squad app-transact) -------------------------
    /// `-accountFlow firstRun|links|reconnect|trade|manual`: present THE account flow as a sheet
    /// for that reason (with a connected account, e.g. `-demoLinks YES`, the sheet is the account screen).
    static var accountFlowReason: AccountFlow.Reason? {
        switch defaults.string(forKey: "accountFlow")?.lowercased() {
        case "firstrun": return .firstRun
        case "links": return .links
        case "reconnect": return .reconnect(Account.removedNotice)
        case "trade": return .trade
        case "manual": return .manual
        default: return nil
        }
    }
    /// `-accountFlowState waiting|finishing|closed|failed|connected`: draw that inline state of the
    /// flow without running a sign-in (the view only; `Account` is untouched). The older
    /// `-onboardingAccountState` still works.
    static var accountFlowState: String? {
        (defaults.string(forKey: "accountFlowState") ?? defaults.string(forKey: "onboardingAccountState"))?.lowercased()
    }
    /// `-accountRemoved YES`: start signed out with the "this iPhone was removed" notice.
    static var accountRemoved: Bool { defaults.bool(forKey: "accountRemoved") }
    /// `-confirmSignOut YES`: open the sign-out question as soon as a "Sign out" button is on screen.
    static var confirmSignOut: Bool { defaults.bool(forKey: "confirmSignOut") }
    /// `-accountFlowNative email|code|working|failed`: a stand-in in-app
    /// sign-in that talks to nothing, to see those states of the flow.
    static var accountFlowNative: String? { defaults.string(forKey: "accountFlowNative")?.lowercased() }
    // MARK: End lane account-flow --------------------------------------------

    // MARK: Lane join (squad app-transact) ------------------------------------
    /// `-openDetails YES`: problem cards open their "Details".
    static var openDetails: Bool { defaults.bool(forKey: "openDetails") }
    /// `-walletPreview ready|mfa|signedout`: the app's wallet runs on a
    /// stand-in backend that talks to nothing, to see the wallet screens. Never Coinbase.
    static var walletPreview: String? { defaults.string(forKey: "walletPreview")?.lowercased() }
    /// `-walletBalances sample|error`: the wallet card's balances without the network. The
    /// Wallet tab reads it too (and `empty`): made-up holdings and activity, or a failed read.
    static var walletBalances: String? { defaults.string(forKey: "walletBalances")?.lowercased() }
    /// `-walletScreen card|receive|methods`: push that wallet page when the account screen shows.
    /// On the Wallet tab (`-tab wallet`): `receive` or `activity`.
    static var walletScreen: String? { defaults.string(forKey: "walletScreen")?.lowercased() }
    /// `-ask "swap $5 of ETH to USDC"`: open the Ask prompt with that
    /// sentence typed in. `-askGo YES` runs it. With `-tradeDemo entry` or `-sendDemo entry` the
    /// sheet it leads to is the demo one (fixtures, `MockSigner`, nothing sent).
    static var ask: String? { defaults.string(forKey: "ask") }
    static var askGo: Bool { defaults.bool(forKey: "askGo") }
    /// `-sendDemo entry|review|done|checksum|nogas|toomuch|unconfirmed|unknown|rejected`: with
    /// `-tab wallet`, open the send sheet in that state with `MockSigner`
    /// and made-up balances. Nothing is sent. See `Wallet/Send/SendDemo.swift`.
    static var sendDemo: String? { defaults.string(forKey: "sendDemo")?.lowercased() }
    // MARK: End lane join -------------------------------------------------------

    // BEGIN lane studies (squad ios-chart)
    /// `-studies ma20,ma50,ma200,vwap,vol,rsi`: the studies switched on, over the saved choice
    /// (not saved). `-studies none` switches them all off.
    static var studies: Set<StudyKind>? {
        guard let raw = defaults.string(forKey: "studies") else { return nil }
        return raw.lowercased() == "none" ? [] : StudyKind.parse(raw)
    }
    /// `-studiesDemo YES`: cover the app with the studies harness (engine canvas, layers, panes,
    /// chips, legend over live candles). `-studiesSymbol AAPL -studiesTF 1d` pick the market.
    static var studiesDemo: Bool { defaults.bool(forKey: "studiesDemo") }
    static var studiesSymbol: String { defaults.string(forKey: "studiesSymbol")?.uppercased() ?? "ETH" }
    static var studiesTimeframe: Timeframe { defaults.string(forKey: "studiesTF").flatMap(Timeframe.init(rawValue:)) ?? .h1 }
    // END lane studies

    // BEGIN lane history (squad ios-chart, round 2)
    /// `-chartHistoryPages 3`: right after a chart's first load, load that many older pages
    /// (each up to 600 candles), so screenshots and UI tests can show a deep chart. Every
    /// series change prints `[history] …` (length and span) to the console and to
    /// `tmp/chart-history.log` in the app's data container.
    static var chartHistoryPages: Int { max(0, min(defaults.integer(forKey: "chartHistoryPages"), 8)) }
    /// `-historyDemo YES`: cover the app with the history harness: `ChartStore` (warm-up, polls,
    /// `ensureHistory` on every viewport write), the engine canvas, studies and call pins, and the
    /// left-edge indicator. `-chart AAPL -historyTf 1d` pick the market (default ETH 1h).
    static var historyDemo: Bool { defaults.bool(forKey: "historyDemo") }
    /// `-liveTicks NO`: a chart does not open the venue's trade stream (`Chart/Live`); its
    /// price moves on the 20-second poll only, as before 2026-12-08. For screenshots that
    /// must not change between two runs. On unless told otherwise, in every build.
    static var liveTicks: Bool { defaults.object(forKey: "liveTicks") == nil || defaults.bool(forKey: "liveTicks") }
    static var historyTimeframe: Timeframe { defaults.string(forKey: "historyTf").flatMap(Timeframe.init(rawValue:)) ?? .h1 }
    // END lane history

    // MARK: Lane extras (squad ios-tessera)
    /// `-open pantessa://x/dcinvestor/ETH`: route that URL exactly as if iOS had opened the app with it.
    static var openURL: URL? { defaults.string(forKey: "open").flatMap(URL.init(string:)) }
    // MARK: End lane extras -------------------------------------------------

    // MARK: Lane finish (squad ios-chart) ---------------------------------------
    /// `-levelsKeepAt 1700`: 1.5 s after the chart settles, keep a level at that price (to watch
    /// the level's hairline draw in on the real screen).
    static var levelsKeepAt: Double? { let v = defaults.double(forKey: "levelsKeepAt"); return v > 0 ? v : nil }

    // MARK: Lane levels (squad ios-chart) ---------------------------------------
    /// `-levels 1600,1650,1725`: seed these levels for the charted symbol (replaces its list).
    static var levels: [Double] {
        (defaults.string(forKey: "levels") ?? "").split(separator: ",")
            .compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }.filter { $0 > 0 }
    }
    /// `-pricePress 1650`: show the price action card at that price.
    static var pricePress: Double? { defaults.string(forKey: "pricePress").flatMap(Double.init) }
    /// `-measure 150,1620,164,1662.1`: show a measure from candle i0 at p0 to i1 at p1.
    static var measure: (MeasurePoint, MeasurePoint)? {
        let n = (defaults.string(forKey: "measure") ?? "").split(separator: ",").compactMap { Double($0) }
        guard n.count == 4 else { return nil }
        return (MeasurePoint(index: Int(n[0]), price: n[1]), MeasurePoint(index: Int(n[2]), price: n[3]))
    }
    /// `-levelsDemo YES [-levelsSymbol AAPL] [-levelsTF 1h]`: the levels harness over real candles.
    static var levelsDemo: Bool { defaults.bool(forKey: "levelsDemo") }
    static var levelsSymbol: String { (defaults.string(forKey: "levelsSymbol") ?? "ETH").uppercased() }
    static var levelsTimeframe: Timeframe { defaults.string(forKey: "levelsTF").flatMap(Timeframe.init(rawValue:)) ?? .h1 }
    /// `-crossPrice 1655`: after the live price lands, feed this one, as if the market moved.
    static var crossPrice: Double? { defaults.string(forKey: "crossPrice").flatMap(Double.init) }
    /// `-levelsMove YES`: with `-pricePress`, open the card in its "Move it" state.
    static var levelsMove: Bool { defaults.bool(forKey: "levelsMove") }
    // MARK: End lane levels ------------------------------------------------------

    /// Made-up numbers in the shape of `GET /api/intent-links`, so the connected
    /// Links screen can be seen without a real account.
    static var sampleLinks: CreatorLinksResponse? {
        try? JSONDecoder().decode(CreatorLinksResponse.self, from: Data(sampleJSON.utf8))
    }

    private static let sampleJSON = #"""
    {
      "links": [
        { "slug": "aapl-12", "ask": "Buy $12 worth of AAPL on Robinhood chain", "createdAt": "2026-11-03T16:20:11.512Z",
          "funnel": { "open": 412, "connect": 188, "built": 131, "signed": 96, "settled": 93, "valueUsd": 1152 },
          "signedUsd": 1152, "signsCount": 96, "feeBearingUsd": 1152, "earnedUsd": 2.88 },
        { "slug": "eth-swap", "ask": "Swap 25 USDC for ETH on Base", "createdAt": "2026-11-10T09:02:00.000Z",
          "funnel": { "open": 164, "connect": 61, "built": 44, "signed": 29, "settled": 29, "valueUsd": 725 },
          "signedUsd": 725, "signsCount": 29, "feeBearingUsd": 725, "earnedUsd": 1.81 },
        { "slug": "stake-eth", "ask": "Stake 0.05 ETH with Lido", "createdAt": "2026-11-17T18:45:00.000Z",
          "expiresAt": "2026-12-17T00:00:00.000Z", "maxSigns": 100,
          "funnel": { "open": 37, "connect": 9, "built": 4, "signed": 2, "settled": 2, "valueUsd": 310 },
          "signedUsd": 310, "signsCount": 2, "feeBearingUsd": 0, "earnedUsd": 0 }
      ],
      "earnings": {
        "totalEarnedUsd": 4.69, "totalSignedUsd": 2187, "totalFeeBearingUsd": 1877,
        "claimedUsd": 0, "paidOnchainUsd": 3.1, "claimableUsd": 1.59, "minClaimUsd": 10,
        "referredWallets": 41, "referredEarnedUsd": 0,
        "weekly": [
          { "weekStart": "2026-11-16", "earnedUsd": 1.9, "signedUsd": 905, "signs": 51 },
          { "weekStart": "2026-11-09", "earnedUsd": 1.6, "signedUsd": 742, "signs": 44 },
          { "weekStart": "2026-11-02", "earnedUsd": 1.19, "signedUsd": 540, "signs": 32 }
        ]
      }
    }
    """#

    // BEGIN lane ask (squad ios-act)
    /// `-askRoute "<sentence>"`: half a second after the first Ask icon is
    /// on screen, ask `AppRouter` to open the prompt with those words typed in. They are not run.
    static var askRoute: String? { defaults.string(forKey: "askRoute") }
    /// `-askRouteAfter 4`: wait that many seconds instead (a UI test changes tab meanwhile).
    static var askRouteAfter: Double { let v = defaults.double(forKey: "askRouteAfter"); return v > 0 ? min(v, 20) : 0.5 }
    /// `-askContext market:AAPL` or `-askContext holding:USDC:42161`: the same request, opened
    /// as if from that market's chart or that holding, so the prompt's examples are about it.
    static var askContext: String? { defaults.string(forKey: "askContext") }
    /// `-askRecents "Show me BTC|Buy $5 of ETH"` (or `none`): the prompt's recent sentences for
    /// this launch only. Nothing is read from or written to the phone's own list.
    static var askRecents: String? { defaults.string(forKey: "askRecents") }
    /// `-askPaste "<text>"`: one second after the prompt opens, put that text into its field in
    /// one change, as a paste does. Write a line break as the two characters `\n` (a real one
    /// does not survive the argument list). Nothing may run because of it.
    static var askPaste: String? { defaults.string(forKey: "askPaste")?.replacingOccurrences(of: "\\n", with: "\n") }
    // END lane ask

    // BEGIN lane reach (squad ios-act)
    /// `-reachProbe YES`: put two invisible accessibility elements on the root. `reach-probe`
    /// reads the last Ask request the router was given (`ask=<text>`, or `ask=nil`) and
    /// `reach-probe-chart` the last chart (`chart=ETH`, or `chart=nil`). For UI tests of the
    /// ask link, the Home Screen action and the intents.
    static var reachProbe: Bool { defaults.bool(forKey: "reachProbe") }
    // END lane reach

    // BEGIN lane wallet (squad ios-act)
    /// `-walletPlace receive|activity|apps|send|send:ETH|holding:<row id>` (with `-tab wallet`): ask the
    /// router for that place on the Wallet tab, as another screen would. A row id is
    /// `<chain id>:<token address>:<symbol>`, e.g. `holding:8453:0x0000000000000000000000000000000000000000:ETH`.
    static var walletPlace: WalletPlace? {
        guard let raw = defaults.string(forKey: "walletPlace") else { return nil }
        let parts = raw.split(separator: ":", maxSplits: 1).map(String.init)
        switch (parts.first?.lowercased(), parts.count > 1 ? parts[1] : nil) {
        case ("receive", nil): return .receive
        case ("activity", nil): return .activity
        case ("apps", nil): return .apps
        case ("send", let symbol): return .send(symbol: symbol)
        case ("holding", let id?): return .holding(id: id)
        default: return nil
        }
    }
    /// `-appsDemo sample|empty|error`: the Apps screen's read without the network.
    static var appsDemo: String? { defaults.string(forKey: "appsDemo")?.lowercased() }
    /// `-appsOn uniswap,aave` (with `-appsDemo`): which apps are on, by id. `none` for no app.
    static var appsOn: [String]? {
        guard let raw = defaults.string(forKey: "appsOn")?.lowercased() else { return nil }
        return raw == "none" ? [] : raw.split(separator: ",").map(String.init)
    }
    /// `-appsOpen aave` (with `-walletPlace apps`): the Apps screen opens on that app's page.
    static var appsOpen: String? { defaults.string(forKey: "appsOpen")?.lowercased() }
    /// `-walletSent YES` (with `-walletBalances sample`): the Wallet tab as it is right after a
    /// send of 5 USDC, before the site's activity list has it. Nothing is sent.
    static var walletSent: Bool { defaults.bool(forKey: "walletSent") }
    // END lane wallet

    // BEGIN lane apps (squad ios-seamless)
    /// `-appsGallery marks|strip` (with `-tab wallet -walletPlace apps`): the Apps screen shows
    /// every mark at 20, 28, 36 and 56 points, or the strip in each of its states.
    static var appsGallery: String? { defaults.string(forKey: "appsGallery")?.lowercased() }
    /// `-appsPicker YES` (with `-tab wallet -walletPlace apps`): the Apps screen opens with its picker up.
    static var appsPicker: Bool { defaults.bool(forKey: "appsPicker") }
    // END lane apps

    // BEGIN lane one-bar (squad ios-seamless)
    /// `-searchFocus YES`: Markets opens with the bar focused and the keyboard up, as after a
    /// tap on it. With nothing typed, that is where the person's apps show.
    static var searchFocus: Bool { defaults.bool(forKey: "searchFocus") }
    /// `-barApp uniswap` (with `-searchFocus YES`): that app is picked in the bar's strip.
    static var barApp: String? { defaults.string(forKey: "barApp")?.lowercased() }
    // END lane one-bar

    // BEGIN lane shell (squad ios-seamless)
    /// `-menu YES`: the left menu is open at launch. `-tab links|about` still works: it
    /// opens that page, which is behind the menu now and no longer a tab.
    static var menu: Bool { defaults.bool(forKey: "menu") }
    // END lane shell

    // BEGIN lane talk (squad ios-seamless)
    /// `-talk "<question>"`: cover the app with the Talk screen alone, asking that question
    /// (`Talk/TalkDemo.swift`). It answers from a fixture and never from the network, unless
    /// `-talkLive YES` is there too. The same holds for the Talk screen wherever it is shown
    /// in a launch on a stand-in wallet (any simulator launch without `-wallet YES`).
    static var talk: String? { defaults.string(forKey: "talk") }
    /// `-talkFixture reply|clarify|chart|added|sign|order|vote|plan|payment|connect|signin|rate|answers|empty|unreadable|hostile|long|slow|waiting|offline|timeout|down`:
    /// the Talk screen answers from that fixed answer, wherever it is shown. A second
    /// question gets a plain follow-up. Nothing is sent anywhere.
    static var talkFixture: String? { defaults.string(forKey: "talkFixture")?.lowercased() }
    /// `-talkThen "<question>"`: half a second after the first answer, ask this as the next question.
    static var talkThen: String? { defaults.string(forKey: "talkThen") }
    /// `-talkLive YES` (without `-talkFixture`): a harness or stand-in launch asks the real site.
    static var talkLive: Bool { defaults.bool(forKey: "talkLive") }
    /// `-talkDelay 2`: seconds a fixture waits before it answers (default 0.6).
    static var talkDelay: Double? { defaults.object(forKey: "talkDelay") == nil ? nil : max(0, min(defaults.double(forKey: "talkDelay"), 30)) }
    /// `-talkApps uniswap,aave` (or `none`): the apps that are on in the harness (default: the starting three).
    static var talkApps: [String]? {
        guard let raw = defaults.string(forKey: "talkApps")?.lowercased() else { return nil }
        return raw == "none" ? [] : raw.split(separator: ",").map(String.init)
    }
    /// `-talkContext market:ETH` or `holding:USDC:8453`: the harness asks as if from that chart or holding.
    static var talkContext: AskContext? {
        let parts = (defaults.string(forKey: "talkContext") ?? "").split(separator: ":").map(String.init)
        switch (parts.first?.lowercased(), parts.count) {
        case ("market", 2): return .market(symbol: parts[1].uppercased(), price: nil)
        case ("holding", 3): return Int(parts[2]).map { .holding(symbol: parts[1].uppercased(), chainId: $0) }
        default: return nil
        }
    }
    // END lane talk

    // BEGIN lane ask (squad ios-seamless)
    /// `-askSubmit YES` (with `-askRoute "<sentence>"`): the request asks for the words to be
    /// RUN as if Go were pressed, as the Markets bar does when Return is pressed on them.
    static var askSubmit: Bool { defaults.bool(forKey: "askSubmit") }
    /// `-askOutside YES` (with `-askRoute`): the request says its words came from outside the
    /// app (a link). With `-askSubmit YES` too, the request is put on the router as it is,
    /// past `AppRouter.openAsk`'s own refusal, so a test sees the prompt refuse it by itself.
    static var askOutside: Bool { defaults.bool(forKey: "askOutside") }
    /// `-askApp uniswap`: the prompt opens with that app picked in its strip.
    static var askApp: String? { defaults.string(forKey: "askApp")?.lowercased() }
    // END lane ask

    // BEGIN the asset page's trade (2026-12-08)
    /// `-chartIntent YES` (with `-chart BTC`): the chart's trade sheet opens by itself.
    static var chartIntent: Bool { defaults.bool(forKey: "chartIntent") }
    /// `-intentSide sell`: the sheet opens on Sell. `-intentAmount 50`: with those digits typed.
    static var intentSide: String? { defaults.string(forKey: "intentSide")?.lowercased() }
    static var intentAmount: String? { defaults.string(forKey: "intentAmount") }
    /// `-intentGo YES`: "See how" is pressed once the sheet is up.
    static var intentGo: Bool { defaults.bool(forKey: "intentGo") }
    /// `-intentOpen spot:uniswap:8453` (with `-intentGo YES`): that way is open on its details.
    /// Slice 2: on a fixture or a stand-in wallet, that way's "Review in the app" opens the
    /// trade sheet from two real builds (`TradeDemo.market`): `-intentAmount 25` on Buy fits
    /// the buy; on Sell, Max fits the sale. Any other size is refused by the guard, as it should be.
    static var intentOpen: String? { defaults.string(forKey: "intentOpen") }
    /// `-intentFixture sample|unquoted|perponly|empty|hostile|waiting|offline|down|nomarket`:
    /// the sheet answers from that made-up route table. Nothing is sent anywhere.
    static var intentFixture: String? { defaults.string(forKey: "intentFixture")?.lowercased() }
    /// `-intentLive YES` (without `-intentFixture`): a stand-in launch reads the real route
    /// table. The stand-in wallet's made-up address is never sent with it.
    static var intentLive: Bool { defaults.bool(forKey: "intentLive") }
    /// `-intentDelay 2`: seconds a fixture waits before it answers (default 0.5).
    static var intentDelay: Double? { defaults.object(forKey: "intentDelay") == nil ? nil : max(0, min(defaults.double(forKey: "intentDelay"), 30)) }
    /// `-intentProbe YES`: "Continue on pantessa.com" records where it would lead and does
    /// not leave the app, and what the sheet asked the site for is readable by a UI test.
    static var intentProbe: Bool { defaults.bool(forKey: "intentProbe") }
    // END the asset page's trade
}
#endif
