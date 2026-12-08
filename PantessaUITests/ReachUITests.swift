import XCTest

/// Squad ios-act, lane reach (2026-12-01): the prompt from outside the app. Only stand-ins
/// are driven (`-walletPreview`, `-tradeDemo`): no real wallet, nothing sent.
///
/// `-reachProbe YES` puts two invisible elements on the root: `reach-probe`, whose label is
/// the last Ask request the router was given (`ask=<text>`, or `ask=nil`), and
/// `reach-probe-chart`, the last chart (`chart=ETH`, or `chart=nil`). Once the Ask icon and
/// Markets consume the router's requests (lane ask) the prompt or the chart opens over
/// them, so each check takes either: the probe's label, or the screen itself.
final class ReachUITests: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private let shortcuts = XCUIApplication(bundleIdentifier: "com.apple.shortcuts")
    /// A stand-in wallet.
    private let plain = ["-walletPreview", "ready", "-demoLinks", "YES", "-walletBalances", "sample",
                         "-reachProbe", "YES"]
    /// The same, with the demo trade sheet standing by as a tripwire: if a link ever RAN a
    /// sentence, the sheet with the "Demo, nothing is sent" band would open. (On a chart
    /// `-tradeDemo` opens that sheet by itself, so the chart tests use `plain`.)
    private var on: [String] { plain + ["-tradeDemo", "entry"] }
    /// No stand-in asked for, and `-wallet NO`, which hides nothing any more (one app,
    /// 2026-12-08). In a simulator this runs on the stand-in wallet, signed out.
    private let bare = ["-wallet", "NO", "-reachProbe", "YES", "-askRecents", "none"]

    override func setUpWithError() throws { continueAfterFailure = false }

    private var probe: XCUIElement { app.descendants(matching: .any)["reach-probe"] }
    private var field: XCUIElement {
        app.textFields["ask.field"].exists ? app.textFields["ask.field"] : app.textViews["ask.field"]
    }

    private var chartProbe: XCUIElement { app.descendants(matching: .any)["reach-probe-chart"] }

    /// True once the router was asked for that market's chart: the probe says so, or the
    /// chart is on screen (its expand button, and the symbol in the bar).
    private func askedForChart(_ symbol: String, timeout: TimeInterval = 20) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if chartProbe.exists, chartProbe.label == "chart=\(symbol)" { return true }
            if app.buttons["chart.expand"].exists, app.staticTexts[symbol].exists { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        return false
    }

    /// True once the router was asked to open the prompt with exactly `text`.
    private func asked(_ text: String, timeout: TimeInterval = 10) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if probe.exists, probe.label == "ask=\(text)" { return true }
            if field.exists, (field.value as? String) == text { return true }
            if text.isEmpty, field.exists { return true }   // an empty field reports its placeholder
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        return false
    }

    private func shot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let folder = ProcessInfo.processInfo.environment["SHOTS_DIR"], !folder.isEmpty {
            try? screenshot.pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent("reach-\(name).png"))
        }
    }

    /// A link iOS hands to the running app: the words are typed, and nothing runs.
    func testAnAskLinkTypesTheWordsAndRunsNothing() {
        app.launchForTest(on)
        XCTAssertTrue(app.buttons["menu-button"].waitForExistence(timeout: 15), "the app is up")
        XCTAssertEqual(probe.label, "ask=nil")
        app.open(URL(string: "pantessa://ask?q=buy%20%245%20of%20ETH")!)
        XCTAssertTrue(asked("buy $5 of ETH"), "the router was asked: \(probe.exists ? probe.label : "no probe")")
        // Nothing ran: no trade sheet (it would wear the demo band), and no review.
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        XCTAssertFalse(app.staticTexts["Demo, nothing is sent"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["trade.demoBand"].exists)
        XCTAssertFalse(app.buttons["trade.confirm"].exists)
        shot("ask-link-dark")
    }

    /// The same link at a cold start, through the debug `-open` argument (the same router).
    func testTheLinkAtLaunchTypesTheWords() {
        app.launchForTest(on + ["-open", "pantessa://ask?q=send+5+USDC+to+0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed%E2%80%AE"])
        XCTAssertTrue(asked("send 5 USDC to 0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed"),
                      "the router was asked: \(probe.exists ? probe.label : "no probe")")
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        XCTAssertFalse(app.staticTexts["Demo, nothing is sent"].exists)
    }

    /// From a page behind the menu (About), an ask LINK still goes to Markets first and the
    /// prompt rises there with the words typed; nothing runs. Pinned to what the app does on
    /// the final tree (lane qa, 2026-12-08): `AppRouter.open(_ link: AskLink)`
    /// (`Reach/AskLink.swift:123`) still sets `tab = .markets` when the person is not on a tab,
    /// although the prompt is now presented at the root and an in-app request is answered over
    /// the page (`AskUITests.testARequestOnLinksIsAnsweredOnLinks`). Reported to the coordinator
    /// as a seam; if that line goes, flip the last two assertions (About stays under the prompt).
    func testFromAPageTheLinkOpensThePromptOnMarkets() {
        app.launchForTest(on + ["-tab", "about"])
        XCTAssertTrue(app.navigationBars["About"].waitForExistence(timeout: 15))
        app.open(URL(string: "pantessa://ask?q=chart%20BTC")!)
        XCTAssertTrue(asked("chart BTC"))
        XCTAssertTrue(app.descendants(matching: .any)["ask.field"].waitForExistence(timeout: 10), "the prompt opens")
        XCTAssertEqual(field.value as? String, "chart BTC", "typed, not run")
        XCTAssertFalse(app.buttons["chart.expand"].exists, "nothing ran")
        XCTAssertFalse(app.navigationBars["About"].exists, "the link closed About (AskLink.swift:123)")
        XCTAssertTrue(app.tabBars.buttons["Markets"].isSelected, "and went to Markets")
    }

    /// Links that are not exactly an ask link ask for nothing.
    func testAMalformedAskLinkDoesNothing() {
        app.launchForTest(on)
        XCTAssertTrue(app.buttons["menu-button"].waitForExistence(timeout: 15), "the app is up")
        for raw in ["pantessa://ask/go?q=buy%20%245%20of%20ETH", "pantessa://ask?q=buy&go=1", "pantessa://ask?q=a&q=b",
                    "pantessa://ask?q=" + String(repeating: "a", count: 281)] {
            app.open(URL(string: raw)!)
            RunLoop.current.run(until: Date().addingTimeInterval(1.5))
            XCTAssertEqual(probe.label, "ask=nil", raw)
            XCTAssertFalse(field.exists, raw)
        }
    }

    /// Was `testSwitchOffAnAskLinkDoesNothing`. There is no switch: with no stand-in asked
    /// for and `-wallet NO`, an ask link still types its words into the prompt. Never run.
    func testWithNoWalletArgumentAnAskLinkStillTypesTheWords() {
        app.launchForTest(bare)
        XCTAssertTrue(app.buttons["menu-button"].waitForExistence(timeout: 15), "the app is up")
        app.open(URL(string: "pantessa://ask?q=buy%20%245%20of%20ETH")!)
        XCTAssertTrue(asked("buy $5 of ETH"), "the router was asked: \(probe.exists ? probe.label : "no probe")")
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        XCTAssertFalse(app.buttons["trade.continue"].exists, "nothing ran")
    }

    /// A chart link still opens its chart (the routing around the new branch is unchanged).
    func testAChartLinkStillOpensTheChart() {
        app.launchForTest(plain)
        XCTAssertTrue(app.buttons["menu-button"].waitForExistence(timeout: 15), "the app is up")
        app.open(URL(string: "pantessa://t/ETH")!)
        XCTAssertTrue(app.buttons["Close chart"].waitForExistence(timeout: 15))
        XCTAssertEqual(probe.exists ? probe.label : "ask=nil", "ask=nil")
        XCTAssertFalse(app.buttons["trade.continue"].exists)
    }

    // MARK: The Home Screen

    private func openTheIconMenu() {
        XCUIDevice.shared.press(.home)
        let icon = springboard.icons["Pantessa"]
        XCTAssertTrue(icon.waitForExistence(timeout: 10), "the app icon on the Home Screen")
        icon.press(forDuration: 1.3)
    }

    /// Press and hold the icon: "Ask". Pressing it opens the blank prompt.
    func testTheHomeScreenActionOpensTheBlankPrompt() {
        app.launchForTest(on)
        XCTAssertTrue(app.buttons["menu-button"].waitForExistence(timeout: 15), "the app is up")
        openTheIconMenu()
        XCTAssertTrue(springboard.buttons["Remove App"].waitForExistence(timeout: 5), "the icon's menu is open")
        shot("home-screen-action-dark")
        // The menu line reads its title and the line under it.
        let ask = springboard.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Ask")).firstMatch
        XCTAssertTrue(ask.waitForExistence(timeout: 5), "Ask in the icon's menu: \(springboard.buttons.allElementsBoundByIndex.map(\.label))")
        ask.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        XCTAssertTrue(asked(""), "the router was asked: \(probe.exists ? probe.label : "no probe")")
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        XCTAssertFalse(app.staticTexts["Demo, nothing is sent"].exists)
    }

    /// Was `testSwitchOffTheHomeScreenMenuHasNoAsk`. There is no switch: the menu keeps its
    /// one line with no stand-in asked for and `-wallet NO`.
    func testWithNoWalletArgumentTheHomeScreenMenuStillHasAsk() {
        app.launchForTest(bare)
        XCTAssertTrue(app.buttons["menu-button"].waitForExistence(timeout: 15), "the app is up")
        openTheIconMenu()
        XCTAssertTrue(springboard.buttons["Remove App"].waitForExistence(timeout: 5), "the icon's menu is open")
        XCTAssertTrue(springboard.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Ask")).firstMatch.waitForExistence(timeout: 5))
        shot("home-screen-no-wallet-argument-dark")
        XCUIDevice.shared.press(.home)
    }

    // MARK: Shortcuts (the intents)

    /// The Shortcuts app, on the page of Pantessa's own shortcuts: "Ask" and "Open a chart".
    private func openPantessaInShortcuts() {
        shortcuts.launch()
        // A simulator that has not opened Shortcuts before shows "What's New in Shortcuts"
        // over the library first (seen 2026-12-08 on a fresh simulator, lane qa).
        let whatsNew = shortcuts.buttons["Continue"]
        if whatsNew.waitForExistence(timeout: 3) { whatsNew.tap() }
        let ours = shortcuts.staticTexts["Open a chart"]
        if ours.waitForExistence(timeout: 4) { return }
        let row = shortcuts.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Pantessa")).firstMatch
        // A first launch opens on "All Shortcuts"; the apps are one step back, in the Library.
        if !row.exists, shortcuts.buttons["BackButton"].exists { shortcuts.buttons["BackButton"].tap() }
        XCTAssertTrue(row.waitForExistence(timeout: 10), "Pantessa in the Shortcuts library")
        row.tap()
        XCTAssertTrue(ours.waitForExistence(timeout: 10), "Pantessa's shortcuts")
    }

    /// "Ask" from the Shortcuts app opens Pantessa at the blank prompt, and runs nothing.
    func testTheAskShortcutOpensTheBlankPrompt() {
        app.launchForTest(on)
        XCTAssertTrue(app.buttons["menu-button"].waitForExistence(timeout: 15), "the app is up")
        openPantessaInShortcuts()
        XCTAssertTrue(shortcuts.staticTexts["Ask"].exists)
        shot("shortcuts-dark")
        shortcuts.buttons["text.cursor"].tap()            // the tile's own button, named by its symbol
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        XCTAssertTrue(asked(""), "the router was asked: \(probe.exists ? probe.label : "no probe")")
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        XCTAssertFalse(app.staticTexts["Demo, nothing is sent"].exists)
    }

    /// "Open a chart" asks which market, then opens that chart. Nothing is asked of the prompt.
    func testTheChartShortcutOpensTheChart() {
        app.launchForTest(plain)
        XCTAssertTrue(app.buttons["menu-button"].waitForExistence(timeout: 15), "the app is up")
        openPantessaInShortcuts()
        shortcuts.buttons["chart.xyaxis.line"].tap()      // the tile's own button, named by its symbol
        XCTAssertTrue(springboard.staticTexts["Which market?"].waitForExistence(timeout: 15))
        shot("shortcut-which-market-dark")
        // A fresh simulator shows a typing tip over the keyboard once.
        if springboard.buttons["Continue"].exists { springboard.buttons["Continue"].tap() }
        let market = springboard.textFields.firstMatch
        XCTAssertTrue(market.waitForExistence(timeout: 5))
        market.typeText("eth")
        // The question's own Done ("Done"), not the keyboard's key ("done").
        springboard.buttons.matching(NSPredicate(format: "label == %@", "Done")).firstMatch.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
        XCTAssertTrue(askedForChart("ETH"), "the router was asked: \(chartProbe.exists ? chartProbe.label : "no probe")")
        XCTAssertEqual(probe.exists ? probe.label : "ask=nil", "ask=nil")
        // An intent opens a screen and stops there: no trade sheet, and nothing asked of the prompt.
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        XCTAssertFalse(app.buttons["trade.continue"].exists)
        XCTAssertFalse(app.buttons["trade.confirm"].exists)
        shot("shortcut-chart-dark")
    }

    /// From a closed app, by a market's name: the intent starts Pantessa. That start has no
    /// launch arguments, so there is no probe to read (and on a phone that never finished
    /// the first-run flow, that flow is on top). What this pins: the app comes up, the
    /// prompt was not opened, and no trade is on screen. (Until 2026-12-08 it also pinned
    /// "no Ask icon", which was the switch being off in a start with no arguments. One app:
    /// the icon is there on every start, so that line now says the prompt itself is closed.)
    func testTheChartShortcutOpensTheChartFromAClosedApp() {
        app.launchForTest(plain)
        XCTAssertTrue(app.buttons["menu-button"].waitForExistence(timeout: 15), "the app is up")
        app.terminate()
        openPantessaInShortcuts()
        shortcuts.buttons["chart.xyaxis.line"].tap()
        XCTAssertTrue(springboard.staticTexts["Which market?"].waitForExistence(timeout: 20))
        if springboard.buttons["Continue"].exists { springboard.buttons["Continue"].tap() }
        let market = springboard.textFields.firstMatch
        XCTAssertTrue(market.waitForExistence(timeout: 5))
        market.typeText("Bitcoin")
        springboard.buttons.matching(NSPredicate(format: "label == %@", "Done")).firstMatch.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
        RunLoop.current.run(until: Date().addingTimeInterval(4))
        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertFalse(field.exists, "an intent for a chart asks nothing of the prompt")
        XCTAssertFalse(app.buttons["trade.continue"].exists)
    }
}
