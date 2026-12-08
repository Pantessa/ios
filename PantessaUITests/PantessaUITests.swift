import XCTest

/// Drives the real app against the live site. These need a network connection.
final class PantessaUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
    }

    private func row(_ symbol: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "market-\(symbol)").firstMatch
    }

    func testOpenAChartFromTheWatchlist() {
        app.launchForTest()
        XCTAssertTrue(row("BTC").waitForExistence(timeout: 20), "the starter watchlist shows BTC")

        // A live price has arrived when the row's label carries a dollar sign.
        let priced = NSPredicate(format: "label CONTAINS '$'")
        expectation(for: priced, evaluatedWith: row("BTC"))
        waitForExpectations(timeout: 20)

        row("BTC").tap()
        XCTAssertTrue(app.navigationBars["BTC"].waitForExistence(timeout: 10))

        // Squad ios-chart round 2: the header is the readout only while a finger holds the
        // chart, so "candles loaded" is the chart itself being on screen.
        let chart = app.descendants(matching: .any).matching(identifier: "candle-chart").firstMatch
        XCTAssertTrue(chart.waitForExistence(timeout: 20), "candles loaded and the chart is on screen")
        XCTAssertFalse(app.staticTexts["readout-title"].exists, "no candle is held, so the header shows the market")

        // Change the frame, and the chart loads again.
        app.buttons["1H"].tap()
        XCTAssertTrue(chart.waitForExistence(timeout: 20))
    }

    /// Holds a finger on the chart, then drags. While held, the header names
    /// the candle under the finger; on release it is the market again.
    func testHoldTheChartToReadACandle() {
        app.launchForTest(["-chart", "BTC"])

        let title = app.staticTexts["readout-title"]

        let chart = app.descendants(matching: .any).matching(identifier: "candle-chart").firstMatch
        XCTAssertTrue(chart.waitForExistence(timeout: 20))
        sleep(2)

        let start = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
        let end = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "before-hold"
        add(attachment)
        start.press(forDuration: 1.0, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 4.0)

        XCTAssertFalse(title.exists, "the header returns to the market on release")
        XCTAssertTrue(app.staticTexts["chart-price"].exists)
    }

    func testSearchFindsAStockByName() {
        app.launchForTest()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("nvid")
        XCTAssertTrue(row("NVDA").waitForExistence(timeout: 10))
    }

    /// The menu's head and the Links door open the SAME flow. Re-pinned (squad
    /// ios-seamless, 2026-12-08): the account button became the menu's head (`menu-account`),
    /// Links is a page behind the menu, and About no longer carries an account row.
    func testEveryDoorOpensTheOneAccountFlow() {
        app.launchForTest(["-resetAccount", "YES"])

        func expectTheFlow(_ heading: String) {
            let title = app.staticTexts["account-flow-heading"]
            XCTAssertTrue(title.waitForExistence(timeout: 5))
            XCTAssertEqual(title.label, heading)
            XCTAssertEqual(app.buttons["connect-apple"].label, "Continue with Apple")
            XCTAssertEqual(app.buttons["connect-google"].label, "Continue with Google")
            XCTAssertEqual(app.buttons["connect-email"].label, "Continue with email")
            // Apple first, then Google, then email, then pairing, then the key.
            let order = ["connect-apple", "connect-google", "connect-email", "connect-pair", "connect-key"].map { app.buttons[$0].frame.minY }
            XCTAssertEqual(order, order.sorted())
            // One app (2026-12-08): the app has a wallet in every build, so the flow makes the wallet's promise.
            XCTAssertTrue(app.staticTexts["Your wallet is yours alone. Pantessa never holds your money, and every trade asks you first."].exists)
        }

        // Markets: the menu's head.
        XCTAssertTrue(app.buttons["menu-button"].waitForExistence(timeout: 10))
        app.buttons["menu-button"].tap()
        XCTAssertTrue(app.buttons["menu-account"].waitForExistence(timeout: 5))
        app.buttons["menu-account"].tap()
        expectTheFlow("Create an account or log in")
        app.buttons["Cancel"].tap()

        // Links (a page behind the menu): the door.
        XCTAssertTrue(app.buttons["menu-button"].waitForExistence(timeout: 10))
        app.buttons["menu-button"].tap()
        XCTAssertTrue(app.buttons["menu-links"].waitForExistence(timeout: 5))
        app.buttons["menu-links"].tap()
        XCTAssertTrue(app.buttons["links-door"].waitForExistence(timeout: 10))
        app.buttons["links-door"].tap()
        expectTheFlow("Log in to see your links")

        // Typing a pair code is first class: lower case in, grouped upper case shown.
        app.buttons["connect-pair"].tap()
        let field = app.textFields["pair-code"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("abcd2")
        XCTAssertEqual(field.value as? String, "ABCD-2")
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["Cancel"].tap()

        // About carries no account row now: the menu's head is the one door.
        XCTAssertTrue(app.buttons["shell-back"].waitForExistence(timeout: 5))
        app.buttons["shell-back"].tap()
        XCTAssertTrue(app.buttons["menu-button"].waitForExistence(timeout: 10))
        app.buttons["menu-button"].tap()
        XCTAssertTrue(app.buttons["menu-about"].waitForExistence(timeout: 5))
        app.buttons["menu-about"].tap()
        XCTAssertTrue(app.navigationBars["About"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["about-account"].exists)
    }

    /// A removed phone: one sentence and "Log in again", which opens the same flow.
    func testARemovedPhoneLogsInAgainThroughTheSameFlow() {
        app.launchForTest(["-accountRemoved", "YES", "-tab", "links"])
        XCTAssertTrue(app.buttons["log-in-again"].waitForExistence(timeout: 10))
        app.buttons["log-in-again"].tap()
        let title = app.staticTexts["account-flow-heading"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, "Log in again")
        XCTAssertEqual(app.staticTexts["account-flow-sentence"].label, "This iPhone was removed from your Pantessa account. Log in again to use it here.")
        XCTAssertTrue(app.buttons["connect-apple"].exists)
    }

    /// Connected (sample account): the account screen from the menu's head, and its one Sign out.
    func testSignOutFromTheAccountScreenLandsOnTheDoor() {
        app.launchForTest(["-demoLinks", "YES", "-menu", "YES"])
        XCTAssertTrue(app.buttons["menu-account"].waitForExistence(timeout: 10))
        app.buttons["menu-account"].tap()
        XCTAssertTrue(app.buttons["copy-address"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["manage-sign-in"].exists || app.links["manage-sign-in"].exists)
        app.buttons["sign-out"].tap()
        app.buttons.matching(identifier: "Sign out").allElementsBoundByIndex.last?.tap()
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: app.buttons["sign-out"])
        waitForExpectations(timeout: 10)
        XCTAssertTrue(app.buttons["menu-button"].waitForExistence(timeout: 10), "signed out, the sheet closed by itself")
        app.buttons["menu-button"].tap()
        XCTAssertTrue(app.buttons["menu-links"].waitForExistence(timeout: 5))
        app.buttons["menu-links"].tap()
        XCTAssertTrue(app.buttons["links-door"].waitForExistence(timeout: 10))
    }
}
