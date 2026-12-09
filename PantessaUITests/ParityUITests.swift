import XCTest

/// Lane parity: live search beyond the bundled list, and the trade hand-off.
/// Drives the real app against the live site (needs a network connection).
/// Set PARITY_SHOTS to a folder to save the screens it reaches.
final class ParityUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() { continueAfterFailure = false }

    private func shot(_ name: String) {
        let image = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["PARITY_SHOTS"], !dir.isEmpty {
            try? image.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("parity-\(name).png"))
        }
    }

    private func search(_ text: String) {
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20))
        field.tap()
        field.typeText(text)
    }

    func testSearchFindsASymbolOutsideTheBundledList() {
        app.launchForTest()
        search("SKY")
        let row = app.descendants(matching: .any).matching(identifier: "market-SKY").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "the site charts SKY, so search shows it")
        sleep(2)
        shot("search-sky")
        row.tap()
        XCTAssertTrue(app.navigationBars["SKY"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "candle-chart").firstMatch.waitForExistence(timeout: 20))
        // 2026-12-08: the button stays in the app (`IntentSheet`); it was a link to the site.
        let trade = app.buttons["chart.intent"]
        for _ in 0..<4 where !trade.isHittable { app.swipeUp() }
        XCTAssertTrue(trade.exists)
        XCTAssertEqual(trade.label, "Trade SKY")
        XCTAssertFalse(app.links["Trade SKY on pantessa.com"].exists)
        sleep(1)
        shot("handoff-sky")
    }

    func testAnUnknownSymbolSaysSo() {
        app.launchForTest()
        search("XYZQ")
        XCTAssertTrue(app.staticTexts["Pantessa does not chart XYZQ."].waitForExistence(timeout: 20))
        shot("search-unknown")
    }

    func testTheChartListsCalledItRecords() {
        app.launchForTest(["-chart", "ETH"])
        let label = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH '@dcinvestor' AND label CONTAINS 'Record'")).firstMatch
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "candle-chart").firstMatch.waitForExistence(timeout: 20))
        for _ in 0..<5 where !(label.exists && label.isHittable) { app.swipeUp() }
        XCTAssertTrue(label.waitForExistence(timeout: 10), "ETH has a plotted record for dcinvestor")
        shot("chart-called-eth")
        label.tap()
        XCTAssertTrue(app.staticTexts["@dcinvestor on ETH"].waitForExistence(timeout: 20), "the record opens from the chart")
    }
}
