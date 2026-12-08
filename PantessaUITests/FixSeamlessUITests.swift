import Foundation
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

    /// The other half of L3: the link is held, not lost. Once the sheet is closed and the
    /// person opens Links themselves, the code from the link is offered there, as a pair
    /// link always was. Nothing pairs: the code is made up and "Pair" is never pressed.
    func testAPairLinkRefusedUnderASheetIsOfferedWhenThePersonOpensLinks() throws {
        app.launchForTest(["-chart", "ETH", "-walletPreview", "ready", "-tradeDemo", "review", "-resetAccount", "YES"])
        XCTAssertTrue(app.staticTexts["trade.demoBand"].waitForExistence(timeout: 20))
        XCUIDevice.shared.system.open(try XCTUnwrap(URL(string: "pantessa://pair?code=ABCD2345")))
        let allow = springboard.buttons["Open"]
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        sleep(2)
        app.buttons["trade.close"].tap()
        XCTAssertTrue(app.staticTexts["trade.demoBand"].waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["pair-confirm"].exists)

        // Back to Markets' list, then Links from the menu, by the person's own taps.
        app.navigationBars.buttons.firstMatch.tap()
        let menu = app.buttons["menu-button"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        let links = element("menu-links")
        XCTAssertTrue(links.waitForExistence(timeout: 5))
        links.tap()
        let confirm = app.buttons["pair-confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10), "the pair screen is offered once the person opens Links")
        let shown = (element("pair-code").value as? String ?? "").replacingOccurrences(of: "-", with: "")
        XCTAssertEqual(shown, "ABCD2345")
        XCTAssertFalse(app.staticTexts["Connected"].exists, "nothing paired by itself")
    }

    /// And the ordinary case is as it was: with no sheet up, a pair link opens Links and
    /// offers the code at once. Nothing pairs: "Pair" is never pressed.
    func testAPairLinkWithNoSheetUpStillOpensLinks() throws {
        app.launchForTest(["-walletPreview", "ready", "-resetAccount", "YES"])
        XCTAssertTrue(app.buttons["menu-button"].waitForExistence(timeout: 20))
        XCUIDevice.shared.system.open(try XCTUnwrap(URL(string: "pantessa://pair?code=ABCD2345")))
        let allow = springboard.buttons["Open"]
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        XCTAssertTrue(app.buttons["pair-confirm"].waitForExistence(timeout: 10), "the pair screen is offered at once")
        let shown = (element("pair-code").value as? String ?? "").replacingOccurrences(of: "-", with: "")
        XCTAssertEqual(shown, "ABCD2345")
        XCTAssertFalse(app.staticTexts["Connected"].exists, "nothing paired by itself")
    }

    /// Security L10. `TalkBoot.m` is gone; `-talk` still shows the Talk screen alone, once,
    /// answering from a fixture. (The one line that shows it is in the root view.)
    func testTheTalkHarnessComesUpWithoutTheObjectiveCHook() {
        app.launchForTest(["-walletPreview", "ready", "-talkDelay", "0.3", "-talk", "What does Lido do with my ETH?", "-talkFixture", "reply"])
        XCTAssertTrue(app.staticTexts["talk.asked"].waitForExistence(timeout: 15))
        XCTAssertTrue(element("talk.answer").waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts.matching(identifier: "talk.asked").count, 1, "one harness, not two")
        XCTAssertTrue(element("talk-probe-sent").label.contains("\"message\":\"What does Lido do with my ETH?\""))
    }

    // MARK: L1, a Return that waited

    private var bar: XCUIElement { app.searchFields.firstMatch }
    private var asked: Bool {
        element("talk-screen").exists || app.textFields["ask.field"].exists || app.textViews["ask.field"].exists
    }

    /// Markets, with the lookup pointed at a listener inside this test that answers "not
    /// now" after `delay` seconds. Then one word the bundled list lacks, and Return while
    /// the bar still says it is asking.
    private func pressReturnOnAnUnknownWord(lookupTakes delay: TimeInterval) throws -> SlowLocalServer {
        let server = try SlowLocalServer(delay: delay)
        app.launchForTest(["-walletPreview", "ready", "-talkFixture", "reply", "-talkDelay", "0.3",
                           "-apiBase", "http://127.0.0.1:\(server.port)"])
        XCTAssertTrue(bar.waitForExistence(timeout: 20))
        bar.tap()
        bar.typeText("zzzzqq\n")
        return server
    }

    /// The person stays on the bar and the answer lands a second later: the press does
    /// what Return meant. The site does not chart the word, so it is asked.
    func testAWaitingReturnStillAsksWhenThePersonStays() throws {
        let server = try pressReturnOnAnUnknownWord(lookupTakes: 1.2)
        defer { server.stop() }
        XCTAssertTrue(element("talk-screen").waitForExistence(timeout: 10), "the word was asked once the lookup had answered")
    }

    /// Security L1. The lookup answers long after the press. Before the fix the word was
    /// then submitted by itself, with nothing pressed at that moment. Now the press is
    /// forgotten: nothing opens, the rows only change, and a second Return asks.
    func testALateAnswerDoesNotFireAnOldReturn() throws {
        let server = try pressReturnOnAnUnknownWord(lookupTakes: 5)
        defer { server.stop() }
        // Well past the lookup's answer (0.4 seconds of pause, then 5).
        for _ in 0..<18 where !asked { usleep(500_000) }
        XCTAssertFalse(asked, "a Return pressed nine seconds ago did not fire")
        XCTAssertEqual(bar.value as? String, "zzzzqq")
        // The person is still here and presses Return now: that one counts.
        bar.tap()
        bar.typeText("\n")
        XCTAssertTrue(element("talk-screen").waitForExistence(timeout: 10))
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

/// A listener on this machine's loopback that reads a request, waits, and answers 503.
/// It stands in for a slow site so a test never needs the network. Loopback only
/// (bound to 127.0.0.1, any free port). Plain sockets: nothing to configure.
final class SlowLocalServer {
    private let socketFD: Int32
    let port: UInt16

    init(delay: TimeInterval) throws {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw XCTSkip("no local listener could be started") }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let named = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) }
        }
        guard bound == 0, named == 0, listen(fd, 16) == 0 else {
            close(fd)
            throw XCTSkip("no local listener could be started")
        }
        socketFD = fd
        port = UInt16(bigEndian: address.sin_port)
        Thread.detachNewThread {
            while true {
                let client = accept(fd, nil, nil)
                guard client >= 0 else { return }
                Thread.detachNewThread {
                    var buffer = [UInt8](repeating: 0, count: 8192)
                    _ = read(client, &buffer, buffer.count)
                    Thread.sleep(forTimeInterval: delay)
                    let answer = Array("HTTP/1.1 503 Service Unavailable\r\nContent-Type: application/json\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{}".utf8)
                    _ = write(client, answer, answer.count)
                    close(client)
                }
            }
        }
    }

    func stop() { close(socketFD) }
}
