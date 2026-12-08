import XCTest

/// Wallet tab (2026-12-01). Only stand-ins are driven: `-walletPreview` (a wallet backend
/// that talks to nothing), `-walletBalances sample` (made-up holdings) and `-sendDemo`
/// (`MockSigner`, "Demo, nothing is sent"). No real wallet, no network send.
final class WalletTabUITests: XCTestCase {
    private let app = XCUIApplication()
    private let wallet = ["-wallet", "YES", "-walletPreview", "ready", "-demoLinks", "YES", "-walletBalances", "sample"]

    override func setUpWithError() throws { continueAfterFailure = false }

    /// Was `testSwitchOffHasNoWalletTab`. One app (2026-12-08): four tabs with no wallet
    /// argument, `-wallet NO` (now ignored) hides nothing, and `-tab wallet` lands on Wallet.
    /// A simulator launch like this runs on the stand-in wallet, signed out.
    func testAPlainLaunchHasTheWalletTab() {
        app.launchForTest([])
        XCTAssertTrue(app.tabBars.buttons["Markets"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.tabBars.buttons["Wallet"].exists)
        XCTAssertEqual(app.tabBars.buttons.count, 4)
        XCTAssertTrue(app.tabBars.buttons["Markets"].isSelected)
        app.terminate()
        app.launchForTest(["-wallet", "NO", "-tab", "wallet"])
        XCTAssertTrue(app.tabBars.buttons["Wallet"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.tabBars.buttons.count, 4)
        XCTAssertTrue(app.tabBars.buttons["Wallet"].isSelected)
    }

    /// The tab at rest: the total, Send and Receive, the holdings. Dust and activity one tap away.
    func testTabShowsTheTotalAndHoldings() {
        app.launchForTest(wallet + ["-tab", "wallet"])
        XCTAssertTrue(app.staticTexts["wallet-tab-total"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.staticTexts["wallet-tab-total"].label, "Total $56.37")
        XCTAssertTrue(app.buttons["wallet-tab-send"].isEnabled)
        XCTAssertEqual(app.buttons["wallet-tab-send"].label, "Send")
        XCTAssertTrue(app.buttons["wallet-tab-receive"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["wallet-row-USDC-8453"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["wallet-row-ETH-1"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["wallet-row-UNI-8453"].exists)
        app.buttons["wallet-tab-small"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["wallet-row-UNI-8453"].waitForExistence(timeout: 3))
    }

    func testReceiveAndActivityOpenFromTheTab() {
        app.launchForTest(wallet + ["-tab", "wallet"])
        XCTAssertTrue(app.buttons["wallet-tab-receive"].waitForExistence(timeout: 15))
        app.buttons["wallet-tab-receive"].tap()
        XCTAssertTrue(app.images["receive-qr"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Only send assets on Base to this address."].exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["wallet-tab-activity"].waitForExistence(timeout: 5))
        app.buttons["wallet-tab-activity"].tap()
        XCTAssertTrue(app.staticTexts["Received 12.5 USDC"].waitForExistence(timeout: 5))
        // A token named like a web address is never shown as written.
        XCTAssertTrue(app.staticTexts["Received a token"].exists)
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'example.com'")).firstMatch.exists)
    }

    /// The wallet session ended but the account is connected: balances stay, Send asks to log in.
    func testSignedOutWalletStillReadsAndAsksToLogIn() {
        app.launchForTest(["-wallet", "YES", "-walletPreview", "signedout", "-demoLinks", "YES", "-walletBalances", "sample", "-tab", "wallet"])
        XCTAssertTrue(app.buttons["wallet-tab-send"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.buttons["wallet-tab-send"].label, "Log in to send")
        XCTAssertEqual(app.staticTexts["wallet-tab-note"].label, "This iPhone can read this wallet. Log in to your wallet to send or receive here.")
        XCTAssertTrue(app.staticTexts["wallet-tab-total"].exists)
    }

    // MARK: Security M3: an address is "yours" only if this iPhone can sign for it

    private let readOnly = ["-wallet", "YES", "-walletPreview", "signedout", "-demoLinks", "YES", "-tab", "wallet"]

    /// The account's address is only what the site named (a paired phone can be shown anyone's
    /// wallet). With no wallet session it is read, never shown, copied or offered in Receive.
    func testAWalletThisIPhoneOnlyReadsHasNoAddressAndNoQR() {
        app.launchForTest(readOnly + ["-walletBalances", "sample"])
        XCTAssertTrue(app.staticTexts["wallet-tab-total"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts["wallet-tab-address"].exists)
        XCTAssertFalse(app.buttons["wallet-tab-copy"].exists)
        app.buttons["wallet-tab-receive"].tap()
        // The log-in, not a QR.
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.images["receive-qr"].exists)
        XCTAssertFalse(app.staticTexts["receive-address"].exists)
    }

    func testTheRouterReceiveOpensTheLogInNotAQR() {
        app.launchForTest(readOnly + ["-walletBalances", "sample", "-walletPlace", "receive"])
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.images["receive-qr"].exists)
    }

    /// Even with the Receive page forced on screen there is a sentence, not an address.
    func testTheReceivePageItselfShowsNoAddress() {
        app.launchForTest(readOnly + ["-walletBalances", "sample", "-walletScreen", "receive"])
        XCTAssertTrue(app.staticTexts["receive-needs-wallet"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.staticTexts["receive-needs-wallet"].label, "Log in to your wallet to receive here.")
        XCTAssertFalse(app.images["receive-qr"].exists)
        XCTAssertFalse(app.staticTexts["receive-address"].exists)
    }

    /// The empty wallet does not say "send to your address" for a wallet that may not be yours.
    func testAnEmptyWalletThisIPhoneOnlyReadsAsksToLogIn() {
        app.launchForTest(readOnly + ["-walletBalances", "empty"])
        XCTAssertTrue(app.staticTexts["Nothing here yet."].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["wallet-tab-wallet-log-in"].exists)
        XCTAssertFalse(app.buttons["wallet-tab-receive"].exists)
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'your address'")).firstMatch.exists)
        app.buttons["wallet-tab-wallet-log-in"].tap()
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.images["receive-qr"].exists)
    }

    func testAFailedReadSaysSo() {
        app.launchForTest(["-wallet", "YES", "-walletPreview", "ready", "-demoLinks", "YES", "-walletBalances", "error", "-tab", "wallet"])
        XCTAssertTrue(app.descendants(matching: .any)["wallet-tab-failed"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Try again"].exists)
    }

    /// Review → Confirm → Sent, all in the demo, behind the band.
    func testSendDemoRunsToSent() {
        app.launchForTest(wallet + ["-tab", "wallet", "-sendDemo", "review"])
        XCTAssertTrue(app.staticTexts["send.demoBand"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.staticTexts["send.review.amount"].label, "5 USDC")
        XCTAssertEqual(app.staticTexts["send.review.recipient"].label, "0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed")
        app.buttons["send.confirm"].tap()
        XCTAssertTrue(app.staticTexts["5 USDC to 0x5aAe…eAed."].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["send.demoBand"].exists)
        XCTAssertFalse(app.buttons["send.confirm"].exists)
    }

    /// A wrong capital in the address never reaches the review.
    func testAMistypedAddressStaysOnTheForm() {
        app.launchForTest(wallet + ["-tab", "wallet", "-sendDemo", "checksum"])
        XCTAssertTrue(app.staticTexts["send.problem"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.staticTexts["send.problem"].label, "A letter in that address is off. Copy it again from where it came from.")
        XCTAssertFalse(app.buttons["send.confirm"].exists)
    }

    /// The send's answer was lost: no retry, never "nothing was sent".
    func testAnUnknownOutcomeOffersNoRetry() {
        app.launchForTest(wallet + ["-tab", "wallet", "-sendDemo", "unknown"])
        XCTAssertTrue(app.staticTexts["We could not confirm whether your send went out."].waitForExistence(timeout: 15))
        XCTAssertEqual(app.staticTexts["send.money"].label, "Check your wallet's activity before trying again.")
        XCTAssertFalse(app.buttons["Try again"].exists)
        XCTAssertFalse(app.buttons["Change it"].exists)
        XCTAssertFalse(app.buttons["send.confirm"].exists)
    }

    // MARK: Squad ios-act (2026-12-01): the wallet is a place to act

    private let ethOnBase = "8453:0x0000000000000000000000000000000000000000:ETH"
    private func row(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    /// A holding the app can move: its page offers Send, Swap and the chart, and no hand-off.
    func testAHoldingOpensItsOwnPage() {
        app.launchForTest(wallet + ["-tab", "wallet"])
        XCTAssertTrue(row("wallet-row-ETH-8453").waitForExistence(timeout: 15))
        row("wallet-row-ETH-8453").tap()
        XCTAssertTrue(app.staticTexts["holding-amount"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["holding-amount"].label, "0.004213 ETH")
        XCTAssertEqual(app.staticTexts["holding-value"].label, "$7.20")
        XCTAssertEqual(row("holding-chain").label, "Base")
        XCTAssertEqual(app.buttons["holding-send"].label, "Send")
        XCTAssertTrue(app.buttons["holding-send"].isEnabled)
        XCTAssertEqual(app.buttons["holding-swap"].label, "Swap to USDC")
        XCTAssertTrue(app.buttons["holding-chart"].exists)
        XCTAssertFalse(row("holding-site").exists)
        // Back to the list.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.staticTexts["wallet-tab-total"].waitForExistence(timeout: 5))
    }

    /// ETH on Ethereum and a stock token: no Send, no Swap, only the way to pantessa.com.
    func testAHoldingTheAppCannotMoveLeadsToTheSite() {
        app.launchForTest(wallet + ["-tab", "wallet"])
        XCTAssertTrue(row("wallet-row-AAPL-4663").waitForExistence(timeout: 15))
        row("wallet-row-AAPL-4663").tap()
        XCTAssertTrue(row("holding-site").waitForExistence(timeout: 5))
        XCTAssertEqual(row("holding-site").label, "Move it on pantessa.com")
        XCTAssertEqual(app.staticTexts["holding-amount"].label, "0.001783 AAPL")
        XCTAssertFalse(app.buttons["holding-send"].exists)
        XCTAssertFalse(app.buttons["holding-swap"].exists)
        XCTAssertTrue(app.buttons["holding-chart"].exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        row("wallet-row-ETH-1").tap()
        XCTAssertTrue(row("holding-site").waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["holding-send"].exists)
    }

    /// USDC has no chart in the app: its page has Send and "Swap to ETH" and nothing else.
    func testUsdcHasNoChartRow() {
        app.launchForTest(wallet + ["-tab", "wallet"])
        XCTAssertTrue(row("wallet-row-USDC-8453").waitForExistence(timeout: 15))
        row("wallet-row-USDC-8453").tap()
        XCTAssertTrue(app.buttons["holding-swap"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["holding-swap"].label, "Swap to ETH")
        XCTAssertFalse(app.buttons["holding-chart"].exists)
    }

    /// Swap opens the trade sheet on its first screen (the demo: nothing is sent). Nothing is
    /// built or signed by opening it.
    func testSwapOpensTheTradeSheetOnItsFirstScreen() {
        app.launchForTest(wallet + ["-tab", "wallet", "-tradeDemo", "entry"])
        XCTAssertTrue(row("wallet-row-ETH-8453").waitForExistence(timeout: 15))
        row("wallet-row-ETH-8453").tap()
        XCTAssertTrue(app.buttons["holding-swap"].waitForExistence(timeout: 5))
        app.buttons["holding-swap"].tap()
        XCTAssertTrue(app.staticTexts["trade.demoBand"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.navigationBars["Sell ETH"].exists)
        // The amount form: its Review button, and nothing of the review or the signing step.
        XCTAssertTrue(app.buttons["Review"].exists)
        XCTAssertFalse(app.buttons["trade.continue"].exists)
        XCTAssertFalse(app.buttons["trade.confirm"].exists)
    }

    /// Send from a holding opens the form on that token (the demo), not on its review.
    func testSendFromAHoldingOpensTheFormOnThatToken() {
        app.launchForTest(wallet + ["-tab", "wallet", "-sendDemo", "entry"])
        // `-sendDemo` opens its own sheet at launch: close it, then go in through the holding.
        XCTAssertTrue(app.staticTexts["send.demoBand"].waitForExistence(timeout: 15))
        app.buttons["Close"].tap()
        XCTAssertTrue(row("wallet-row-ETH-8453").waitForExistence(timeout: 5))
        row("wallet-row-ETH-8453").tap()
        XCTAssertTrue(app.buttons["holding-send"].waitForExistence(timeout: 5))
        app.buttons["holding-send"].tap()
        XCTAssertTrue(app.staticTexts["send.demoBand"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["send.balance"].label, "0.004213 ETH")
        XCTAssertTrue(app.buttons["send.review"].exists)
        XCTAssertFalse(app.buttons["send.confirm"].exists)
    }

    /// "See the chart" opens that market's chart on Markets. (On lane wallet's own branch
    /// this could only check the tab; with lane ask merged the chart itself opens, and a
    /// chart hides the tab bar, so the chart is what is checked.)
    func testSeeTheChartOpensTheChart() {
        app.launchForTest(wallet + ["-tab", "wallet"])
        XCTAssertTrue(row("wallet-row-ETH-8453").waitForExistence(timeout: 15))
        row("wallet-row-ETH-8453").tap()
        XCTAssertTrue(app.buttons["holding-chart"].waitForExistence(timeout: 5))
        app.buttons["holding-chart"].tap()
        XCTAssertTrue(app.buttons["chart.expand"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["holding-chart"].exists)
    }

    /// An empty wallet: one thing to do (Receive), and what the app can do once it holds something.
    func testAnEmptyWalletSaysHowToFillIt() {
        app.launchForTest(["-wallet", "YES", "-walletPreview", "ready", "-demoLinks", "YES", "-walletBalances", "empty", "-tab", "wallet"])
        XCTAssertTrue(app.staticTexts["Nothing here yet."].waitForExistence(timeout: 15))
        XCTAssertEqual(app.staticTexts["wallet-tab-total"].label, "Total $0.00")
        XCTAssertTrue(app.staticTexts["Send ETH or USDC on Base to your address. The app can send and swap those two. Everything else moves on pantessa.com."].exists)
        XCTAssertFalse(app.buttons["wallet-tab-send"].exists)
        app.buttons["wallet-tab-receive"].tap()
        XCTAssertTrue(app.images["receive-qr"].waitForExistence(timeout: 5))
    }

    /// After a send (the demo) the tab says so at once, and Activity lists it first.
    func testASendShowsOnTheTabAtOnce() {
        app.launchForTest(wallet + ["-tab", "wallet", "-sendDemo", "review"])
        XCTAssertTrue(app.buttons["send.confirm"].waitForExistence(timeout: 15))
        app.buttons["send.confirm"].tap()
        XCTAssertTrue(app.buttons["send.close"].waitForExistence(timeout: 10))
        app.buttons["send.close"].tap()
        // The Activity row carries it (one button: its label is both texts).
        let activity = app.buttons["wallet-tab-activity"]
        XCTAssertTrue(activity.waitForExistence(timeout: 5))
        expectation(for: NSPredicate(format: "label CONTAINS 'Sent 5 USDC'"), evaluatedWith: activity)
        waitForExpectations(timeout: 5)
        activity.tap()
        XCTAssertTrue(app.staticTexts["Sent 5 USDC"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Received 12.5 USDC"].exists)
    }

    /// At rest, with no send just made, the Activity row carries nothing extra.
    func testTheTabAtRestHasNoSentLine() {
        app.launchForTest(wallet + ["-tab", "wallet"])
        XCTAssertTrue(app.buttons["wallet-tab-activity"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.buttons["wallet-tab-activity"].label, "Activity")
    }

    /// Another screen asks the router for a place on the tab (`-walletPlace` asks it the same way).
    func testTheRouterOpensReceive() {
        app.launchForTest(wallet + ["-tab", "wallet", "-walletPlace", "receive"])
        XCTAssertTrue(app.images["receive-qr"].waitForExistence(timeout: 15))
    }

    func testTheRouterOpensActivity() {
        app.launchForTest(wallet + ["-tab", "wallet", "-walletPlace", "activity"])
        XCTAssertTrue(app.staticTexts["Received 12.5 USDC"].waitForExistence(timeout: 15))
    }

    func testTheRouterOpensAHolding() {
        app.launchForTest(wallet + ["-tab", "wallet", "-walletPlace", "holding:" + ethOnBase])
        XCTAssertTrue(app.staticTexts["holding-amount"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.staticTexts["holding-amount"].label, "0.004213 ETH")
    }

    /// A holding the wallet does not have opens nothing: the tab stays on its list.
    func testTheRouterIgnoresAHoldingThatIsNotThere() {
        app.launchForTest(wallet + ["-tab", "wallet", "-walletPlace", "holding:8453:0x1111111111111111111111111111111111111111:USDC"])
        XCTAssertTrue(app.staticTexts["wallet-tab-total"].waitForExistence(timeout: 15))
        sleep(2)
        XCTAssertFalse(app.staticTexts["holding-amount"].exists)
        XCTAssertTrue(app.buttons["wallet-tab-send"].exists)
    }

    /// The router's "send" is the Send button and no more: signed out of the wallet it asks
    /// to log in, and no send form opens.
    func testTheRouterSendStillAsksToLogIn() {
        app.launchForTest(["-wallet", "YES", "-walletPreview", "signedout", "-demoLinks", "YES", "-walletBalances", "sample",
                           "-tab", "wallet", "-walletPlace", "send:ETH"])
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["send.review"].exists)
        XCTAssertFalse(app.buttons["send.confirm"].exists)
    }
}
