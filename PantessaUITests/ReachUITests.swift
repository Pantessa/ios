import XCTest

/// Squad ios-act, lane reach (2026-12-01): the prompt from outside the app. Only stand-ins
/// are driven (`-walletPreview`, `-tradeDemo`): no real wallet, nothing sent.
///
/// `-reachProbe YES` puts one invisible element on the root, `reach-probe`, whose label is
/// the last Ask request the router was given: `ask=<text>`, or `ask=nil`. Once the Ask
/// icon consumes the request (lane ask) the prompt opens over it, so each check takes
/// either: the probe's label, or the prompt's own field holding the words.
final class ReachUITests: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    /// The switch on, a stand-in wallet, and the demo trade sheet: if a link ever RAN a
    /// sentence, the sheet with the "Demo, nothing is sent" band would open.
    private let on = ["-wallet", "YES", "-walletPreview", "ready", "-demoLinks", "YES", "-walletBalances", "sample",
                      "-tradeDemo", "entry", "-reachProbe", "YES"]
    private let off = ["-wallet", "NO", "-features.wallet", "NO", "-reachProbe", "YES"]

    override func setUpWithError() throws { continueAfterFailure = false }

    private var probe: XCUIElement { app.descendants(matching: .any)["reach-probe"] }
    private var field: XCUIElement {
        app.textFields["ask.field"].exists ? app.textFields["ask.field"] : app.textViews["ask.field"]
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
        XCTAssertTrue(app.buttons["ask-button"].waitForExistence(timeout: 15))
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

    /// From a tab with no Ask icon, the app goes to Markets, where the icon is.
    func testFromAnotherTabTheLinkGoesToMarkets() {
        app.launchForTest(on + ["-tab", "about"])
        XCTAssertTrue(app.tabBars.buttons["About"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.tabBars.buttons["About"].isSelected)
        app.open(URL(string: "pantessa://ask?q=chart%20BTC")!)
        XCTAssertTrue(asked("chart BTC"))
        XCTAssertTrue(field.exists || app.tabBars.buttons["Markets"].isSelected)
    }

    /// Links that are not exactly an ask link ask for nothing.
    func testAMalformedAskLinkDoesNothing() {
        app.launchForTest(on)
        XCTAssertTrue(app.buttons["ask-button"].waitForExistence(timeout: 15))
        for raw in ["pantessa://ask/go?q=buy%20%245%20of%20ETH", "pantessa://ask?q=buy&go=1", "pantessa://ask?q=a&q=b",
                    "pantessa://ask?q=" + String(repeating: "a", count: 281)] {
            app.open(URL(string: raw)!)
            RunLoop.current.run(until: Date().addingTimeInterval(1.5))
            XCTAssertEqual(probe.label, "ask=nil", raw)
            XCTAssertFalse(field.exists, raw)
        }
    }

    /// Switch off: the link does nothing at all.
    func testSwitchOffAnAskLinkDoesNothing() {
        app.launchForTest(off)
        XCTAssertTrue(app.buttons["account-button"].waitForExistence(timeout: 15))
        app.open(URL(string: "pantessa://ask?q=buy%20%245%20of%20ETH")!)
        RunLoop.current.run(until: Date().addingTimeInterval(3))
        XCTAssertEqual(probe.label, "ask=nil")
        XCTAssertFalse(app.buttons["ask-button"].exists)
        XCTAssertFalse(field.exists)
        XCTAssertTrue(app.tabBars.buttons["Markets"].isSelected)
    }

    /// A chart link still opens its chart (the routing around the new branch is unchanged).
    func testAChartLinkStillOpensTheChart() {
        app.launchForTest(on)
        XCTAssertTrue(app.buttons["ask-button"].waitForExistence(timeout: 15))
        app.open(URL(string: "pantessa://t/ETH")!)
        XCTAssertTrue(app.staticTexts["ETH"].waitForExistence(timeout: 15))
        XCTAssertEqual(probe.exists ? probe.label : "ask=nil", "ask=nil")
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
        XCTAssertTrue(app.buttons["ask-button"].waitForExistence(timeout: 15))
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

    /// Switch off: the menu has no line of ours, even right after a launch that had one.
    func testSwitchOffTheHomeScreenMenuHasNoAsk() {
        app.launchForTest(on)
        XCTAssertTrue(app.buttons["ask-button"].waitForExistence(timeout: 15))
        app.terminate()
        app.launchForTest(off)
        XCTAssertTrue(app.buttons["account-button"].waitForExistence(timeout: 15))
        openTheIconMenu()
        XCTAssertTrue(springboard.buttons["Remove App"].waitForExistence(timeout: 5), "the icon's menu is open")
        XCTAssertFalse(springboard.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Ask")).firstMatch.exists)
        shot("home-screen-switch-off-dark")
        XCUIDevice.shared.press(.home)
    }
}
