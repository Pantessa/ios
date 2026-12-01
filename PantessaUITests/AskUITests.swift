import XCTest

/// Ask (2026-12-01): the prompt. Only stand-ins are driven (`-walletPreview`, `-tradeDemo`,
/// `-sendDemo`: fixtures and `MockSigner`). No real wallet, no network send.
final class AskUITests: XCTestCase {
    private let app = XCUIApplication()
    private let wallet = ["-wallet", "YES", "-walletPreview", "ready", "-demoLinks", "YES", "-walletBalances", "sample"]

    override func setUpWithError() throws { continueAfterFailure = false }

    /// Switch off: Markets has no Ask icon.
    func testSwitchOffHasNoAskIcon() {
        app.launchForTest(["-wallet", "NO", "-features.wallet", "NO"])
        XCTAssertTrue(app.buttons["account-button"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["ask-button"].exists)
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
}
