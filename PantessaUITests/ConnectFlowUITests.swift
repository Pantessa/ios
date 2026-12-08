import XCTest

/// Drives the connect flows against a local server. Skipped unless the run
/// names one:
///
///   TEST_RUNNER_CONNECT_BASE=http://localhost:3480 \
///   TEST_RUNNER_PAIR_CODE=ABCD-2345 \
///   TEST_RUNNER_SHOTS_DIR=/some/folder \
///   xcodebuild ... test -only-testing:PantessaUITests/ConnectFlowUITests
///
/// `PAIR_CODE` is a fresh code from the server's /app/pair. `SHOTS_DIR` is
/// where screenshots are written (the simulator shares the Mac's disk).
final class ConnectFlowUITests: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private var base = ""

    override func setUpWithError() throws {
        continueAfterFailure = false
        let environment = ProcessInfo.processInfo.environment
        guard let base = environment["CONNECT_BASE"], !base.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_CONNECT_BASE to a local server to run the connect flows.")
        }
        self.base = base
    }

    private func launch(_ extra: [String] = [], reset: Bool = true) {
        app.launchForTest(["-apiBase", base, "-tab", "links"] + (reset ? ["-resetAccount", "YES"] : []) + extra)
        // A leftover "Open in Pantessa?" prompt from `simctl openurl` would cover the app.
        let stale = springboard.buttons["Cancel"]
        if stale.waitForExistence(timeout: 1) { stale.tap() }
    }

    private func shot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let folder = ProcessInfo.processInfo.environment["SHOTS_DIR"], !folder.isEmpty {
            try? screenshot.pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent("ios-\(name).png"))
        }
    }

    private func openSheet() {
        let door = app.buttons["links-door"]
        XCTAssertTrue(door.waitForExistence(timeout: 10), "signed out shows the door")
        door.tap()
        XCTAssertTrue(app.buttons["connect-email"].waitForExistence(timeout: 5))
    }

    /// The account screen is behind the menu's head (squad ios-seamless, 2026-12-08): the
    /// "Account" button on Links is gone. Leave the Links page, open the menu, press the head.
    private func openAccount() {
        if app.buttons["shell-back"].waitForExistence(timeout: 5) { app.buttons["shell-back"].tap() }
        XCTAssertTrue(app.buttons["menu-button"].waitForExistence(timeout: 10))
        app.buttons["menu-button"].tap()
        XCTAssertTrue(app.buttons["menu-account"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["menu-account"].value as? String, "Connected")
        app.buttons["menu-account"].tap()
    }

    /// Why the two web sign-in sheet tests cannot run (squad ios-seamless, 2026-12-08): with
    /// the wallet in every build, `connect-email` opens the in-app email field of the wallet's
    /// own sign-in, not the web sign-in sheet. The web sheet (`WebSignIn`, reached at
    /// `AccountFlow.swift` only when no wallet is injected) has no door in the app while
    /// `RootView` injects the wallet. Whether it should keep one is a question for Nate
    /// (`qa.md`). Not rewritten: that would be a product change.
    private static let noWebSheetDoor = "The web sign-in sheet has no door in the app since one-app (2026-12-08): connect-email opens the wallet's in-app email sign-in. Product question for Nate in qa.md."

    /// The system asks once whether Pantessa may use the site to sign in.
    private func allowSignInSheet() {
        let allow = springboard.buttons["Continue"]
        if allow.waitForExistence(timeout: 8) { allow.tap() }
    }

    func testSignInThroughTheSheet() throws {
        throw XCTSkip(Self.noWebSheetDoor)
        launch()
        openSheet()
        app.buttons["connect-email"].tap()
        allowSignInSheet()

        let connect = app.webViews.links["Connect this iPhone"].firstMatch
        let button = app.webViews.buttons["Connect this iPhone"].firstMatch
        let found = connect.waitForExistence(timeout: 15) || button.waitForExistence(timeout: 5)
        shot("sign-in-sheet-page")
        try XCTSkipUnless(found, "the server's /app/connect page did not offer \"Connect this iPhone\" (signed out there, or the page is not built yet)")
        (connect.exists ? connect : button).tap()

        XCTAssertTrue(app.staticTexts["Connected"].waitForExistence(timeout: 15), "the code was swapped for a token")
        shot("connected-signed-in")
    }

    func testClosingTheSignInSheetIsNotAnError() throws {
        throw XCTSkip(Self.noWebSheetDoor)
        launch()
        openSheet()
        app.buttons["connect-email"].tap()
        allowSignInSheet()
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 15), "the sign-in page is open")
        shot("sign-in-sheet-open")
        // The sheet's own close button, top left.
        let close = app.buttons["Close"].firstMatch
        if close.exists {
            close.tap()
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.095, dy: 0.125)).tap()
        }

        let signIn = app.buttons["connect-email"]
        XCTAssertTrue(signIn.waitForExistence(timeout: 10))
        let ready = NSPredicate(format: "isEnabled == true")
        expectation(for: ready, evaluatedWith: signIn)
        waitForExpectations(timeout: 10)
        XCTAssertEqual(signIn.label, "Continue with email", "back to the start")
        XCTAssertFalse(app.descendants(matching: .any)["connect-problem"].exists, "no error for closing the sheet")
        shot("sign-in-cancelled")
    }

    func testTypeAWrongCodeThenTheRightOneThenSignOut() throws {
        let code = try XCTUnwrap(ProcessInfo.processInfo.environment["PAIR_CODE"], "set TEST_RUNNER_PAIR_CODE")
        launch()
        openSheet()
        app.buttons["connect-pair"].tap()

        let field = app.textFields["pair-code"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("zzzz2222")
        let problem = app.staticTexts["That code did not work. Codes last five minutes. Get a new one on your computer."]
        XCTAssertTrue(problem.waitForExistence(timeout: 15), "eight characters send themselves, and a wrong code says so")
        XCTAssertEqual(field.value as? String, "ZZZZ-2222")
        shot("pair-wrong-code")

        // Fix it in place: the error goes as soon as the code changes.
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 9))
        XCTAssertFalse(problem.exists)
        field.typeText(code.lowercased())

        XCTAssertTrue(app.staticTexts["Connected"].waitForExistence(timeout: 15))
        shot("connected-paired")

        // The sheet closes by itself a beat after connecting.
        sleep(3)
        shot("links-connected")
        XCTAssertFalse(app.staticTexts["Pantessa sent something this version of the app cannot read."].exists)

        openAccount()
        XCTAssertTrue(app.buttons["sign-out"].waitForExistence(timeout: 5))
        app.buttons["sign-out"].tap()
        sleep(1)
        shot("sign-out-confirm")
        app.buttons.matching(identifier: "Sign out").allElementsBoundByIndex.last?.tap()
        XCTAssertTrue(app.buttons["menu-button"].waitForExistence(timeout: 10), "signed out, the sheet closed")
        app.buttons["menu-button"].tap()
        XCTAssertEqual(app.buttons["menu-account"].value as? String, "Not logged in")
        XCTAssertFalse(app.descendants(matching: .any)["account-notice"].exists, "signing out yourself needs no notice")

        // The site forgot the phone too: a relaunch stays signed out.
        launch(reset: false)
        XCTAssertTrue(app.buttons["links-door"].waitForExistence(timeout: 10))
    }

    /// Anyone can send a `pantessa://pair` link, so opening one only fills the
    /// code in. Nothing is sent until the person presses "Pair".
    func testAPairLinkWaitsForThePersonToPressPair() throws {
        let code = try XCTUnwrap(ProcessInfo.processInfo.environment["PAIR_CODE"], "set TEST_RUNNER_PAIR_CODE")
        launch(["-tab", "markets"])
        XCUIDevice.shared.system.open(try XCTUnwrap(URL(string: "pantessa://pair?code=\(code)")))
        let allow = springboard.buttons["Open"]
        if allow.waitForExistence(timeout: 3) { allow.tap() }

        let confirm = app.buttons["pair-confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10), "the pair screen opens with the code and a Pair button")
        let shown = app.textFields["pair-code"].value as? String
        XCTAssertEqual(shown?.replacingOccurrences(of: "-", with: ""), code.replacingOccurrences(of: "-", with: "").uppercased())
        sleep(4)
        XCTAssertFalse(app.staticTexts["Connected"].exists, "the link did not pair by itself")
        XCTAssertTrue(confirm.exists)
        shot("pair-from-link-waiting")

        confirm.tap()
        XCTAssertTrue(app.staticTexts["Connected"].waitForExistence(timeout: 15))

        // Leave the server tidy: sign out, which removes this phone there.
        // The sheet closed by itself; the account screen is behind the menu's head.
        openAccount()
        XCTAssertTrue(app.staticTexts["Paired with your computer"].waitForExistence(timeout: 5))
        app.buttons["sign-out"].tap()
        app.buttons.matching(identifier: "Sign out").allElementsBoundByIndex.last?.tap()
        XCTAssertTrue(app.buttons["menu-button"].waitForExistence(timeout: 15))
    }
}
