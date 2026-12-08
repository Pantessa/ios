import XCTest

/// Lane screen (squad ios-chart round 2): the assembled chart screen, driven for real. A call's
/// flag is tapped through the engine's own recognizers (`-chartProbes YES` marks where one is),
/// a study is toggled, and a held press on a price opens the price card. One thing at a time
/// owns the space under the chart. Needs the live site.
final class ChartScreenUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws { continueAfterFailure = false }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testTapACallToggleAStudyPressAPrice() {
        app.launchForTest(["-chart", "ETH", "-chart.timeframe", "1d", "-chartCalls", "dcinvestor",
                           "-chartProbes", "YES", "-studies", "ma20,vol", "-levels", "none"])
        let chart = app.descendants(matching: .any)["candle-chart"]
        XCTAssertTrue(chart.waitForExistence(timeout: 20))

        // 1. A call's flag: tap it, and its card (or its stack's list) owns the space under the chart.
        let probe = app.descendants(matching: .any)["probe.call"]
        XCTAssertTrue(probe.waitForExistence(timeout: 25), "dcinvestor's calls are pinned on ETH 1D")
        sleep(1)
        probe.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let closeCall = app.buttons["Close the call"]
        let closeList = app.buttons["Close the list"]
        XCTAssertTrue(closeCall.waitForExistence(timeout: 5) || closeList.waitForExistence(timeout: 2), "the card opens under the chart")
        shot("screen-ui-call")
        XCTAssertFalse(app.buttons["levels.keep"].exists)
        if closeCall.exists { closeCall.tap() } else { closeList.tap() }
        XCTAssertFalse(closeCall.waitForExistence(timeout: 1))

        // 2. A study chip: one tap, no menu.
        // The chip is a toggle (a switch to XCUITest), found by its spoken name.
        let rsi = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Relative strength index, 14'")).firstMatch
        XCTAssertTrue(rsi.waitForExistence(timeout: 5))
        XCTAssertTrue(["Off", "0"].contains(rsi.value as? String ?? ""), "RSI starts off: \(String(describing: rsi.value))")
        rsi.tap()
        XCTAssertTrue(["On", "1"].contains(rsi.value as? String ?? ""), "one tap switches RSI on: \(String(describing: rsi.value))")
        shot("screen-ui-study")
        rsi.tap()

        // 3. A held press on a price: the price card, and nothing else, under the chart.
        // Lane chart (squad ios-act): the study chips are under the fold at rest now, so tapping
        // one scrolled the page and left the chart's top under the bar. Bring the whole chart
        // back before pressing near its top.
        for _ in 0..<3 where !chart.isHittable || chart.frame.minY < app.navigationBars.firstMatch.frame.maxY { app.swipeDown() }
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.12)).press(forDuration: 1.4)
        XCTAssertTrue(app.buttons["levels.keep"].waitForExistence(timeout: 5), "the price card opens")
        XCTAssertFalse(closeCall.exists)
        shot("screen-ui-price")

        // 4. The full-screen chart and back.
        app.buttons["Close"].firstMatch.tap()
        app.buttons["chart.expand"].tap()
        XCTAssertTrue(app.buttons["chart.collapse"].waitForExistence(timeout: 5))
        XCTAssertTrue(chart.waitForExistence(timeout: 5))
        shot("screen-ui-full")
        app.buttons["chart.collapse"].tap()
        XCTAssertTrue(app.buttons["chart.expand"].waitForExistence(timeout: 5))
    }
}
