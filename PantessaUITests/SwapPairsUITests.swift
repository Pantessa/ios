import XCTest

/// Apps slice 2 (2026-12-08): Uniswap's page opens the trade sheet, and the sheet's pair can
/// be picked. Only stand-ins are driven (`-walletPreview`, `-walletBalances sample`,
/// `-appsDemo sample`, `-tradeDemo entry`): nothing is read from the site, built or signed.
final class SwapPairsUITests: XCTestCase {
    private let wallet = ["-wallet", "YES", "-walletPreview", "ready", "-demoLinks", "YES", "-walletBalances", "sample",
                          "-tab", "wallet", "-appsDemo", "sample", "-tradeDemo", "entry"]

    override func setUp() { continueAfterFailure = false }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testUniswapsPageOpensTheTradeSheetAndThePairCanBePicked() {
        let app = XCUIApplication()
        app.launchForTest(wallet + ["-walletPlace", "apps", "-appsOpen", "uniswap"])
        let swap = app.buttons["app-swap"]
        XCTAssertTrue(swap.waitForExistence(timeout: 10))
        shot("uniswap-page")
        swap.tap()
        // The same sheet the wallet's rows open, on "Buy ETH with USDC".
        XCTAssertTrue(app.staticTexts["trade.demoBand"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.navigationBars["Buy ETH"].exists)
        let token = app.buttons["trade.token"]
        let counter = app.buttons["trade.counter"]
        XCTAssertEqual(token.label, "Token: ETH")
        XCTAssertEqual(counter.label, "Pay with: USDC")
        shot("sheet-eth-usdc")

        // ETH is never offered against WETH.
        counter.tap()
        XCTAssertTrue(app.buttons["trade.counter.DAI"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["trade.counter.USDBC"].exists)
        XCTAssertFalse(app.buttons["trade.counter.WETH"].exists)
        XCTAssertFalse(app.buttons["trade.counter.ETH"].exists)
        app.buttons["trade.counter.DAI"].tap()
        XCTAssertEqual(counter.label, "Pay with: DAI")

        token.tap()
        XCTAssertTrue(app.buttons["trade.token.WETH"].waitForExistence(timeout: 5))
        app.buttons["trade.token.WETH"].tap()
        XCTAssertTrue(app.navigationBars["Buy WETH"].waitForExistence(timeout: 5))
        XCTAssertEqual(counter.label, "Pay with: DAI")
        shot("sheet-weth-dai")
    }

    /// Other apps' pages have no Swap button: only Uniswap's opens the sheet.
    func testOnlyUniswapsPageHasSwap() {
        let app = XCUIApplication()
        app.launchForTest(wallet + ["-walletPlace", "apps", "-appsOpen", "aave"])
        XCTAssertTrue(app.staticTexts["app-headline"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["app-swap"].exists)
    }
}
