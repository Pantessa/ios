import XCTest

/// Lane qa (squad ios-chart round 3): the accessibility wiring of the assembled chart screen,
/// asserted through XCUITest (labels, values, adjustable). Needs the live site.
final class ChartAccessibilityUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws { continueAfterFailure = false }

    func testTheChartSpeaksItsSummaryAsOneElement() {
        app.launchForTest(["-chart", "ETH", "-chart.timeframe", "1d", "-studies", "ma20", "-levels", "none"])
        let chart = app.descendants(matching: .any)["candle-chart"]
        XCTAssertTrue(chart.waitForExistence(timeout: 20))
        // The spoken summary names the market (the engine's ChartSpeech.summary).
        XCTAssertTrue(chart.label.contains("ETH"), "summary: \(chart.label)")
        // Adjustable: XCUITest cannot send VoiceOver's swipe; the action is unit-level
        // (ChartSpeech) and listed in the by-hand list. Here: it is one element, not a pile of candles.
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "candle-chart").count, 1)
    }

    func testEveryChipIsAToggleWithAState() {
        app.launchForTest(["-chart", "ETH", "-chart.timeframe", "1d", "-chartCalls", "dcinvestor",
                           "-studies", "ma20", "-levels", "none"])
        XCTAssertTrue(app.descendants(matching: .any)["candle-chart"].waitForExistence(timeout: 20))

        // Studies: value On/Off (switches report 1/0).
        let ma20 = app.descendants(matching: .any).matching(NSPredicate(format: "label == '20-candle moving average'")).firstMatch
        XCTAssertTrue(ma20.waitForExistence(timeout: 5)); do {
            XCTAssertTrue(["On", "1"].contains(ma20.value as? String ?? ""), "MA 20 on: \(String(describing: ma20.value))")
        }

        // The LOG chip.
        let log = app.descendants(matching: .any)["chart.scale.log"]
        XCTAssertTrue(log.waitForExistence(timeout: 5))
        XCTAssertTrue(["On", "Off", "0", "1"].contains(log.value as? String ?? ""), "LOG has a state: \(String(describing: log.value))")

        // A calls account chip: a toggle whose state is its value, not a word in its label.
        let chip = app.descendants(matching: .any).matching(identifier: "calls.chip.dcinvestor").firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 25), "dcinvestor has a chip on ETH")
        XCTAssertTrue(["On", "1"].contains(chip.value as? String ?? ""), "pinned: \(String(describing: chip.value))")
        XCTAssertFalse(chip.label.contains("pinned"))
        XCTAssertFalse(chip.label.contains("98"), "the accounts route's count is never spoken as the tally")
        // Lane finish: the people button is a toggle whose state is its value.
        let pins = app.descendants(matching: .any).matching(identifier: "calls.pins").firstMatch
        XCTAssertTrue(pins.waitForExistence(timeout: 5))
        XCTAssertTrue(["On", "1"].contains(pins.value as? String ?? ""), "pins shown: \(String(describing: pins.value))")
        XCTAssertEqual(pins.label, "Calls on the chart")
    }

    func testALevelIsReadableAsTextWithoutAChartGesture() {
        app.launchForTest(["-chart", "ETH", "-chart.timeframe", "1d", "-levels", "1650", "-levelsListOpen", "YES",
                           "-chartScroll", "bottom"])
        XCTAssertTrue(app.descendants(matching: .any)["candle-chart"].waitForExistence(timeout: 20))
        // The list under the chart reads the level as text and removes it with a button.
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '1,650'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the level is in the list as text")
    }
}
