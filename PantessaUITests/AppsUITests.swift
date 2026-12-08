import XCTest

/// Apps (2026-12-08). Only stand-ins are driven: `-walletPreview` (a wallet backend that
/// talks to nothing), `-walletBalances sample` and `-appsDemo sample` (made-up cards).
/// Nothing is read from the site and nothing is signed.
final class AppsUITests: XCTestCase {
    private let wallet = ["-wallet", "YES", "-walletPreview", "ready", "-demoLinks", "YES", "-walletBalances", "sample",
                          "-tab", "wallet", "-appsDemo", "sample"]

    override func setUp() { continueAfterFailure = false }

    func testTheWalletTabHasOneAppsRowThatOpensTheList() {
        let app = XCUIApplication()
        app.launchForTest(wallet)
        let row = app.buttons["wallet-tab-apps"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        XCTAssertTrue(app.buttons["apps-row-uniswap"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["apps-row-cow"].exists)
        XCTAssertTrue(app.buttons["apps-row-aave"].exists)
        XCTAssertFalse(app.buttons["apps-row-lido"].exists)
        XCTAssertTrue(app.buttons["apps-row-aave"].label.contains("$1,204.00"))
    }

    func testAnAppsPageShowsThePositionAndTypesASentenceIntoAsk() {
        let app = XCUIApplication()
        app.launchForTest(wallet + ["-walletPlace", "apps"])
        let aave = app.buttons["apps-row-aave"]
        XCTAssertTrue(aave.waitForExistence(timeout: 10))
        aave.tap()
        XCTAssertTrue(app.staticTexts["app-headline"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["app-headline"].label, "$1,204.00")
        let ask = app.buttons.matching(identifier: "app-ask").firstMatch
        XCTAssertEqual(ask.label, "Supply 10 USDC")
        ask.tap()
        // The sentence is typed into the prompt. It is not run.
        let field = app.descendants(matching: .any)["ask.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "Supply 10 USDC to Aave on Ethereum")
    }

    func testThePickerSwitchesAnAppOn() {
        let app = XCUIApplication()
        app.launchForTest(wallet + ["-walletPlace", "apps"])
        XCTAssertTrue(app.buttons["apps-edit"].waitForExistence(timeout: 10))
        app.buttons["apps-edit"].tap()
        let lido = app.switches["apps-toggle-lido"]
        XCTAssertTrue(lido.waitForExistence(timeout: 5))
        XCTAssertEqual(lido.value as? String, "0")
        lido.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        XCTAssertEqual(lido.value as? String, "1")
        app.buttons["apps-done"].tap()
        XCTAssertTrue(app.buttons["apps-row-lido"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["apps-row-lido"].label.contains("$310.20"))
    }

    func testWithEveryAppOffTheScreenOffersToAddOne() {
        let app = XCUIApplication()
        app.launchForTest(wallet + ["-walletPlace", "apps", "-appsOn", "none"])
        XCTAssertTrue(app.staticTexts["apps-none"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["apps-edit"].exists)
    }

    func testAReadThatFailsSaysSoAndKeepsTheApps() {
        let app = XCUIApplication()
        app.launchForTest(wallet.dropLast(2) + ["-appsDemo", "error", "-walletPlace", "apps"])
        XCTAssertTrue(app.staticTexts["apps-failed"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["apps-row-uniswap"].exists)
    }
}
