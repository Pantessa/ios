import XCTest

/// Lane trade (2026-11-30): the trade sheet. Only the DEBUG demo (fixtures + MockSigner,
/// "Demo, nothing is sent") is driven; no real wallet, no network send.
///
/// 2026-12-01 (squad ios-act, lane fix, asked by lane qa): every launch with `-wallet YES`
/// also names `-walletPreview ready`, so the app's wallet runs on the stand-in that talks to
/// nothing. Without it the app handed out `AppWallet.shared` and started the real Coinbase
/// kit in the simulator on every run (nobody signed in, but the squad's rule is "never").
final class TradeSheetUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws { continueAfterFailure = false }

    /// Switch off: ETH's chart keeps the pantessa.com hand-off and has no in-app trade button.
    func testSwitchOffKeepsTheHandOff() {
        app.launchForTest(["-chart", "ETH", "-wallet", "NO", "-features.wallet", "NO", "-chartScroll", "bottom"])
        XCTAssertTrue(app.links["Trade ETH on pantessa.com"].waitForExistence(timeout: 15)
                      || app.buttons["Trade ETH on pantessa.com"].waitForExistence(timeout: 1))
        XCTAssertFalse(app.buttons["chart.trade"].exists)
    }

    /// Review → confirm step 1 → step 2 → done, all in the demo.
    func testDemoRunsBothStepsBehindTheBand() {
        app.launchForTest(["-chart", "ETH", "-wallet", "YES", "-walletPreview", "ready", "-tradeDemo", "review"])
        XCTAssertTrue(app.staticTexts["trade.demoBand"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Allow the Uniswap router to take exactly 5 USDC"].exists)
        app.buttons["trade.continue"].tap()
        let confirm = app.buttons["trade.confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.buttons["Confirm step 2 with Face ID"].waitForExistence(timeout: 10))
        app.buttons["trade.confirm"].tap()
        XCTAssertTrue(app.staticTexts["Done"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["trade.demoBand"].exists)
    }

    /// An earlier transaction may still be on its way: Review shows the hold, not a review.
    func testHeldShowsTheWaitAndNoReview() {
        app.launchForTest(["-chart", "ETH", "-wallet", "YES", "-walletPreview", "ready", "-tradeDemo", "held"])
        XCTAssertTrue(app.staticTexts["trade.demoBand"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Your last transaction from this wallet may still be on its way. Wait a minute, then try again."]
            .waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["trade.continue"].exists)
        XCTAssertFalse(app.buttons["trade.confirm"].exists)
        XCTAssertTrue(app.buttons["Back"].exists)
    }

    /// security.md M1: while a step is in flight the sheet cannot be closed or swiped away.
    func testCloseAndSwipeAreOffWhileAStepIsInFlight() {
        app.launchForTest(["-chart", "ETH", "-wallet", "YES", "-walletPreview", "ready", "-tradeDemo", "waiting"])
        XCTAssertTrue(app.staticTexts["trade.demoBand"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Waiting for Base to confirm the approval"].waitForExistence(timeout: 5))
        let close = app.buttons["trade.close"]
        XCTAssertTrue(close.exists)
        XCTAssertFalse(close.isEnabled)
        close.tap()
        app.staticTexts["trade.demoBand"].swipeDown(velocity: .fast)
        XCTAssertTrue(app.staticTexts["Waiting for Base to confirm the approval"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["trade.demoBand"].exists)
    }

    /// Before Confirm is pressed nothing is in flight: Close works.
    func testCloseWorksBeforeConfirm() {
        app.launchForTest(["-chart", "ETH", "-wallet", "YES", "-walletPreview", "ready", "-tradeDemo", "review"])
        XCTAssertTrue(app.staticTexts["trade.demoBand"].waitForExistence(timeout: 15))
        app.buttons["trade.continue"].tap()
        XCTAssertTrue(app.buttons["trade.confirm"].waitForExistence(timeout: 5))
        let close = app.buttons["trade.close"]
        XCTAssertTrue(close.isEnabled)
        close.tap()
        XCTAssertFalse(app.staticTexts["trade.demoBand"].waitForExistence(timeout: 2))
    }

    /// The form opened on an exact amount of ETH: the review pays exactly that.
    func testAnExactSellReviewsExactlyTheAmount() {
        app.launchForTest(["-chart", "ETH", "-wallet", "YES", "-walletPreview", "ready", "-tradeDemo", "sellexact"])
        XCTAssertTrue(app.staticTexts["trade.demoBand"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Exactly 0.001 ETH"].waitForExistence(timeout: 5))
        app.buttons["Review"].tap()
        XCTAssertTrue(app.buttons["trade.continue"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["0.001 ETH"].exists)
        XCTAssertTrue(app.staticTexts["Send exactly 0.001 ETH to Uniswap and receive at least 1.632418 USDC in your wallet"].exists
                      || app.staticTexts.containing(NSPredicate(format: "label CONTAINS '0.001 ETH'")).count >= 1)
    }

    func testBlockedForFundsShowsTheAddress() {
        app.launchForTest(["-chart", "ETH", "-wallet", "YES", "-walletPreview", "ready", "-tradeDemo", "blocked"])
        XCTAssertTrue(app.staticTexts["Not enough in your wallet yet"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Copy the address"].exists)
    }
}
