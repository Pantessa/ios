import XCTest

/// Walks the stepped first run with real taps: "Get started", "Skip" on the
/// tiles, "Not now" on the account step, and lands on Markets. Then a relaunch
/// shows no onboarding. Signed out, nothing signs in.
final class OnboardingStepsUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
    }

    private func button(_ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    func testSkipThroughTheStepsToMarkets() {
        app.launchArguments = ["-skipLaunch", "YES", "-resetOnboarding", "YES", "-resetAccount", "YES", "-onboarding", "steps"]
        app.launch()

        XCTAssertTrue(app.staticTexts["The live market you can act on."].waitForExistence(timeout: 10))
        let progress = app.otherElements["Progress"]
        if progress.exists { XCTAssertEqual(progress.value as? String, "Step 1 of 4") }
        button("Get started").tap()

        XCTAssertTrue(app.staticTexts["Pick what you follow"].waitForExistence(timeout: 10))
        button("Skip and keep the starter watchlist").tap()

        XCTAssertTrue(app.staticTexts["Create an account or log in"].waitForExistence(timeout: 10))
        // Nothing picked: three steps now, and "Not now" ends the flow.
        if progress.exists { XCTAssertEqual(progress.value as? String, "Step 3 of 3") }
        // Step 3 is THE account flow: Apple, Google, email, then pairing.
        XCTAssertTrue(button("Continue with Apple").exists)
        XCTAssertTrue(button("Continue with Google").exists)
        XCTAssertTrue(button("Continue with email").exists)
        XCTAssertTrue(button("Pair with your computer").exists)
        button("Not now").tap()

        let btc = app.descendants(matching: .any).matching(identifier: "market-BTC").firstMatch
        XCTAssertTrue(btc.waitForExistence(timeout: 20), "Markets with the starter watchlist")

        // A returning person never sees it again.
        app.terminate()
        app.launchArguments = ["-skipLaunch", "YES"]
        app.launch()
        XCTAssertTrue(btc.waitForExistence(timeout: 20))
        XCTAssertFalse(app.staticTexts["The live market you can act on."].exists)
    }
}
