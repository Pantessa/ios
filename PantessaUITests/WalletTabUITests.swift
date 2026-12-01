import XCTest

/// Wallet tab (2026-12-01). Only stand-ins are driven: `-walletPreview` (a wallet backend
/// that talks to nothing), `-walletBalances sample` (made-up holdings) and `-sendDemo`
/// (`MockSigner`, "Demo, nothing is sent"). No real wallet, no network send.
final class WalletTabUITests: XCTestCase {
    private let app = XCUIApplication()
    private let wallet = ["-wallet", "YES", "-walletPreview", "ready", "-demoLinks", "YES", "-walletBalances", "sample"]

    override func setUpWithError() throws { continueAfterFailure = false }

    /// Switch off: three tabs, and `-tab wallet` lands on Markets.
    func testSwitchOffHasNoWalletTab() {
        app.launchForTest(["-wallet", "NO", "-features.wallet", "NO", "-tab", "wallet"])
        XCTAssertTrue(app.tabBars.buttons["Markets"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.tabBars.buttons["Wallet"].exists)
        XCTAssertEqual(app.tabBars.buttons.count, 3)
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
        XCTAssertTrue(app.staticTexts["wallet-tab-note"].exists)
        XCTAssertTrue(app.staticTexts["wallet-tab-total"].exists)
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
}
