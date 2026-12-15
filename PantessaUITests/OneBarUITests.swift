import XCTest

/// Squad ios-seamless, lane one-bar: the search field on Markets is also the question
/// field. Only stand-ins are driven (`-walletPreview`, fixtures). Nothing is signed or sent,
/// and a question is answered by lane talk's fixed answer (`-talkFixture reply`), never the site.
/// `-reachProbe YES` puts the last Ask request the router was given on an invisible element;
/// it is read here only to see that NOTHING was asked.
final class OneBarUITests: XCTestCase {
    private let app = XCUIApplication()
    private let base = ["-walletPreview", "ready", "-demoLinks", "YES", "-walletBalances", "sample",
                        "-askRecents", "none", "-reachProbe", "YES", "-talkFixture", "reply"]

    override func setUpWithError() throws { continueAfterFailure = false }

    private var bar: XCUIElement { app.searchFields.firstMatch }
    private var askRow: XCUIElement { app.descendants(matching: .any).matching(identifier: "one-bar-ask").firstMatch }
    private var probe: XCUIElement { app.descendants(matching: .any).matching(identifier: "reach-probe").firstMatch }
    private func row(_ symbol: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "market-\(symbol)").firstMatch
    }

    private func focus() {
        XCTAssertTrue(bar.waitForExistence(timeout: 20))
        bar.tap()
    }

    /// The words reached the prompt. Until the prompt runs a submitted sentence they are
    /// typed into its field; once it does (lane ask), a question opens on its answer
    /// (`talk-screen`, lane talk) with no field to read.
    private func promptOpened(with words: String) -> Bool {
        let field = app.textFields["ask.field"]
        let answer = app.descendants(matching: .any).matching(identifier: "talk-screen").firstMatch
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline {
            if answer.exists { return true }
            if field.exists { return (field.value as? String) == words }
            if app.textViews["ask.field"].exists { return (app.textViews["ask.field"].value as? String) == words }
            usleep(200_000)
        }
        return false
    }

    private var promptIsUp: Bool {
        app.textFields["ask.field"].exists || app.textViews["ask.field"].exists
            || app.descendants(matching: .any).matching(identifier: "talk-screen").firstMatch.exists
    }

    /// At rest Markets gains the new placeholder and nothing else; the Ask icon is gone.
    func testAtRestTheBarSaysBothThingsAndTheAskIconIsGone() {
        app.launchForTest(base)
        XCTAssertTrue(bar.waitForExistence(timeout: 20))
        XCTAssertEqual(bar.placeholderValue, "Search a market, or ask anything")
        XCTAssertTrue(app.buttons["menu-button"].exists, "the menu button is at the top left")
        XCTAssertFalse(app.buttons["account-button"].exists)
        XCTAssertFalse(app.buttons["ask-button"].exists, "the bar asks: Markets has no Ask icon")
        XCTAssertFalse(askRow.exists)
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "app-strip-uniswap").firstMatch.exists, "no apps until the bar is focused")
    }

    /// A symbol: the matches lead, the Ask row is last, Return opens the first market.
    func testASymbolLeadsAndReturnOpensItsChart() {
        app.launchForTest(base)
        focus()
        bar.typeText("et")
        XCTAssertTrue(row("ETH").waitForExistence(timeout: 10))
        XCTAssertFalse(askRow.exists && askRow.value as? String == "Return asks", "a half-typed symbol never puts Ask first")
        bar.typeText("h")
        XCTAssertTrue(askRow.waitForExistence(timeout: 5))
        XCTAssertNotEqual(askRow.value as? String, "Return asks", "no flip while a symbol is typed")
        XCTAssertLessThan(row("ETH").frame.minY, askRow.frame.minY)
        XCTAssertEqual(bar.value as? String, "eth", "the keyboard does not force capitals")
        bar.typeText("\n")
        XCTAssertTrue(app.navigationBars["ETH"].waitForExistence(timeout: 10), "Return opens the first market")
        XCTAssertEqual(probe.label, "ask=nil", "a market never asks")
    }

    /// A sentence: the Ask row leads. Typing alone sends nothing; Return asks.
    func testASentenceLeadsWithAskAndOnlyReturnAsks() {
        let sentence = "why is sol up"
        app.launchForTest(base)
        focus()
        bar.typeText(sentence)
        XCTAssertTrue(askRow.waitForExistence(timeout: 10))
        XCTAssertEqual(askRow.value as? String, "Return asks")
        XCTAssertEqual(askRow.label, "Ask Pantessa: \(sentence)")
        sleep(2)
        XCTAssertEqual(probe.label, "ask=nil", "typing alone asks nothing")
        XCTAssertFalse(promptIsUp)
        bar.typeText("\n")
        XCTAssertTrue(promptOpened(with: sentence), "Return asks: the prompt opens with the words")
        // Under the prompt the bar has closed: Markets is at rest when the prompt goes.
        for close in ["talk.close", "Close"] where app.buttons[close].exists {
            app.buttons[close].tap()
            break
        }
        XCTAssertTrue(app.buttons["menu-button"].waitForExistence(timeout: 8))
        XCTAssertFalse(askRow.exists, "the bar was cleared")
        XCTAssertEqual(bar.value as? String, bar.placeholderValue)
        XCTAssertTrue(row("BTC").exists, "the watchlist is back")
    }

    /// A press on the Ask row asks, also when a market leads.
    func testPressingTheAskRowAsks() {
        // Two words that are still the start of a name ("VanEck Gold Miners ETF"): a market.
        let words = "gold m"
        app.launchForTest(base)
        focus()
        bar.typeText(words)
        XCTAssertTrue(row("GDX").waitForExistence(timeout: 10))
        XCTAssertTrue(askRow.waitForExistence(timeout: 5))
        XCTAssertNotEqual(askRow.value as? String, "Return asks")
        XCTAssertLessThan(row("GDX").frame.minY, askRow.frame.minY, "the market leads, Ask is last")
        askRow.tap()
        XCTAssertTrue(promptOpened(with: words), "a press on the Ask row asks")
    }

    /// Behind the empty, focused bar: the person's apps. A sentence pressed is typed, not run.
    func testTheFocusedEmptyBarShowsTheApps() {
        app.launchForTest(base)
        let uniswap = app.buttons["app-strip-uniswap"]
        XCTAssertTrue(bar.waitForExistence(timeout: 20))
        XCTAssertFalse(uniswap.exists)
        bar.tap()
        XCTAssertTrue(uniswap.waitForExistence(timeout: 10), "the starting apps show once the bar is focused")
        XCTAssertTrue(row("BTC").exists, "the watchlist stays under them")
        uniswap.tap()
        XCTAssertTrue(uniswap.isSelected, "the strip shows which app is picked")
        // The starter sentences arrive with lane apps. When there are some: one press types it.
        let starter = app.buttons.matching(identifier: "one-bar-starter").firstMatch
        if starter.waitForExistence(timeout: 2) {
            starter.tap()
            XCTAssertTrue(askRow.waitForExistence(timeout: 5), "the sentence is in the bar")
            XCTAssertFalse((bar.value as? String ?? "").isEmpty)
            sleep(1)
            XCTAssertEqual(probe.label, "ask=nil", "a pressed sentence is typed, never run")
            XCTAssertFalse(promptIsUp)
        }
        // Typing takes the apps away: the bar is about the text now.
        if (bar.value as? String ?? "").isEmpty || bar.value as? String == bar.placeholderValue { bar.typeText("b") }
        XCTAssertFalse(uniswap.waitForExistence(timeout: 1))
    }

    /// With no Ask icon on Markets, a request from elsewhere (a link, the Home Screen action,
    /// an app's sentence) still opens the prompt here, with the words typed.
    func testARequestFromElsewhereStillOpensThePromptOnMarkets() {
        app.launchForTest(base + ["-askRoute", "Show me BTC"])
        XCTAssertTrue(app.textFields["ask.field"].waitForExistence(timeout: 15) || app.textViews["ask.field"].waitForExistence(timeout: 2))
        XCTAssertFalse(app.navigationBars["BTC"].exists, "typed, not run")
    }

    // MARK: Squad ios-plan (2026-12-15), lane say

    /// A wish typed in the bar is a sentence, not a ticker: the Ask row leads, typing alone
    /// asks nothing, and Return runs it through the prompt straight into its plan.
    /// `-planSayOffers demo`: the reader reads the sentence whatever recipes have landed.
    func testAWishInTheBarOpensItsPlanOnReturn() {
        let sentence = "wrap 0.01 eth"
        app.launchForTest(base + ["-planSayOffers", "demo"])
        focus()
        bar.typeText(sentence)
        XCTAssertTrue(askRow.waitForExistence(timeout: 10))
        XCTAssertEqual(askRow.value as? String, "Return asks")
        XCTAssertEqual(askRow.label, "Ask Pantessa: \(sentence)")
        sleep(2)
        XCTAssertEqual(probe.label, "ask=nil", "typing alone asks nothing")
        bar.typeText("\n")
        let plan = app.descendants(matching: .any).matching(identifier: "ask.plan").firstMatch
        XCTAssertTrue(plan.waitForExistence(timeout: 15), "Return runs the wish into its plan")
        XCTAssertFalse(app.textFields["ask.field"].exists, "no prompt to press Go on again")
    }
}
