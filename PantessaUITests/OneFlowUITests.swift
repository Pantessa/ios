import XCTest

/// Lane qa (2026-11-30): the doors not covered elsewhere open THE account flow
/// (same heading element, same four buttons in the same order), and sign-out from
/// the account screen lands on the one door. Nothing signs in.
final class OneFlowUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws { continueAfterFailure = false }

    private func expectTheFlow(_ heading: String, file: StaticString = #filePath, line: UInt = #line) {
        let title = app.staticTexts["account-flow-heading"]
        XCTAssertTrue(title.waitForExistence(timeout: 10), file: file, line: line)
        XCTAssertEqual(title.label, heading, file: file, line: line)
        let order = ["connect-apple", "connect-google", "connect-email", "connect-pair", "connect-key"]
        for id in order { XCTAssertTrue(app.buttons[id].exists, "\(id) on \(heading)", file: file, line: line) }
        let ys = order.map { app.buttons[$0].frame.minY }
        XCTAssertEqual(ys, ys.sorted(), file: file, line: line)
    }

    /// Flow C: a link opened the app, signed out; the card's "connect" opens the flow.
    func testTheArrivalCardOpensTheFlow() {
        app.launchForTest(["-resetAccount", "YES", "-arrive", "ETH"])
        let connect = app.buttons["See your links: connect"]
        XCTAssertTrue(connect.waitForExistence(timeout: 15))
        connect.tap()
        expectTheFlow("Log in to see your links")
    }

    /// First run, step 3, is the flow itself (as a page, not a sheet).
    func testFirstRunStepThreeIsTheFlow() {
        app.launchArguments = ["-skipLaunch", "YES", "-resetOnboarding", "YES", "-resetAccount", "YES", "-onboarding", "steps"]
        app.launch()
        app.buttons.matching(NSPredicate(format: "label == %@", "Get started")).firstMatch.tap()
        let skip = app.buttons.matching(NSPredicate(format: "label == %@", "Skip and keep the starter watchlist")).firstMatch
        XCTAssertTrue(skip.waitForExistence(timeout: 10))
        skip.tap()
        expectTheFlow("Create an account or log in")
    }

    /// No wallet: the trade sheet's "Log in to trade" opens the same flow.
    func testTheTradeSheetWithNoWalletOpensTheFlow() {
        // `-walletPreview signedout`: the stand-in wallet, so this test starts nothing from Coinbase.
        app.launchForTest(["-resetAccount", "YES", "-chart", "ETH", "-walletPreview", "signedout", "-chartScroll", "bottom"])
        let trade = app.buttons["chart.trade"]
        XCTAssertTrue(trade.waitForExistence(timeout: 15))
        trade.tap()
        let logIn = app.buttons["Log in to trade"]
        XCTAssertTrue(logIn.waitForExistence(timeout: 10))
        logIn.tap()
        expectTheFlow("Log in to trade")
    }

    /// Re-pinned (squad ios-seamless, 2026-12-08): About no longer carries the account (no
    /// `about-account`, no Sign out). The account is the head of the left menu, and there is
    /// one sign-out, on the account screen. About is a page behind the menu.
    func testAboutCarriesNoAccountTheMenuHeadDoes() {
        app.launchForTest(["-demoLinks", "YES", "-tab", "about"])
        XCTAssertTrue(app.navigationBars["About"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["about-account"].exists, "the account left About")
        XCTAssertFalse(app.buttons["sign-out"].exists, "no Sign out on About")
        app.buttons["shell-back"].tap()
        XCTAssertTrue(app.buttons["menu-button"].waitForExistence(timeout: 10))
        app.buttons["menu-button"].tap()
        XCTAssertTrue(app.buttons["menu-account"].waitForExistence(timeout: 10), "the account is the menu's head")
    }

    /// The account screen's sign-out (reached from the menu's head) lands signed out: the
    /// menu's head is one "Log in" row, Links shows its door, Markets has no account picker.
    func testSignOutFromTheAccountScreenLandsOnTheOneDoor() {
        app.launchForTest(["-demoLinks", "YES", "-menu", "YES"])
        XCTAssertTrue(app.buttons["menu-account"].waitForExistence(timeout: 15))
        app.buttons["menu-account"].tap()
        XCTAssertTrue(app.buttons["sign-out"].waitForExistence(timeout: 10))
        app.buttons["sign-out"].tap()
        app.buttons.matching(identifier: "Sign out").allElementsBoundByIndex.last?.tap()
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: app.buttons["sign-out"])
        waitForExpectations(timeout: 10)
        // The sheet may need closing by hand after sign-out; close it if it is still up.
        if app.buttons["Close"].exists { app.buttons["Close"].tap() }

        XCTAssertTrue(app.buttons["menu-button"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.descendants(matching: .any)["watchlist-picker"].exists, "no account watchlist picker")
        app.buttons["menu-button"].tap()
        let head = app.buttons["menu-account"]
        XCTAssertTrue(head.waitForExistence(timeout: 10))
        XCTAssertEqual(head.value as? String, "Not logged in")
        XCTAssertEqual(head.label, "Log in", "signing out yourself needs no notice")

        app.buttons["menu-links"].tap()
        XCTAssertTrue(app.buttons["links-door"].waitForExistence(timeout: 10), "the Links door")
        XCTAssertFalse(app.descendants(matching: .any)["account-notice"].exists, "signing out yourself needs no notice")
    }
}
