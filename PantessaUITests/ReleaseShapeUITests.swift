import XCTest

/// Lane qa (2026-11-30): what a Release build shows, with no launch arguments (a
/// Release build ignores them anyway). Skipped unless the run asks for it:
///
///   TEST_RUNNER_RELEASE_CHECK=1 xcodebuild -configuration Release ... test \
///     -only-testing:PantessaUITests/ReleaseShapeUITests
///
/// First run → "I already have an account" → THE account flow with the read-only
/// promise; then Markets → ETH → the hand-off, and no in-app trade button.
final class ReleaseShapeUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard ProcessInfo.processInfo.environment["RELEASE_CHECK"] == "1" else {
            throw XCTSkip("Set TEST_RUNNER_RELEASE_CHECK=1 and build Release to run this.")
        }
    }

    private func button(_ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let folder = ProcessInfo.processInfo.environment["SHOTS_DIR"], !folder.isEmpty {
            try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent("qa-release-\(name).png"))
        }
    }

    func testReleaseShowsTheReadOnlyFlowAndTheHandOff() {
        app.launch()
        let have = button("I already have an account")
        if have.waitForExistence(timeout: 15) {
            have.tap()
            XCTAssertTrue(app.staticTexts["account-flow-heading"].waitForExistence(timeout: 10))
            XCTAssertTrue(button("Continue with Apple").exists)
            XCTAssertTrue(app.staticTexts["This iPhone can read your account. It cannot trade or move money."].exists)
            shot("flow")
            let notNow = button("Not now")
            if notNow.exists { notNow.tap() } else { button("Skip").tap() }
        }
        let eth = app.descendants(matching: .any).matching(identifier: "market-ETH").firstMatch
        XCTAssertTrue(eth.waitForExistence(timeout: 20))
        eth.tap()
        let handOff = app.links["Trade ETH on pantessa.com"].exists ? app.links["Trade ETH on pantessa.com"] : app.buttons["Trade ETH on pantessa.com"]
        let found = app.links["Trade ETH on pantessa.com"].waitForExistence(timeout: 15) || app.buttons["Trade ETH on pantessa.com"].waitForExistence(timeout: 2)
        XCTAssertTrue(found, "the hand-off")
        _ = handOff
        app.swipeUp()
        shot("chart")
        XCTAssertFalse(app.buttons["chart.trade"].exists, "no in-app trade in Release")

        // Squad ios-chart round 2: the chart screen hides the tab bar (the chart gets the room).
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.tabBars.buttons["About"].waitForExistence(timeout: 10))
        app.tabBars.buttons["About"].tap()
        XCTAssertTrue(app.buttons["about-account"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Wallet (in development)"].exists, "no debug switch in Release")
        app.buttons["about-account"].tap()
        XCTAssertTrue(app.staticTexts["This iPhone can read your account. It cannot trade or move money."].waitForExistence(timeout: 10))
    }
}
