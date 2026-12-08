import XCTest

/// Squad ios-seamless, lane shell (2026-12-08): two tabs in the bar, and the left menu for
/// the account, Links and About. Only stand-ins are driven (`-walletPreview`, `-demoLinks`):
/// no real wallet, no sign-in, nothing sent.
final class ShellUITests: XCTestCase {
    private let app = XCUIApplication()
    /// A stand-in wallet and the sample account.
    private let on = ["-wallet", "YES", "-walletPreview", "ready", "-demoLinks", "YES", "-walletBalances", "sample"]
    /// The same app with nobody connected.
    private let nobody = ["-wallet", "YES", "-walletPreview", "signedout", "-resetAccount", "YES"]

    override func setUpWithError() throws { continueAfterFailure = false }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private var menuLinks: XCUIElement { app.buttons["menu-links"] }

    private func gone(_ element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if !element.exists { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return !element.exists
    }

    private func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    /// A drag that starts on the very left edge of the screen.
    private func dragFromTheLeftEdge(to x: CGFloat = 0.8) {
        point(0, 0.5).press(forDuration: 0.05, thenDragTo: point(x, 0.5))
    }

    // MARK: The bar

    func testTheBarHoldsMarketsAndWalletOnly() {
        app.launchForTest(on)
        XCTAssertTrue(app.tabBars.buttons["Markets"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.tabBars.buttons["Wallet"].exists)
        XCTAssertFalse(app.tabBars.buttons["Links"].exists)
        XCTAssertFalse(app.tabBars.buttons["About"].exists)
        XCTAssertEqual(app.tabBars.buttons.count, 2)
        XCTAssertTrue(app.tabBars.buttons["Markets"].isSelected)
        // Closed, the menu is not there for a finger or for VoiceOver.
        XCTAssertFalse(menuLinks.exists)
    }

    // MARK: The menu

    func testTheButtonOpensTheMenuWithEverythingInIt() {
        app.launchForTest(on + ["-tab", "wallet"])
        XCTAssertTrue(app.buttons["menu-button"].waitForExistence(timeout: 15))
        app.buttons["menu-button"].tap()
        XCTAssertTrue(menuLinks.waitForExistence(timeout: 5))
        for id in ["menu-account", "menu-about", "menu-site", "menu-x", "menu-telegram", "menu-privacy", "menu-terms"] {
            XCTAssertTrue(element(id).exists, id)
        }
        XCTAssertTrue(element("menu-version").exists)
        XCTAssertTrue(element("menu-head").exists)
        // Every row is big enough for a thumb.
        for id in ["menu-account", "menu-links", "menu-about", "menu-site", "menu-x", "menu-telegram", "menu-privacy", "menu-terms"] {
            XCTAssertGreaterThanOrEqual(element(id).frame.height, 44, id)
        }
        // The account is at the head: above Links, which is above About.
        XCTAssertLessThan(element("menu-account").frame.minY, menuLinks.frame.minY)
        XCTAssertLessThan(menuLinks.frame.minY, element("menu-about").frame.minY)
        XCTAssertTrue(element("menu-account").label.contains("sample"))
    }

    func testATapOutsideClosesTheMenu() {
        app.launchForTest(on + ["-menu", "YES"])
        XCTAssertTrue(menuLinks.waitForExistence(timeout: 15))
        point(0.95, 0.5).tap()
        XCTAssertTrue(gone(menuLinks))
        XCTAssertTrue(app.tabBars.buttons["Markets"].isSelected)
    }

    func testADragLeftClosesTheMenu() {
        app.launchForTest(on + ["-menu", "YES"])
        XCTAssertTrue(menuLinks.waitForExistence(timeout: 15))
        point(0.6, 0.6).press(forDuration: 0.05, thenDragTo: point(0.02, 0.6))
        XCTAssertTrue(gone(menuLinks))
    }

    func testADragFromTheLeftEdgeOpensTheMenu() {
        app.launchForTest(on)
        XCTAssertTrue(app.tabBars.buttons["Markets"].waitForExistence(timeout: 15))
        XCTAssertFalse(menuLinks.exists)
        dragFromTheLeftEdge()
        XCTAssertTrue(menuLinks.waitForExistence(timeout: 5))
    }

    func testAShortDragFromTheEdgeFallsBackClosed() {
        app.launchForTest(on)
        XCTAssertTrue(app.tabBars.buttons["Markets"].waitForExistence(timeout: 15))
        point(0, 0.5).press(forDuration: 0.05, thenDragTo: point(0.12, 0.5), withVelocity: .slow, thenHoldForDuration: 0.3)
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        XCTAssertFalse(menuLinks.exists)
    }

    func testASlowDragPastHalfwaySettlesOpen() {
        app.launchForTest(on)
        XCTAssertTrue(app.tabBars.buttons["Markets"].waitForExistence(timeout: 15))
        point(0, 0.5).press(forDuration: 0.05, thenDragTo: point(0.5, 0.5), withVelocity: .slow, thenHoldForDuration: 1.5)
        XCTAssertTrue(menuLinks.waitForExistence(timeout: 5))
    }

    /// The edge drag takes nothing from the list: a finger that starts near the left edge
    /// and moves up still scrolls Markets, and the menu stays shut.
    func testTheListStillScrollsBesideTheEdge() {
        app.launchForTest(on + ["-section", "crypto"])
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'market-'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        let name = row.identifier
        let before = row.frame.minY
        point(0.06, 0.7).press(forDuration: 0.05, thenDragTo: point(0.06, 0.3))
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        let same = app.descendants(matching: .any)[name].firstMatch
        XCTAssertTrue(!same.exists || same.frame.minY < before - 40, "the list moved")
        XCTAssertFalse(menuLinks.exists)
    }

    /// On a pushed screen the left edge is the back swipe: the chart goes, the menu stays shut.
    func testOnAChartTheBackSwipeWins() {
        app.launchForTest(on + ["-chart", "ETH"])
        XCTAssertTrue(app.buttons["chart.expand"].waitForExistence(timeout: 20))
        dragFromTheLeftEdge()
        XCTAssertTrue(gone(app.buttons["chart.expand"], timeout: 8), "the chart went back")
        XCTAssertFalse(menuLinks.exists, "the menu did not open")
        XCTAssertTrue(app.tabBars.buttons["Markets"].waitForExistence(timeout: 5))
    }

    /// Words arriving for the prompt do not leave the menu open over the app.
    func testARequestForThePromptClosesTheMenu() {
        app.launchForTest(on + ["-menu", "YES"])
        XCTAssertTrue(menuLinks.waitForExistence(timeout: 15))
        app.open(URL(string: "pantessa://ask?q=chart%20BTC")!)
        // The prompt rises with the words typed. Closed, the person is on the app, not on a menu.
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 15))
        app.buttons["Close"].tap()
        XCTAssertTrue(app.tabBars.buttons["Markets"].waitForExistence(timeout: 5))
        XCTAssertTrue(gone(menuLinks, timeout: 5))
    }

    // MARK: The account at the head

    func testTheAccountRowOpensTheAccountScreen() {
        app.launchForTest(on + ["-menu", "YES"])
        XCTAssertTrue(app.buttons["menu-account"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.buttons["menu-account"].value as? String, "Connected")
        app.buttons["menu-account"].tap()
        XCTAssertTrue(element("connected-card").waitForExistence(timeout: 10))
        app.buttons["Close"].tap()
        // A pick closed the menu: the person is back where they were.
        XCTAssertTrue(gone(element("connected-card")))
        XCTAssertFalse(menuLinks.exists)
        XCTAssertTrue(app.tabBars.buttons["Markets"].isSelected)
    }

    func testNotConnectedTheHeadIsOneLogInRow() {
        app.launchForTest(nobody + ["-menu", "YES"])
        XCTAssertTrue(app.buttons["menu-account"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.buttons["menu-account"].label, "Log in")
        XCTAssertEqual(app.buttons["menu-account"].value as? String, "Not logged in")
        app.buttons["menu-account"].tap()
        XCTAssertTrue(element("account-flow-heading").waitForExistence(timeout: 10))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(gone(element("account-flow-heading")))
        XCTAssertFalse(menuLinks.exists)
    }

    // MARK: Links and About

    func testLinksOpensFromTheMenuAndBackReturnsToTheTab() {
        app.launchForTest(on + ["-tab", "wallet"])
        XCTAssertTrue(app.buttons["menu-button"].waitForExistence(timeout: 15))
        app.buttons["menu-button"].tap()
        XCTAssertTrue(menuLinks.waitForExistence(timeout: 5))
        menuLinks.tap()
        XCTAssertTrue(app.navigationBars["Links"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["shell-back"].exists)
        XCTAssertTrue(gone(menuLinks), "the menu is put away under the page")
        XCTAssertTrue(app.staticTexts["Earned from links"].exists || app.staticTexts["EARNED FROM LINKS"].exists)
        app.buttons["shell-back"].tap()
        XCTAssertTrue(gone(app.navigationBars["Links"]))
        XCTAssertTrue(app.tabBars.buttons["Wallet"].isSelected, "back to the tab the person was on")
        XCTAssertFalse(menuLinks.exists)
    }

    func testAboutOpensFromTheMenuWithoutWhatTheMenuCarries() {
        app.launchForTest(on + ["-menu", "YES"])
        XCTAssertTrue(app.buttons["menu-about"].waitForExistence(timeout: 15))
        app.buttons["menu-about"].tap()
        XCTAssertTrue(app.navigationBars["About"].waitForExistence(timeout: 5))
        XCTAssertTrue(element("about-what").exists)
        XCTAssertTrue(gone(menuLinks))
        // The account, privacy, terms and the version moved to the menu.
        XCTAssertFalse(app.buttons["about-account"].exists)
        XCTAssertFalse(app.buttons["sign-out"].exists)
        XCTAssertFalse(app.staticTexts["Privacy"].exists)
        XCTAssertFalse(app.staticTexts["Terms"].exists)
        app.buttons["shell-back"].tap()
        XCTAssertTrue(gone(app.navigationBars["About"]))
        XCTAssertTrue(app.tabBars.buttons["Markets"].isSelected)
    }

    func testTheTabArgumentsStillOpenThePages() {
        app.launchForTest(on + ["-tab", "links"])
        XCTAssertTrue(app.navigationBars["Links"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["shell-back"].exists)
        app.terminate()
        app.launchForTest(on + ["-tab", "about"])
        XCTAssertTrue(app.navigationBars["About"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["shell-back"].exists)
    }

    func testADragFromTheLeftEdgeClosesAPage() {
        app.launchForTest(on + ["-tab", "links"])
        XCTAssertTrue(app.navigationBars["Links"].waitForExistence(timeout: 15))
        dragFromTheLeftEdge()
        XCTAssertTrue(gone(app.navigationBars["Links"]))
        XCTAssertTrue(app.tabBars.buttons["Markets"].waitForExistence(timeout: 5))
        XCTAssertFalse(menuLinks.exists, "the drag closed the page; it did not open the menu")
    }

    /// With one of the person's links pushed, the edge is that stack's back swipe: one
    /// screen back, and Links is still there.
    func testOnALinksOwnPageTheBackSwipeGoesBackOneScreen() {
        app.launchForTest(on + ["-tab", "links", "-link", "eth-swap"])
        XCTAssertTrue(app.navigationBars["Link"].waitForExistence(timeout: 15))
        dragFromTheLeftEdge()
        XCTAssertTrue(app.navigationBars["Links"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["shell-back"].waitForExistence(timeout: 5))
    }

    /// No dead end: a chart link that arrives while a page is up closes the page.
    func testAChartLinkLeavesAPageForTheChart() {
        app.launchForTest(on + ["-tab", "about"])
        XCTAssertTrue(app.navigationBars["About"].waitForExistence(timeout: 15))
        app.open(URL(string: "pantessa://t/ETH")!)
        XCTAssertTrue(gone(app.navigationBars["About"], timeout: 15))
    }
}
