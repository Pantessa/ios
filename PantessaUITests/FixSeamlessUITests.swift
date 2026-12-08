import XCTest

/// Squad ios-seamless, round 2, lane fix: what the security fixes look like in the running
/// app. Every launch runs on the stand-in wallet (`-walletPreview`), the trade sheet is the
/// demo ("Demo, nothing is sent"), a question is answered from a fixture, and the lookup
/// is pointed at a closed local port. Nothing is signed and nothing leaves the simulator.
final class FixSeamlessUITests: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() { continueAfterFailure = false }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// Security L3. A trade is on its review and the person follows a pair link (a QR
    /// code, a link in a message). The screen under the sheet does not move: closing the
    /// sheet lands on the chart it was opened from, not on Links with somebody's code.
    /// The code in the link is made up; nothing pairs without a press on "Pair".
    func testAPairLinkDoesNotMoveTheScreenUnderATradeSheet() throws {
        app.launchForTest(["-chart", "ETH", "-walletPreview", "ready", "-tradeDemo", "review"])
        XCTAssertTrue(app.staticTexts["trade.demoBand"].waitForExistence(timeout: 20))

        XCUIDevice.shared.system.open(try XCTUnwrap(URL(string: "pantessa://pair?code=ABCD2345")))
        let allow = springboard.buttons["Open"]
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))

        // The review is still up, and no second sheet rose over it.
        sleep(2)
        XCTAssertTrue(app.staticTexts["trade.demoBand"].exists, "the trade sheet is still up")
        XCTAssertFalse(app.buttons["pair-confirm"].exists, "no pair screen over a trade")

        // Close the sheet: the person is where they were.
        let close = app.buttons["trade.close"]
        XCTAssertTrue(close.isEnabled)
        close.tap()
        XCTAssertTrue(app.staticTexts["trade.demoBand"].waitForNonExistence(timeout: 5))
        sleep(1)
        XCTAssertFalse(app.navigationBars["Links"].exists, "Links did not slide in under the sheet")
        XCTAssertFalse(app.buttons["shell-back"].exists, "no page is over the app")
        XCTAssertFalse(app.buttons["pair-confirm"].exists, "no pair screen was waiting under the sheet")
        XCTAssertTrue(app.buttons["chart.trade"].exists || app.navigationBars.buttons.firstMatch.exists, "still on the chart")
    }

    /// Security L10. `TalkBoot.m` is gone; `-talk` still shows the Talk screen alone, once,
    /// answering from a fixture.
    func testTheTalkHarnessComesUpWithoutTheObjectiveCHook() {
        app.launchForTest(["-walletPreview", "ready", "-talkDelay", "0.3", "-talk", "What does Lido do with my ETH?", "-talkFixture", "reply"])
        XCTAssertTrue(app.staticTexts["talk.asked"].waitForExistence(timeout: 15))
        XCTAssertTrue(element("talk.answer").waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts.matching(identifier: "talk.asked").count, 1, "one harness, not two")
        XCTAssertTrue(element("talk-probe-sent").label.contains("\"message\":\"What does Lido do with my ETH?\""))
    }

    /// Security L1, the other side of it: a Return that waits still does its job when the
    /// person stays on the bar. The lookup is pointed at a closed local port, so it fails
    /// at once; the word then becomes the question, and the fixture answers it.
    func testAWaitingReturnStillAsksWhenThePersonStays() {
        app.launchForTest(["-walletPreview", "ready", "-talkFixture", "reply", "-talkDelay", "0.3", "-apiBase", "http://127.0.0.1:9"])
        let bar = app.searchFields.firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 20))
        bar.tap()
        bar.typeText("zzzzqq\n")
        let answered = element("talk-screen")
        let prompt = app.textFields["ask.field"]
        XCTAssertTrue(answered.waitForExistence(timeout: 10) || prompt.exists || app.textViews["ask.field"].exists,
                      "the word was asked once the lookup had failed")
    }

    /// Security L7, in the running app: a recovery phrase inside a longer sentence, typed
    /// under an answer, is not sent. (The words are the standard list's own test words.)
    func testAPhraseInsideAFollowUpIsNotSent() {
        app.launchForTest(["-walletPreview", "ready", "-talkDelay", "0.3", "-talk", "What does Lido do with my ETH?", "-talkFixture", "reply"])
        XCTAssertTrue(element("talk.answer").waitForExistence(timeout: 15))
        let field = element("talk.field")
        field.tap()
        field.typeText("my seed is legal winner thank year wave sausage worth useful legal winner thank yellow")
        app.buttons["talk.send"].tap()
        let notice = app.staticTexts["talk.notice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        XCTAssertTrue(notice.label.contains("recovery phrase"))
        XCTAssertEqual(app.staticTexts.matching(identifier: "talk.asked").count, 1, "no second question was asked")
        XCTAssertFalse(element("talk-probe-sent").label.contains("sausage"))
    }
}
