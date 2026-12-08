import XCTest

/// Lane chart (squad ios-act, 2026-12-01): what the chart screen shows at rest, and what it
/// knows of the wallet. The wallet here is the stand-in (`-walletPreview ready`,
/// `-walletBalances sample`): it talks to nothing and nothing is signed. Needs the live site
/// for candles and the price.
final class ChartActUITests: XCTestCase {
    private let app = XCUIApplication()
    private let walletOn = ["-wallet", "YES", "-walletPreview", "ready", "-demoLinks", "YES", "-walletBalances", "sample"]

    override func setUpWithError() throws { continueAfterFailure = false }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func openChart(_ extra: [String]) {
        app.launchForTest(["-chart", "ETH", "-chart.timeframe", "1d", "-levels", "none"] + extra)
        XCTAssertTrue(app.descendants(matching: .any)["candle-chart"].waitForExistence(timeout: 25))
        sleep(2)
    }

    /// The rough edge: the study chips peeked under the timeframes at rest, cut off. At rest
    /// the timeframe row is whole and on screen, the chips are wholly under the fold, and one
    /// short scroll brings them up.
    func testAtRestOnlyTheTimeframesShowUnderTheChart() {
        openChart([])
        let screen = app.windows.firstMatch.frame
        let day = app.buttons["1D"]
        XCTAssertTrue(day.waitForExistence(timeout: 5))
        XCTAssertLessThanOrEqual(day.frame.maxY, screen.maxY, "the timeframe row is whole at rest")
        XCTAssertGreaterThan(day.frame.minY, screen.midY, "and sits under the chart")
        let log = app.descendants(matching: .any)["chart.scale.log"]
        XCTAssertTrue(log.exists)
        XCTAssertGreaterThanOrEqual(log.frame.minY, screen.maxY - 1, "no study chip shows at rest: \(log.frame) in \(screen)")
        shot("chart-act-rest")

        app.swipeUp(velocity: .slow)
        XCTAssertLessThan(log.frame.maxY, screen.maxY, "one scroll brings the chips up, whole")
        XCTAssertTrue(log.isHittable)
        shot("chart-act-chips")
    }

    /// Was `testSwitchOffNothingOfTheWalletShows`. One app (2026-12-08): with `-wallet NO`
    /// (now ignored) the chart is the same chart: Ask in the bar, Share at the foot. The
    /// stand-in wallet of a plain simulator launch is signed out and holds nothing, so no
    /// "You hold" row shows.
    func testAPlainLaunchHasAskInTheBarAndShareAtTheFoot() {
        openChart(["-wallet", "NO", "-chartScroll", "bottom"])
        XCTAssertTrue(app.descendants(matching: .any)["ask-button"].waitForExistence(timeout: 5), "Ask is in the chart's bar")
        XCTAssertFalse(app.buttons["Share"].exists, "Share has left the bar")
        XCTAssertTrue(app.descendants(matching: .any)["chart.share"].exists, "and waits at the foot of the page")
        XCTAssertFalse(app.descendants(matching: .any)["chart.holding"].exists)
    }

    /// With the switch on and ETH in the (sample) wallet: Ask is in the bar, the market's symbol
    /// is still there whole, and one row under the chart says what is held and leads to the
    /// Wallet tab. Since Chat (PR 8) the bar holds four icons, so on an 18 Pro the name
    /// ("Ethereum") gives way and the symbol stays (`ViewThatFits` in `ChartScreen`); with
    /// three icons the name fitted. Whether the bar goes back to three is Nate's call.
    func testAHoldingShowsUnderTheChartAndLeadsToTheWallet() {
        openChart(walletOn + ["-chartScroll", "bottom"])
        XCTAssertTrue(app.descendants(matching: .any)["ask-button"].waitForExistence(timeout: 5), "Ask is in the chart's bar")
        XCTAssertTrue(app.navigationBars.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'ETH'")).firstMatch.exists,
                      "the market's symbol keeps its place in the bar, whole")
        XCTAssertFalse(app.navigationBars.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '\u{2026}'")).firstMatch.exists,
                       "and nothing in the bar is cut short")
        XCTAssertFalse(app.buttons["Share"].exists, "Share has left the bar")
        XCTAssertTrue(app.descendants(matching: .any)["chart.share"].exists, "and waits at the foot of the page")

        let holding = app.descendants(matching: .any)["chart.holding"]
        XCTAssertTrue(holding.waitForExistence(timeout: 10), "the sample wallet holds ETH")
        XCTAssertTrue(holding.label.hasPrefix("You hold"), holding.label)
        XCTAssertTrue(holding.label.hasSuffix("ETH"), holding.label)
        shot("chart-act-holding")

        holding.tap()
        XCTAssertTrue(app.descendants(matching: .any)["wallet-tab-address"].waitForExistence(timeout: 8), "the row leads to the Wallet tab")
        shot("chart-act-wallet")
    }

    /// Ask opens from the chart's own bar: the prompt, with its field. Nothing is typed or run here.
    func testAskOpensFromTheChartsBar() {
        openChart(walletOn)
        let ask = app.buttons["ask-button"]
        XCTAssertTrue(ask.waitForExistence(timeout: 5))
        ask.tap()
        XCTAssertTrue(app.descendants(matching: .any)["ask.field"].waitForExistence(timeout: 5), "the prompt opens over the chart")
        shot("chart-act-ask")
    }

    /// A market the wallet does not hold has no row (and no empty one).
    func testAMarketNotHeldHasNoRow() {
        app.launchForTest(["-chart", "SOL", "-chartScroll", "bottom"] + walletOn)
        XCTAssertTrue(app.descendants(matching: .any)["candle-chart"].waitForExistence(timeout: 25))
        sleep(4)
        XCTAssertTrue(app.descendants(matching: .any)["ask-button"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["chart.holding"].exists)
    }
}
