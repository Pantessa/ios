import XCTest

/// Lane wallet-core (2026-11-30): the wallet diagnostics screen. With the switch off it
/// starts nothing; with `-wallet YES` an obviously bad address is refused locally with a
/// readable error. It never types a real email or code and never presses Apple or Google.
/// Optional: TEST_RUNNER_SHOTS_DIR=/folder writes screenshots.
final class WalletSpikeUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testSwitchedOffStartsNothing() {
        app.launchForTest(["-walletSpike", "YES", "-wallet", "NO", "-features.wallet", "NO"])
        XCTAssertTrue(app.staticTexts["wallet.off"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["SDK starts this launch  0"].exists)
        XCTAssertFalse(app.textFields["wallet.email"].exists)
        shot("wallet-core-diagnostics-off")
    }

    func testBadEmailIsRefusedWithReadableError() {
        app.launchForTest(["-walletSpike", "YES", "-wallet", "YES"])
        let field = app.textFields["wallet.email"]
        XCTAssertTrue(field.waitForExistence(timeout: 20), "SDK started and the sign-in step is shown")
        shot("wallet-core-diagnostics-on")

        field.tap()
        field.typeText("not-an-email")
        app.buttons["wallet.send"].tap()

        XCTAssertTrue(app.staticTexts["wallet.rawError"].waitForExistence(timeout: 15), "a failure is shown")
        XCTAssertTrue(app.staticTexts["That does not look like an email address."].exists)
        shot("wallet-core-diagnostics-bad-email")
    }

    private func shot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let folder = ProcessInfo.processInfo.environment["SHOTS_DIR"], !folder.isEmpty {
            try? screenshot.pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
        }
    }
}
