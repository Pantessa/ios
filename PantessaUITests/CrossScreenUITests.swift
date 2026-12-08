import XCTest

/// Lane qa (squad ios-act, 2026-12-01): the paths that cross two lanes' screens, which no
/// lane could see end to end on its own branch. Ask → a chart, Ask → Receive, a holding →
/// its chart, the chart → a holding, a send made through Ask → the Wallet tab, an ask link
/// → the prompt, and Ask from a chart's bar.
///
/// Only stand-ins are driven (`-walletPreview`, `-walletBalances sample`, `-sendDemo`,
/// `-tradeDemo`: fixtures and `MockSigner`). No real wallet, nothing sent. The charts read
/// the live site for candles and the price.
/// Optional: TEST_RUNNER_SHOTS_DIR=/folder writes a screenshot of each path's last screen.
final class CrossScreenUITests: XCTestCase {
    private let app = XCUIApplication()
    /// `-talkFixture reply`: a sentence that becomes a question is answered from a fixture,
    /// never by the live chat (squad ios-seamless, 2026-12-08).
    private let wallet = ["-walletPreview", "ready", "-demoLinks", "YES", "-walletBalances", "sample", "-askRecents", "none",
                          "-talkFixture", "reply"]

    override func setUpWithError() throws { continueAfterFailure = false }

    private func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    private var field: XCUIElement {
        let field = app.textFields["ask.field"]
        return field.exists ? field : app.textViews["ask.field"]
    }

    /// Taps the Ask icon. Markets has none since the bar asks (squad ios-seamless, 2026-12-08):
    /// the icon is on the Wallet tab and in a chart's bar, so every caller starts on one of those.
    private func openPrompt() {
        XCTAssertTrue(app.buttons["ask-button"].waitForExistence(timeout: 15), "the Ask icon is on screen")
        app.buttons["ask-button"].tap()
        XCTAssertTrue(any("ask.field").waitForExistence(timeout: 5), "the prompt opens")
    }

    /// Types a sentence with the keyboard and presses Go, as a person does.
    private func ask(_ sentence: String) {
        openPrompt()
        field.tap()
        field.typeText(sentence)
        XCTAssertTrue(app.buttons["ask.go"].isEnabled)
        app.buttons["ask.go"].tap()
    }

    private func barSays(_ words: String) -> Bool {
        app.navigationBars.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch.waitForExistence(timeout: 5)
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

    /// "show me BTC" typed on the Wallet tab: the prompt closes and Markets shows BTC's chart.
    func testAskOnTheWalletTabOpensAChart() {
        app.launchForTest(wallet + ["-tab", "wallet"])
        XCTAssertTrue(any("wallet-tab-total").waitForExistence(timeout: 15))
        ask("show me BTC")
        XCTAssertTrue(any("candle-chart").waitForExistence(timeout: 25), "a chart opens")
        XCTAssertTrue(barSays("BTC"), "and it is BTC's")
        XCTAssertFalse(any("ask.field").exists, "the prompt closed")
        XCTAssertFalse(any("wallet-tab-total").exists, "the Wallet tab is no longer in front")
        sleep(2)
        shot("qa-cross-ask-to-chart-dark")
    }

    /// "receive" typed on Markets: the Wallet tab comes forward with Receive open on the
    /// wallet's own address.
    func testAskReceiveOpensReceiveOnTheWalletTab() {
        app.launchForTest(wallet + ["-tab", "wallet"])
        ask("receive")
        XCTAssertTrue(app.images["receive-qr"].waitForExistence(timeout: 15), "Receive opens, with its QR")
        XCTAssertTrue(app.staticTexts["Only send assets on Base to this address."].exists)
        XCTAssertFalse(any("ask.field").exists)
        shot("qa-cross-ask-to-receive-dark")
        // Back from Receive is the Wallet tab.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(any("wallet-tab-total").waitForExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["Wallet"].isSelected)
    }

    /// A holding's page → "See the chart" → that market's chart on Markets.
    func testAHoldingsPageOpensItsChart() {
        app.launchForTest(wallet + ["-tab", "wallet"])
        XCTAssertTrue(any("wallet-row-ETH-8453").waitForExistence(timeout: 15))
        any("wallet-row-ETH-8453").tap()
        XCTAssertTrue(app.buttons["holding-chart"].waitForExistence(timeout: 5))
        app.buttons["holding-chart"].tap()
        XCTAssertTrue(any("candle-chart").waitForExistence(timeout: 25), "the chart itself opens, not only the Markets tab")
        XCTAssertTrue(barSays("ETH"))
        XCTAssertFalse(app.staticTexts["holding-amount"].exists)
        sleep(2)
        shot("qa-cross-holding-to-chart-dark")
    }

    /// The chart's "You hold" row, for a market held on ONE chain, opens that holding's page.
    func testTheChartsHoldingRowOpensThatHolding() {
        app.launchForTest(wallet + ["-chart", "AAPL", "-chartScroll", "bottom", "-levels", "none"])
        XCTAssertTrue(any("candle-chart").waitForExistence(timeout: 25))
        let row = any("chart.holding")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the sample wallet holds AAPL")
        XCTAssertTrue(row.label.hasPrefix("You hold"), row.label)
        shot("qa-cross-chart-you-hold-dark")
        row.tap()
        XCTAssertTrue(app.staticTexts["holding-amount"].waitForExistence(timeout: 8), "the row opens the holding's own page")
        XCTAssertEqual(app.staticTexts["holding-amount"].label, "0.001783 AAPL")
        XCTAssertTrue(app.tabBars.buttons["Wallet"].isSelected)
        shot("qa-cross-chart-to-holding-dark")
    }

    /// A market held on two chains: the row adds them up and opens the Wallet tab, which
    /// lists both, and no single holding's page.
    func testAHoldingOnTwoChainsOpensTheWalletTab() {
        app.launchForTest(wallet + ["-chart", "ETH", "-chartScroll", "bottom", "-levels", "none"])
        XCTAssertTrue(any("candle-chart").waitForExistence(timeout: 25))
        let row = any("chart.holding")
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertTrue(row.label.contains("2 chains"), row.label)
        row.tap()
        XCTAssertTrue(any("wallet-tab-total").waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["holding-amount"].exists)
        XCTAssertTrue(any("wallet-row-ETH-8453").exists)
        XCTAssertTrue(any("wallet-row-ETH-1").exists)
    }

    /// A send made through Ask (the demo: nothing is sent) shows on the Wallet tab at once.
    func testASendMadeThroughAskShowsOnTheWalletTab() {
        app.launchForTest(wallet + ["-ask", "send 5 USDC to 0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed", "-askGo", "YES", "-sendDemo", "entry"])
        XCTAssertTrue(app.staticTexts["send.demoBand"].waitForExistence(timeout: 20), "the demo send sheet, behind its band")
        XCTAssertTrue(app.buttons["send.confirm"].waitForExistence(timeout: 10))
        app.buttons["send.confirm"].tap()
        XCTAssertTrue(app.buttons["send.close"].waitForExistence(timeout: 10), "the demo reaches Sent")
        shot("qa-cross-ask-send-sent-dark")
        app.buttons["send.close"].tap()
        // Still on Markets: nothing moved the person. They go to the Wallet tab themselves.
        XCTAssertTrue(app.tabBars.buttons["Wallet"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Wallet"].tap()
        // `-sendDemo` also makes the Wallet tab open its own demo sheet the first time it
        // appears (the launch argument, not the product): close that one to see the tab.
        if app.staticTexts["send.demoBand"].waitForExistence(timeout: 4) { app.buttons["Close"].tap() }
        let activity = app.buttons["wallet-tab-activity"]
        XCTAssertTrue(activity.waitForExistence(timeout: 10))
        let sent = NSPredicate(format: "label CONTAINS 'Sent 5 USDC'")
        expectation(for: sent, evaluatedWith: activity)
        waitForExpectations(timeout: 8)
        shot("qa-cross-ask-send-on-wallet-tab-dark")
    }

    /// An ask link types its words into the prompt and runs nothing. `-tradeDemo entry` stands
    /// by as a tripwire: had the words run, the demo trade sheet would be up.
    func testAnAskLinkTypesTheWordsAndRunsNothing() {
        app.launchForTest(wallet + ["-open", "pantessa://ask?q=buy%20%245%20of%20ETH", "-tradeDemo", "entry"])
        XCTAssertTrue(any("ask.field").waitForExistence(timeout: 15), "the prompt opens")
        XCTAssertEqual(field.value as? String, "buy $5 of ETH")
        XCTAssertTrue(app.staticTexts["ask.reading"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["ask.reading"].label, "Buy ETH with 5 USDC on Base.")
        XCTAssertTrue(app.buttons["ask.go"].isEnabled, "Go waits for a person")
        XCTAssertFalse(app.staticTexts["trade.demoBand"].waitForExistence(timeout: 3), "nothing ran")
        XCTAssertTrue(any("ask.field").exists, "the prompt is still there")
        shot("qa-cross-ask-link-dark")
    }

    /// Ask from a chart's bar offers that market's own sentences: ones the app runs on ETH,
    /// ones it hands to pantessa.com on a market it cannot trade.
    func testAskFromAChartKnowsTheMarket() {
        app.launchForTest(wallet + ["-chart", "ETH", "-levels", "none"])
        XCTAssertTrue(any("candle-chart").waitForExistence(timeout: 25))
        openPrompt()
        XCTAssertTrue(app.buttons["Buy $5 of ETH"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Sell $5 of ETH"].exists)
        XCTAssertFalse(app.buttons["Buy $10 of AAPL"].exists, "not the plain examples")
        shot("qa-cross-ask-from-chart-eth-dark")
        app.buttons["Buy $5 of ETH"].tap()
        XCTAssertEqual(app.staticTexts["ask.reading"].label, "Buy ETH with 5 USDC on Base.")
        XCTAssertTrue(app.buttons["ask.go"].exists, "the example did not run")
    }

    func testAskFromAChartTheAppCannotTradeHandsOff() {
        app.launchForTest(wallet + ["-chart", "AAPL", "-levels", "none"])
        XCTAssertTrue(any("candle-chart").waitForExistence(timeout: 25))
        openPrompt()
        XCTAssertTrue(app.buttons["Buy $10 of AAPL"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Buy $5 of ETH"].exists)
        app.buttons["Buy $10 of AAPL"].tap()
        // Re-pinned (squad ios-seamless): a sentence the phone cannot run is answered in the app.
        XCTAssertEqual(app.staticTexts["ask.reading"].label, "Pantessa answers this here.")
        shot("qa-cross-ask-from-chart-aapl-dark")
    }
}
