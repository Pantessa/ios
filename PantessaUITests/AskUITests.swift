import XCTest

/// Ask (2026-12-01): the prompt. Only stand-ins are driven (`-walletPreview`, `-tradeDemo`,
/// `-sendDemo`: fixtures and `MockSigner`). No real wallet, no network send.
final class AskUITests: XCTestCase {
    private let app = XCUIApplication()
    /// `-askRecents none`: the prompt's recent sentences start empty and are not written to
    /// the simulator, so every launch shows the same prompt.
    private let wallet = ["-wallet", "YES", "-walletPreview", "ready", "-demoLinks", "YES", "-walletBalances", "sample", "-askRecents", "none"]

    private var field: XCUIElement {
        let field = app.textFields["ask.field"]
        return field.exists ? field : app.textViews["ask.field"]
    }

    private func waitForPrompt(_ timeout: TimeInterval = 15) {
        XCTAssertTrue(app.textFields["ask.field"].waitForExistence(timeout: timeout) || app.textViews["ask.field"].waitForExistence(timeout: 2))
    }

    override func setUpWithError() throws { continueAfterFailure = false }

    /// Was `testSwitchOffHasNoAskIcon`. One app (2026-12-08): Markets has the Ask icon with
    /// no wallet argument at all, and `-wallet NO` (now ignored) does not take it away.
    func testAPlainLaunchHasTheAskIcon() {
        app.launchForTest(["-askRecents", "none"])
        XCTAssertTrue(app.buttons["account-button"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["ask-button"].waitForExistence(timeout: 5))
        app.terminate()
        app.launchForTest(["-wallet", "NO", "-askRecents", "none"])
        XCTAssertTrue(app.buttons["account-button"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["ask-button"].waitForExistence(timeout: 5))
    }

    /// The icon is on the home screen (Markets) and on Wallet, and opens the prompt.
    func testTheIconOpensThePrompt() {
        app.launchForTest(wallet)
        XCTAssertTrue(app.buttons["ask-button"].waitForExistence(timeout: 15))
        app.buttons["ask-button"].tap()
        XCTAssertTrue(app.textFields["ask.field"].waitForExistence(timeout: 5) || app.textViews["ask.field"].waitForExistence(timeout: 1))
        XCTAssertFalse(app.buttons["ask.go"].isEnabled)
        app.buttons["Buy $10 of AAPL"].tap()
        XCTAssertTrue(app.buttons["ask.go"].isEnabled)
        app.buttons["Close"].tap()
        app.tabBars.buttons["Wallet"].tap()
        XCTAssertTrue(app.buttons["ask-button"].waitForExistence(timeout: 5))
    }

    /// A sentence the app cannot run itself goes to pantessa.com, with the words in the link.
    func testWhatTheAppCannotRunIsHandedToTheSite() {
        app.launchForTest(wallet + ["-ask", "Buy $10 of AAPL", "-askGo", "YES"])
        XCTAssertTrue(app.staticTexts["This one runs on pantessa.com."].waitForExistence(timeout: 15))
        XCTAssertTrue(app.descendants(matching: .any)["ask.handoff"].exists)
        XCTAssertFalse(app.buttons["ask.go"].exists)
    }

    /// A swap sentence opens the trade sheet already on its review (the demo, behind the band).
    func testASwapSentenceOpensTheTradeReview() {
        app.launchForTest(wallet + ["-ask", "buy $5 of ETH", "-askGo", "YES", "-tradeDemo", "entry"])
        XCTAssertTrue(app.staticTexts["trade.demoBand"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Allow the Uniswap router to take exactly 5 USDC"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["trade.continue"].exists)
    }

    /// A send sentence opens the send sheet on its review; nothing is sent until Face ID.
    func testASendSentenceOpensTheSendReview() {
        app.launchForTest(wallet + ["-ask", "send 5 USDC to 0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed", "-askGo", "YES", "-sendDemo", "entry"])
        XCTAssertTrue(app.staticTexts["send.demoBand"].waitForExistence(timeout: 20))
        XCTAssertEqual(app.staticTexts["send.review.amount"].label, "5 USDC")
        XCTAssertEqual(app.staticTexts["send.review.recipient"].label, "0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed")
        XCTAssertTrue(app.buttons["send.confirm"].exists)
    }

    func testAMistypedAddressIsCaughtInThePrompt() {
        app.launchForTest(wallet + ["-ask", "send 5 USDC to 0x5aaeb6053F3E94C9b9A09f33669435E7Ef1BeAed", "-askGo", "YES"])
        XCTAssertTrue(app.staticTexts["ask.problem"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.staticTexts["ask.problem"].label, "A letter in that address is off. Copy it again from where it came from.")
    }

    // MARK: Squad ios-act (2026-12-01)

    /// The line under the field reads the sentence back before Go is pressed, and follows
    /// the words as they change.
    func testTheLineSaysWhatGoWillDoBeforeGo() {
        app.launchForTest(wallet + ["-ask", "swap $1.32 worth of ETH to USDC on base", "-tradeDemo", "entry"])
        waitForPrompt()
        XCTAssertEqual(app.staticTexts["ask.reading"].label, "Sell $1.32 of ETH for USDC on Base.")
        XCTAssertEqual(app.staticTexts["ask.reading.detail"].label, "In the app. You review it before anything is signed.")
        // Nothing ran: the prompt is still open and no trade sheet is.
        XCTAssertFalse(app.staticTexts["trade.demoBand"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["ask.go"].isEnabled)
        field.typeText(" on arbitrum")
        XCTAssertEqual(app.staticTexts["ask.reading"].label, "This one runs on pantessa.com.")
    }

    /// With nothing typed there is no line, and an example only fills the field.
    func testAnExampleFillsTheFieldAndTheLineReadsIt() {
        app.launchForTest(wallet)
        XCTAssertTrue(app.buttons["ask-button"].waitForExistence(timeout: 15))
        app.buttons["ask-button"].tap()
        waitForPrompt(5)
        XCTAssertFalse(app.staticTexts["ask.reading"].exists)
        app.buttons["Show me BTC"].tap()
        XCTAssertTrue(app.staticTexts["ask.reading"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["ask.reading"].label, "Opens the BTC chart.")
        XCTAssertEqual(app.staticTexts["ask.reading.detail"].label, "In the app.")
        XCTAssertTrue(app.buttons["ask.go"].exists, "the example did not run")
    }

    /// A sentence that only goes somewhere: the prompt closes and Markets shows that chart.
    func testASentenceOpensAChart() {
        app.launchForTest(wallet + ["-tab", "wallet", "-ask", "show me BTC", "-askGo", "YES"])
        // The chart covers the tab bar: its own expand button and title say where we are.
        XCTAssertTrue(app.buttons["chart.expand"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["BTC"].exists || app.navigationBars["BTC"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["wallet-tab-total"].exists)
        XCTAssertFalse(field.exists)
    }

    /// "wallet" from Markets goes to the Wallet tab; the sentence is then kept as a recent
    /// one, and a tap on it types it back in without running it.
    func testASentenceOpensTheWalletAndIsRemembered() {
        app.launchForTest(wallet + ["-ask", "wallet", "-askGo", "YES"])
        XCTAssertTrue(app.staticTexts["wallet-tab-total"].waitForExistence(timeout: 20) || app.descendants(matching: .any)["wallet-tab-total"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.tabBars.buttons["Wallet"].isSelected)
        app.buttons["ask-button"].tap()
        waitForPrompt(5)
        XCTAssertTrue(app.staticTexts["Recent"].exists || app.staticTexts["RECENT"].exists)
        XCTAssertFalse(app.buttons["Buy $10 of AAPL"].exists)
        app.buttons["wallet"].tap()
        XCTAssertTrue(app.staticTexts["ask.reading"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["ask.reading"].label, "Opens your wallet.")
        XCTAssertTrue(app.buttons["ask.go"].exists)
    }

    /// "my address" goes to the Wallet tab (the tab opens Receive once it reads the router).
    func testReceiveGoesToTheWalletTab() {
        app.launchForTest(wallet + ["-ask", "my address", "-askGo", "YES"])
        XCTAssertTrue(app.tabBars.buttons["Wallet"].waitForExistence(timeout: 15))
        let selected = NSPredicate(format: "isSelected == true")
        expectation(for: selected, evaluatedWith: app.tabBars.buttons["Wallet"])
        waitForExpectations(timeout: 15)
        XCTAssertFalse(field.exists)
    }

    /// A request through the router TYPES the words into the prompt. It never runs them:
    /// a swap sentence sits in the field, the line reads it back, and no trade sheet opens.
    func testTheRouterTypesAndNeverRuns() {
        app.launchForTest(wallet + ["-askRoute", "sell $5 of ETH", "-tradeDemo", "entry"])
        waitForPrompt()
        XCTAssertEqual(field.value as? String, "sell $5 of ETH")
        XCTAssertEqual(app.staticTexts["ask.reading"].label, "Sell $5 of ETH for USDC on Base.")
        XCTAssertFalse(app.staticTexts["trade.demoBand"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["ask.go"].isEnabled)
    }

    /// The icon on screen answers the router: on the Wallet tab it is Wallet's own icon.
    /// Go then leaves for Markets, on that chart.
    func testTheRouterIsAnsweredOnTheWalletTab() {
        app.launchForTest(wallet + ["-tab", "wallet", "-askRoute", "chart ETH"])
        waitForPrompt()
        XCTAssertTrue(app.tabBars.buttons["Wallet"].isSelected)
        XCTAssertEqual(field.value as? String, "chart ETH")
        app.buttons["ask.go"].tap()
        XCTAssertTrue(app.buttons["chart.expand"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["ETH"].exists || app.navigationBars["ETH"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["wallet-tab-total"].exists)
    }

    /// Opened from a market's chart, the examples are about that market. On one the app
    /// cannot trade they are handed off, and the line says so.
    func testTheExamplesFitTheMarket() {
        app.launchForTest(wallet + ["-askContext", "market:AAPL"])
        waitForPrompt()
        XCTAssertTrue(app.buttons["Buy $10 of AAPL"].exists)
        XCTAssertTrue(app.buttons["Sell $10 of AAPL"].exists)
        XCTAssertFalse(app.buttons["Swap $5 of ETH to USDC"].exists)
        app.buttons["Sell $10 of AAPL"].tap()
        XCTAssertTrue(app.staticTexts["ask.reading"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["ask.reading"].label, "This one runs on pantessa.com.")
    }

    func testTheExamplesFitTheHolding() {
        app.launchForTest(wallet + ["-tab", "wallet", "-askContext", "holding:USDC:42161"])
        waitForPrompt()
        XCTAssertTrue(app.buttons["Swap 5 USDC to ETH on Arbitrum"].exists)
        XCTAssertFalse(app.buttons["Send 5 USDC to 0x\u{2026}"].exists)
    }

    /// Recent sentences replace "Try"; Clear brings the examples back.
    func testRecentSentencesReplaceTryAndCanBeCleared() {
        var arguments = wallet
        arguments.removeLast()
        app.launchForTest(arguments + ["Chart ETH|Buy $10 of NVDA|send 5 USDC to 0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed"])
        XCTAssertTrue(app.buttons["ask-button"].waitForExistence(timeout: 15))
        app.buttons["ask-button"].tap()
        waitForPrompt(5)
        XCTAssertTrue(app.buttons["Chart ETH"].exists)
        XCTAssertTrue(app.buttons["Buy $10 of NVDA"].exists)
        XCTAssertFalse(app.buttons["Swap $5 of ETH to USDC"].exists)
        // A sentence with an address in it is never shown, even if it was stored.
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] '0x'")).count, 0)
        app.buttons["ask.recents.clear"].tap()
        XCTAssertTrue(app.buttons["Swap $5 of ETH to USDC"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Chart ETH"].exists)
    }

    /// Every tab has the Ask icon (the coordinator added it to Links and About after lane
    /// ask merged), so a request made while Links is on screen is answered THERE: the
    /// person is not moved, the words are typed in, nothing runs.
    func testARequestOnLinksIsAnsweredOnLinks() {
        app.launchForTest(wallet + ["-askRoute", "show me SOL", "-askRouteAfter", "5"])
        XCTAssertTrue(app.buttons["ask-button"].waitForExistence(timeout: 15))
        app.tabBars.buttons["Links"].tap()
        XCTAssertTrue(app.tabBars.buttons["Links"].isSelected)
        waitForPrompt(15)
        XCTAssertEqual(field.value as? String, "show me SOL")
        XCTAssertEqual(app.staticTexts["ask.reading"].label, "Opens the SOL chart.")
    }

    /// From the Wallet tab, with Markets already loaded underneath, a chart sentence still
    /// lands on that chart.
    func testFromTheWalletTabToAChart() {
        app.launchForTest(wallet + ["-ask", "wallet", "-askGo", "YES"])
        XCTAssertTrue(app.descendants(matching: .any)["wallet-tab-total"].waitForExistence(timeout: 20))
        app.buttons["ask-button"].tap()
        waitForPrompt(5)
        field.typeText("price of SOL")
        XCTAssertEqual(app.staticTexts["ask.reading"].label, "Opens the SOL chart.")
        app.buttons["ask.go"].tap()
        XCTAssertTrue(app.buttons["chart.expand"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["SOL"].exists || app.navigationBars["SOL"].exists)
    }

    // MARK: Security M4 (2026-12-01)

    /// A paste of several lines must not act by itself: the words sit in the field on one
    /// line, the prompt stays open, nothing is handed off and the app stays in front.
    func testAPastedLineBreakRunsNothing() {
        app.launchForTest(wallet + ["-askRoute", "", "-askPaste", "Buy $10 of AAPL\\nabandon ability able about"])
        waitForPrompt()
        XCTAssertTrue(app.staticTexts["ask.reading"].waitForExistence(timeout: 6))
        XCTAssertEqual(field.value as? String, "Buy $10 of AAPL abandon ability able about")
        sleep(2)
        XCTAssertTrue(app.buttons["ask.go"].exists, "the prompt still waits for Go")
        XCTAssertFalse(app.descendants(matching: .any)["ask.handoff"].exists)
        XCTAssertEqual(app.staticTexts["ask.reading"].label, "This one runs on pantessa.com.")
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// The message that says "paste this into Ask": a whole send sentence ending in a line
    /// break. It must not close the prompt into the send sheet.
    func testAPastedSendDoesNotOpenTheSendSheet() {
        app.launchForTest(wallet + ["-askRoute", "", "-sendDemo", "entry",
                                    "-askPaste", "send 5 USDC to 0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed\\n"])
        waitForPrompt()
        XCTAssertTrue(app.staticTexts["ask.reading"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.staticTexts["send.demoBand"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["ask.go"].exists)
        XCTAssertEqual(app.staticTexts["ask.reading"].label, "Send 5 USDC to 0x5aAe\u{2026}eAed on Base.")
    }

    /// Go on a sentence the app does not run only SHOWS the way to pantessa.com. Nothing
    /// leaves the app until the person taps that button.
    func testGoNeverLeavesTheAppByItself() {
        app.launchForTest(wallet + ["-ask", "Buy $10 of AAPL"])
        waitForPrompt()
        app.buttons["ask.go"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["ask.handoff"].waitForExistence(timeout: 5))
        sleep(3)
        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertTrue(app.descendants(matching: .any)["ask.handoff"].exists)
        // Not kept either: it was never handed off.
        app.buttons["Close"].tap()
        app.buttons["ask-button"].tap()
        waitForPrompt(5)
        XCTAssertTrue(app.buttons["Swap $5 of ETH to USDC"].exists)
        XCTAssertFalse(app.buttons["Buy $10 of NVDA"].exists)
        XCTAssertFalse(app.staticTexts["ask.recents"].exists)
    }
}
