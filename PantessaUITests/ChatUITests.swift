import XCTest

/// Asset chat (2026-12-07): the icon in the chart's bar opens the market's room, a signed-out
/// person reads it and is offered the login, and a connected one gets a field whose Send is
/// live only with words in it. The rooms are the demo ones (`-chatDemo`): nothing is sent.
/// Needs the live site for the chart behind the sheet.
final class ChatUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws { continueAfterFailure = false }

    private func openChat() {
        let icon = app.buttons["chart.chat"]
        XCTAssertTrue(icon.waitForExistence(timeout: 20), "the chart's bar has the chat icon")
        icon.tap()
    }

    func testSignedOutReadsAndIsOfferedTheLogin() {
        app.launchForTest(["-chart", "ETH", "-chatDemo", "sample", "-resetAccount", "YES"])
        openChat()
        XCTAssertTrue(app.staticTexts["Funding flipped positive an hour ago."].waitForExistence(timeout: 5), "the room's messages show")
        XCTAssertTrue(app.buttons["chat.login"].exists, "a signed-out person is offered the login")
        XCTAssertFalse(app.textFields["chat.field"].exists)
        XCTAssertFalse(app.textViews["chat.field"].exists)
        app.buttons["chat.close"].tap()
        XCTAssertFalse(app.buttons["chat.login"].waitForExistence(timeout: 2), "the sheet closes")
    }

    func testAConnectedAccountGetsAFieldAndSendWakesWithWords() {
        app.launchForTest(["-chart", "ETH", "-chatDemo", "writer"])
        openChat()
        let field = app.descendants(matching: .any)["chat.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        let send = app.buttons["chat.send"]
        XCTAssertFalse(send.isEnabled, "nothing typed: nothing to send")
        field.tap()
        field.typeText("gm")
        XCTAssertTrue(send.isEnabled)
        XCTAssertFalse(app.buttons["chat.login"].exists)
    }

    /// The whole wire against a local server: pair, write one line, see it in the room, take it
    /// down. Skipped unless the run names a server and a fresh pair code from its /app/pair:
    ///
    ///   TEST_RUNNER_CHAT_BASE=http://localhost:3480 TEST_RUNNER_CHAT_PAIR_CODE=ABCD-2345 \
    ///   xcodebuild ... test -only-testing:PantessaUITests/ChatUITests/testWriteAndRemoveAgainstALocalServer
    func testWriteAndRemoveAgainstALocalServer() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let base = environment["CHAT_BASE"], !base.isEmpty, let code = environment["CHAT_PAIR_CODE"], !code.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_CHAT_BASE and TEST_RUNNER_CHAT_PAIR_CODE to write in a local server's room.")
        }
        // Pairing on launch lands on Links; the chart is a second launch, still connected.
        app.launchForTest(["-apiBase", base, "-resetAccount", "YES", "-pairCode", code])
        // Re-pinned (squad ios-seamless): the account is the menu's head, `menu-account`.
        XCTAssertTrue(app.navigationBars["Links"].waitForExistence(timeout: 20))
        app.terminate()
        app.launchForTest(["-apiBase", base, "-menu", "YES"])
        let connected = expectation(for: NSPredicate(format: "exists == true"), evaluatedWith: app.buttons["menu-account"])
        wait(for: [connected], timeout: 20)
        XCTAssertNotEqual(app.buttons["menu-account"].value as? String, "Not logged in")
        app.terminate()
        app.launchForTest(["-apiBase", base, "-chart", "ETH"])
        openChat()
        let field = app.descendants(matching: .any)["chat.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 20), "paired: the field replaces the login")
        let line = "ui test \(Int(Date().timeIntervalSince1970))"
        field.tap()
        field.typeText(line + "\n")   // Return sends
        let sent = app.staticTexts[line]
        XCTAssertTrue(sent.waitForExistence(timeout: 10), "the message is in the room")
        sleep(5)   // two reads of the site's list later it is still there, once
        XCTAssertEqual(app.staticTexts.matching(identifier: line).count, 1)
        if let folder = environment["SHOTS_DIR"], !folder.isEmpty {
            try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent("ios-chat-sent.png"))
        }
        sent.press(forDuration: 1.0)
        let remove = app.buttons["Remove"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5), "the author's own message offers Remove")
        remove.tap()
        sleep(5)
        XCTAssertFalse(app.staticTexts[line].exists, "taken down, and the site's list agrees")
    }

    func testAnEmptyRoomSaysSo() {
        app.launchForTest(["-chart", "ETH", "-chatDemo", "empty"])
        openChat()
        XCTAssertTrue(app.staticTexts["Nobody has said anything yet"].waitForExistence(timeout: 5))
    }
}
