import XCTest

/// Apps. Only stand-ins are driven: `-walletPreview` (a wallet backend that talks to
/// nothing), `-walletBalances sample` and `-appsDemo sample` (made-up cards). Nothing is
/// read from the site and nothing is signed.
final class AppsUITests: XCTestCase {
    private let wallet = ["-walletPreview", "ready", "-demoLinks", "YES", "-walletBalances", "sample",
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
        // The wallet's own sentences lead; the app's starters follow, each once.
        let asks = app.buttons.matching(identifier: "app-ask")
        XCTAssertEqual(asks.allElementsBoundByIndex.map(\.label), ["Supply 10 USDC", "Withdraw my USDC", "Best supply APYs"])
        asks.firstMatch.tap()
        // The sentence is typed into the prompt. It is not run.
        let field = app.descendants(matching: .any)["ask.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "Supply 10 USDC to Aave on Ethereum")
    }

    func testAnAppWithNothingHeldIsNotADeadEnd() {
        // NEAR Intents sends no card. Its page is the app and what to ask it.
        let app = XCUIApplication()
        app.launchForTest(wallet + ["-walletPlace", "apps", "-appsOn", "uniswap,near", "-appsOpen", "near"])
        let asks = app.buttons.matching(identifier: "app-ask")
        XCTAssertTrue(asks.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(asks.count, 3)
        XCTAssertFalse(app.staticTexts["app-nothing"].exists)
        asks.element(boundBy: 2).tap()
        let field = app.descendants(matching: .any)["ask.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "How do cross-chain swaps work?")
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
        // The app just switched on is read without leaving the list.
        let figure = NSPredicate(format: "label CONTAINS %@", "$310.20")
        expectation(for: figure, evaluatedWith: app.buttons["apps-row-lido"])
        waitForExpectations(timeout: 5)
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

    func testAFailedReadStillLeavesAnAppSomethingToAsk() {
        let app = XCUIApplication()
        app.launchForTest(wallet.dropLast(2) + ["-appsDemo", "error", "-walletPlace", "apps", "-appsOpen", "cow"])
        // A cold launch into a pushed page under load (qa saw this fail once with three
        // simulators running): wait longer, and for the sentences themselves, before counting.
        XCTAssertTrue(app.staticTexts["app-nothing"].waitForExistence(timeout: 25))
        let asks = app.buttons.matching(identifier: "app-ask")
        XCTAssertTrue(asks.element(boundBy: 1).waitForExistence(timeout: 10))
        XCTAssertEqual(asks.count, 2)
    }

    // MARK: - The strip (in its debug gallery: the prompt and the bar place it)

    func testTheStripPicksAnAppAndSaysItsName() {
        let app = XCUIApplication()
        app.launchForTest(wallet + ["-walletPlace", "apps", "-appsGallery", "strip"])
        // The second strip on the page starts with Uniswap picked.
        let uniswap = app.buttons.matching(identifier: "app-strip-uniswap").element(boundBy: 1)
        let cow = app.buttons.matching(identifier: "app-strip-cow").element(boundBy: 1)
        XCTAssertTrue(uniswap.waitForExistence(timeout: 10))
        XCTAssertTrue(uniswap.isSelected)
        XCTAssertFalse(cow.isSelected)
        XCTAssertEqual(cow.label, "CoW Swap")
        // Every mark is a full target, however small its drawing.
        XCTAssertGreaterThanOrEqual(cow.frame.height, 43.9)
        XCTAssertGreaterThanOrEqual(cow.frame.width, 43.9)
        cow.tap()
        XCTAssertTrue(cow.isSelected)
        XCTAssertFalse(uniswap.isSelected)
        // Its starter sentences are the ones showing now.
        XCTAssertTrue(app.staticTexts["Why CoW?"].waitForExistence(timeout: 3))
        // Pressing the picked one again is the host's to read: here it unpicks.
        cow.tap()
        XCTAssertFalse(cow.isSelected)
    }

    func testAThumbThatLandsBesideAMarkStillPicksIt() {
        // A mark is 36 points wide; half the gap on each side is its own, so the target is 44.
        let app = XCUIApplication()
        app.launchForTest(wallet + ["-walletPlace", "apps", "-appsGallery", "strip"])
        let aave = app.buttons.matching(identifier: "app-strip-aave").element(boundBy: 1)
        XCTAssertTrue(aave.waitForExistence(timeout: 10))
        XCTAssertFalse(aave.isSelected)
        // Two points inside its target: beside the 36 point mark, in the gap.
        XCTAssertGreaterThanOrEqual(aave.frame.width, 43.9)
        aave.coordinate(withNormalizedOffset: CGVector(dx: 2 / aave.frame.width, dy: 0.5)).tap()
        XCTAssertTrue(aave.isSelected)
        // And four points above the mark, inside its 44 point row.
        let cow = app.buttons.matching(identifier: "app-strip-cow").element(boundBy: 1)
        cow.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1 / cow.frame.height)).tap()
        XCTAssertTrue(cow.isSelected)
    }

    func testInAListRowOnePressPicksOneMark() {
        // The bar holds the strip in a list row, where a system button fires with any tap
        // on the row. The strip's own buttons must not.
        let app = XCUIApplication()
        app.launchForTest(wallet + ["-walletPlace", "apps", "-appsGallery", "strip"])
        let list = app.descendants(matching: .any)["apps-gallery-list"]
        XCTAssertTrue(list.waitForExistence(timeout: 10))
        app.swipeUp()
        let cow = list.buttons["app-strip-cow"]
        XCTAssertTrue(cow.waitForExistence(timeout: 5))
        cow.tap()
        XCTAssertTrue(app.staticTexts["Picks 1"].waitForExistence(timeout: 3))
        XCTAssertTrue(cow.isSelected)
        XCTAssertFalse(list.buttons["app-strip-uniswap"].isSelected)
        // A tap on the row beside the marks picks nothing.
        app.staticTexts["apps-gallery-list-picks"].tap()
        XCTAssertTrue(app.staticTexts["Picks 1"].exists)
    }

    func testTheStripsPlusAsksForThePicker() {
        let app = XCUIApplication()
        app.launchForTest(wallet + ["-walletPlace", "apps", "-appsGallery", "strip"])
        let add = app.buttons.matching(identifier: "app-strip-edit").firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        XCTAssertEqual(add.label, "Add or remove apps")
        add.tap()
        XCTAssertTrue(app.staticTexts["Add pressed 1"].waitForExistence(timeout: 3))
    }
}
