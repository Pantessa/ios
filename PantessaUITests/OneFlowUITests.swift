import XCTest

/// Lane qa (2026-11-30): the doors not covered elsewhere open THE account flow
/// (same heading element, same four buttons in the same order), and sign-out from
/// About lands where sign-out from the account screen lands. Nothing signs in.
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

    /// Switch on, no wallet: the trade sheet's "Log in to trade" opens the same flow.
    func testTheTradeSheetWithNoWalletOpensTheFlow() {
        // `-walletPreview signedout`: the stand-in wallet, so this test starts nothing from Coinbase.
        app.launchForTest(["-resetAccount", "YES", "-chart", "ETH", "-wallet", "YES", "-walletPreview", "signedout", "-chartScroll", "bottom"])
        let trade = app.buttons["chart.trade"]
        XCTAssertTrue(trade.waitForExistence(timeout: 15))
        trade.tap()
        let logIn = app.buttons["Log in to trade"]
        XCTAssertTrue(logIn.waitForExistence(timeout: 10))
        logIn.tap()
        expectTheFlow("Log in to trade")
    }

    /// Sign out from About: the same signed-out state as from the account screen.
    func testSignOutFromAboutLandsOnTheSameDoor() {
        app.launchForTest(["-demoLinks", "YES", "-tab", "about"])
        let signOut = app.buttons["sign-out"]
        XCTAssertTrue(signOut.waitForExistence(timeout: 10))
        signOut.tap()
        app.buttons.matching(identifier: "Sign out").allElementsBoundByIndex.last?.tap()
        XCTAssertTrue(app.buttons["about-account"].waitForExistence(timeout: 10))
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: signOut)
        waitForExpectations(timeout: 10)
        XCTAssertEqual(app.buttons["about-account"].label.contains("Create an account or log in"), true)

        app.tabBars.buttons["Links"].tap()
        XCTAssertTrue(app.buttons["links-door"].waitForExistence(timeout: 10), "the Links door")
        XCTAssertFalse(app.descendants(matching: .any)["account-notice"].exists, "signing out yourself needs no notice")
        XCTAssertEqual(app.buttons["account-button"].value as? String, "Not logged in")

        app.tabBars.buttons["Markets"].tap()
        XCTAssertTrue(app.buttons["account-button"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["account-button"].value as? String, "Not logged in")
        XCTAssertFalse(app.descendants(matching: .any)["watchlist-picker"].exists, "no account watchlist picker")
    }

    /// The account screen's sign-out lands in the same state (button, Markets).
    func testSignOutFromTheAccountScreenMatchesAbout() {
        app.launchForTest(["-demoLinks", "YES", "-tab", "links"])
        XCTAssertTrue(app.buttons["account-button"].waitForExistence(timeout: 10))
        app.buttons["account-button"].tap()
        XCTAssertTrue(app.buttons["sign-out"].waitForExistence(timeout: 5))
        app.buttons["sign-out"].tap()
        app.buttons.matching(identifier: "Sign out").allElementsBoundByIndex.last?.tap()
        XCTAssertTrue(app.buttons["links-door"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.descendants(matching: .any)["account-notice"].exists)
        XCTAssertEqual(app.buttons["account-button"].value as? String, "Not logged in")
        app.tabBars.buttons["Markets"].tap()
        XCTAssertTrue(app.buttons["account-button"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["account-button"].value as? String, "Not logged in")
        XCTAssertFalse(app.descendants(matching: .any)["watchlist-picker"].exists)
        app.tabBars.buttons["About"].tap()
        XCTAssertTrue(app.buttons["about-account"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["about-account"].label.contains("Create an account or log in"))
        XCTAssertFalse(app.buttons["sign-out"].exists)
    }
}
