import XCTest

/// Lane engine (squad ios-chart): the chart's gestures against the page's scroll, driven by
/// XCUITest. Frame timing lands in the app's tmp/chart-fps.log (`-chartFPS YES`).
final class ChartEngineUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws { continueAfterFailure = false }

    private func chart() -> XCUIElement {
        let chart = app.descendants(matching: .any)["candle-chart"]
        XCTAssertTrue(chart.waitForExistence(timeout: 20))
        // Candles arrive from the live site; give them a moment to draw.
        sleep(2)
        return chart
    }

    /// Sideways drags pan the chart and leave the page where it was; a vertical drag scrolls the page.
    func testSidewaysPansTheChartVerticalScrollsThePage() {
        app.launchForTest(["-chart", "ETH", "-chartFPS", "YES"])
        let chart = chart()
        let y0 = chart.frame.minY
        chart.swipeRight(velocity: .fast)
        sleep(2)
        chart.swipeLeft(velocity: .slow)
        sleep(1)
        XCTAssertEqual(chart.frame.minY, y0, accuracy: 2, "a sideways drag must not scroll the page")
        chart.pinch(withScale: 2.5, velocity: 2)
        sleep(1)
        chart.pinch(withScale: 0.3, velocity: -2)
        sleep(1)
        XCTAssertEqual(chart.frame.minY, y0, accuracy: 2, "a pinch must not scroll the page")
        // Press, hold, drag across candles: the readout follows, then lets go.
        let start = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        let end = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.3))
        start.press(forDuration: 0.6, thenDragTo: end, withVelocity: 120, thenHoldForDuration: 0.5)
        XCTAssertEqual(chart.frame.minY, y0, accuracy: 2, "the crosshair must hold the page still")
        chart.doubleTap()
        sleep(1)
        chart.swipeUp(velocity: .slow)
        sleep(1)
        XCTAssertLessThan(chart.frame.minY, y0 - 20, "a vertical drag on the chart scrolls the page")
    }

    // MARK: engine2

    private func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    /// A press on a level's flag, then down: the level moves (its tag shows the new price), and
    /// neither the page scrolls nor the chart pans. Holds mid-drag for a screenshot.
    func testDraggingALevelTagMovesTheLevelOnly() {
        app.launchForTest(["-levelsDemo", "YES", "-levelsSymbol", "ETH", "-levelsTF", "1h", "-levelsNearLast", "YES"])
        let flag = any("level-flag-0")
        XCTAssertTrue(flag.waitForExistence(timeout: 20))
        sleep(1)
        let chart = any("candle-chart")
        let y0 = chart.frame.minY
        let before = flag.value as? String
        let start = flag.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.4, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 70)),
                    withVelocity: 80, thenHoldForDuration: 3)
        sleep(1)
        let after = any("level-flag-0").value as? String
        XCTAssertNotNil(before)
        XCTAssertNotEqual(before, after, "the drag moved the level")
        XCTAssertEqual(chart.frame.minY, y0, accuracy: 2, "a drag on a level's tag must not scroll the page")
        // The ordinary gestures still work beside it.
        chart.swipeLeft(velocity: .slow)
        XCTAssertEqual(chart.frame.minY, y0, accuracy: 2, "a sideways drag must not scroll the page")
    }

    /// Lane finish: a level's target is its tag on the price axis, pinned to the plot's right edge
    /// in points. After a pan back in time, a tap on the tag still opens the level's card.
    func testAfterAPanTheLevelTagStillOpensItsCard() {
        app.launchForTest(["-levelsDemo", "YES", "-levelsSymbol", "ETH", "-levelsTF", "1h", "-levelsNearLast", "YES"])
        let flag = any("level-flag-0")
        XCTAssertTrue(flag.waitForExistence(timeout: 20))
        sleep(1)
        let chart = any("candle-chart")
        let x0 = flag.frame.midX
        chart.swipeRight(velocity: .slow)
        sleep(2)
        let tag = any("level-flag-0")
        XCTAssertTrue(tag.exists, "the level is still on the plot after the pan")
        XCTAssertEqual(tag.frame.midX, x0, accuracy: 1, "the target did not move sideways with the candles")
        tag.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(any("levels.card.price").waitForExistence(timeout: 5), "the tap on the tag opened the level's card")
    }

    /// Two fingers tap: a measure starts there; a press-and-drag then sets its second point.
    func testTwoFingerTapStartsAMeasureThatFollowsTheCrosshair() {
        app.launchForTest(["-levelsDemo", "YES", "-levelsSymbol", "ETH", "-levelsTF", "1h"])
        let chart = any("candle-chart")
        XCTAssertTrue(chart.waitForExistence(timeout: 20))
        sleep(2)
        chart.twoFingerTap()
        let readout = any("levels.measure.readout")
        XCTAssertTrue(readout.waitForExistence(timeout: 3), "a two-finger tap starts a measure")
        sleep(1)   // the readout above the chart moves it down; measure the page from here
        let y0 = chart.frame.minY
        XCTAssertTrue(readout.label.hasPrefix("From"), readout.label)
        let a = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.6))
        let b = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.3))
        a.press(forDuration: 0.5, thenDragTo: b, withVelocity: 100, thenHoldForDuration: 2)
        sleep(1)
        XCTAssertTrue(readout.label.contains("candles"), "the second point followed the crosshair: \(readout.label)")
        XCTAssertEqual(chart.frame.minY, y0, accuracy: 2)
    }
}
