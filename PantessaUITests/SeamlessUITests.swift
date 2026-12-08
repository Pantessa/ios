import XCTest

/// Squad ios-seamless, lane polish (round 2): the seams between the six round 1 lanes,
/// walked as a person would. Only stand-ins are driven (`-walletPreview`, `-demoLinks`,
/// `-walletBalances sample`, `-appsDemo sample`), and every question is answered by a
/// fixed answer (`-talkFixture reply`). Nothing is signed and nothing is sent.
final class SeamlessUITests: XCTestCase {
    private let app = XCUIApplication()
    private let base = ["-walletPreview", "ready", "-demoLinks", "YES", "-walletBalances", "sample",
                        "-appsDemo", "sample", "-askRecents", "none", "-talkFixture", "reply", "-talkDelay", "0.3"]

    override func setUpWithError() throws { continueAfterFailure = false }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    private var bar: XCUIElement { app.searchFields.firstMatch }
    private var field: XCUIElement { element("ask.field") }
    private var answer: XCUIElement { element("talk-screen") }

    private func gone(_ element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if !element.exists { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return !element.exists
    }

    // MARK: One way in

    /// The prompt has one presenter, at the app's root. Markets, the Apps list and an app's
    /// page carry no Ask icon, and an app's sentence still opens the prompt with the words
    /// typed (never run).
    func testThePromptOpensWithNoAskIconOnTheScreen() {
        app.launchForTest(base + ["-tab", "wallet", "-walletPlace", "apps"])
        let aave = app.buttons["apps-row-aave"]
        XCTAssertTrue(aave.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["ask-button"].exists, "the Apps list has no Ask icon")
        aave.tap()
        let asks = app.buttons.matching(identifier: "app-ask")
        XCTAssertTrue(asks.firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["ask-button"].exists, "an app's page has no Ask icon")
        asks.firstMatch.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "Supply 10 USDC to Aave on Ethereum")
        XCTAssertFalse(answer.exists, "typed, not run")
        app.buttons["ask.close"].tap()
        XCTAssertTrue(asks.firstMatch.waitForExistence(timeout: 5), "closed, the person is where they were")
    }

    /// The Wallet tab keeps the one Ask icon a person can see off Markets, and it opens
    /// the same prompt.
    func testTheWalletTabsIconOpensTheSamePrompt() {
        app.launchForTest(base + ["-tab", "wallet"])
        XCTAssertTrue(app.buttons["ask-button"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.buttons.matching(identifier: "ask-button").count, 1)
        app.buttons["ask-button"].tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Ask"].exists)
        XCTAssertTrue(app.buttons["app-strip-edit"].exists)
    }

    // MARK: One look

    /// The strip behind the bar is the prompt's strip: the same marks, the same plus, the
    /// same picker, one list. An app switched on from the bar is in the bar's strip at
    /// once and in the prompt's afterwards.
    func testTheBarsStripIsThePromptsStrip() {
        app.launchForTest(base)
        XCTAssertTrue(bar.waitForExistence(timeout: 20))
        bar.tap()
        let plus = app.buttons["app-strip-edit"]
        XCTAssertTrue(plus.waitForExistence(timeout: 10), "the bar's strip has the plus, as the prompt's does")
        XCTAssertFalse(app.buttons["app-strip-lido"].exists)
        plus.tap()
        let lido = app.switches["apps-toggle-lido"]
        XCTAssertTrue(lido.waitForExistence(timeout: 5))
        // The picker wears the prompt's head: its name at the left, the way out at the right.
        XCTAssertTrue(app.staticTexts["Apps"].exists)
        XCTAssertEqual(app.buttons["apps-done"].label, "Close")
        lido.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        XCTAssertEqual(lido.value as? String, "1")
        app.buttons["apps-done"].tap()
        bar.tap()
        XCTAssertTrue(app.buttons["app-strip-lido"].waitForExistence(timeout: 5), "one list: the bar shows it")
        // A sentence behind the bar is the prompt's own sentence: pressed, it is typed.
        app.buttons["app-strip-lido"].tap()
        let starter = app.buttons.matching(identifier: "one-bar-starter").firstMatch
        XCTAssertTrue(starter.waitForExistence(timeout: 3))
        starter.tap()
        XCTAssertEqual(bar.value as? String, "Help me stake on Lido")
        XCTAssertFalse(field.exists || answer.exists, "typed, never run")
    }

    /// With every app switched off, the bar still offers the way to add one.
    func testWithEveryAppOffTheBarOffersToAddOne() {
        app.launchForTest(base + ["-appsOn", "none"])
        XCTAssertTrue(bar.waitForExistence(timeout: 20))
        bar.tap()
        let plus = app.buttons["app-strip-edit"]
        XCTAssertTrue(plus.waitForExistence(timeout: 10))
        XCTAssertEqual(plus.label, "Add apps")
    }

    // MARK: The walk: the bar, the answer, the next thing, and back

    /// A question typed in the bar opens on its answer. The answer wears the prompt's head
    /// ("Ask", the same way out) and its field ends in the prompt's own Go; the next
    /// question is asked there; closed, Markets is at rest.
    func testAQuestionFromTheBarIsAnsweredAndTheNextOneToo() {
        app.launchForTest(base)
        XCTAssertTrue(bar.waitForExistence(timeout: 20))
        bar.tap()
        bar.typeText("what does lido do with my eth\n")
        XCTAssertTrue(answer.waitForExistence(timeout: 10))
        XCTAssertTrue(element("talk.answer").waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Ask"].exists, "the answer keeps the prompt's name")
        XCTAssertEqual(app.buttons["talk.close"].label, "Close")
        XCTAssertTrue(element("talk.apps").exists)
        let go = app.buttons["talk.send"]
        XCTAssertEqual(go.label, "Go", "one word for running the words")
        XCTAssertFalse(go.isEnabled)
        let next = element("talk.field")
        next.tap()
        next.typeText("how long does a withdrawal take")
        XCTAssertTrue(go.isEnabled)
        go.tap()
        XCTAssertTrue(app.staticTexts.matching(identifier: "talk.asked").element(boundBy: 1).waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "talk.answer").element(boundBy: 1).waitForExistence(timeout: 5))
        app.buttons["talk.close"].tap()
        // Markets at rest under it: the bar is empty and the list is back.
        XCTAssertTrue(app.buttons["menu-button"].waitForExistence(timeout: 5))
        XCTAssertTrue(gone(answer))
        XCTAssertTrue(element("market-BTC").waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["app-strip-edit"].exists, "the bar is not left open")
    }

    /// A chat that is down is not a dead end: try again, or the site.
    func testAFailedAnswerOffersTwoWaysOn() {
        // Later arguments win: the same launch with the chat unreachable.
        app.launchForTest(["-walletPreview", "ready", "-demoLinks", "YES", "-walletBalances", "sample", "-askRecents", "none",
                           "-talkFixture", "offline", "-askRoute", "What does Lido do with my ETH?", "-askSubmit", "YES"])
        XCTAssertTrue(answer.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["talk.retry"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["talk.failed.continue"].exists)
    }

    // MARK: The walk: the menu, its pages, Wallet, Apps

    /// Menu, Links, back, menu, About, back, Wallet, Apps, an app, a sentence, the prompt:
    /// one path with no dead end.
    func testTheMenuItsPagesAndTheAppsAreOnePath() {
        app.launchForTest(base)
        let menu = app.buttons["menu-button"]
        XCTAssertTrue(menu.waitForExistence(timeout: 15))
        menu.tap()
        XCTAssertTrue(app.buttons["menu-links"].waitForExistence(timeout: 5))
        app.buttons["menu-links"].tap()
        XCTAssertTrue(app.navigationBars["Links"].waitForExistence(timeout: 5))
        let pageBack = app.buttons["shell-back"]
        XCTAssertEqual(pageBack.label, "Back")
        pageBack.tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        XCTAssertTrue(gone(app.buttons["menu-links"]), "back from a page is the app, not the menu")
        menu.tap()
        XCTAssertTrue(app.buttons["menu-about"].waitForExistence(timeout: 5))
        app.buttons["menu-about"].tap()
        XCTAssertTrue(app.navigationBars["About"].waitForExistence(timeout: 5))
        app.buttons["shell-back"].tap()
        XCTAssertTrue(app.tabBars.buttons["Wallet"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Wallet"].tap()
        let apps = app.buttons["wallet-tab-apps"]
        XCTAssertTrue(apps.waitForExistence(timeout: 10))
        apps.tap()
        XCTAssertTrue(app.buttons["apps-row-uniswap"].waitForExistence(timeout: 5))
        app.buttons["apps-row-uniswap"].tap()
        let asks = app.buttons.matching(identifier: "app-ask")
        XCTAssertTrue(asks.firstMatch.waitForExistence(timeout: 5))
        asks.firstMatch.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertFalse((field.value as? String ?? "").isEmpty)
    }

    /// The prompt rising over an open menu puts the menu away: closed, the person is on
    /// the app.
    func testThePromptOverTheMenuPutsTheMenuAway() {
        app.launchForTest(base + ["-menu", "YES", "-askRoute", "show me SOL", "-askRouteAfter", "3"])
        XCTAssertTrue(app.buttons["menu-links"].waitForExistence(timeout: 15))
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        XCTAssertEqual(field.value as? String, "show me SOL")
        app.buttons["ask.close"].tap()
        XCTAssertTrue(app.buttons["menu-button"].waitForExistence(timeout: 5))
        XCTAssertTrue(gone(app.buttons["menu-links"]))
    }
}
