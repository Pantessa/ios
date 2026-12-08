import XCTest

/// The asset page's trade, slice 1 (2026-12-08): the chart's "Trade BTC" button opens a sheet
/// in the app where it used to open pantessa.com. Every launch here runs on the stand-in
/// wallet and on made-up route tables (`IntentDemo`): nothing reaches the site, nothing is
/// signed, and the sheet's one way out of the app is recorded, not followed (`-intentProbe`).
final class IntentUITests: XCTestCase {
    private let app = XCUIApplication()
    private let wallet = ["-walletPreview", "ready", "-walletBalances", "sample", "-demoLinks", "YES"]

    override func setUpWithError() throws { continueAfterFailure = false }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func any(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func probe(_ name: String) -> String { any("intent-probe-\(name)").label }

    /// The sheet, opened by itself, already asked how to do `amount` on `side`.
    private func openHow(_ symbol: String = "BTC", side: String = "buy", amount: String = "10", extra: [String] = []) {
        app.launchForTest(["-chart", symbol, "-chartIntent", "YES", "-intentProbe", "YES", "-intentDelay", "0.1",
                           "-intentSide", side, "-intentAmount", amount, "-intentGo", "YES"] + extra)
        XCTAssertTrue(any("intent.wish").waitForExistence(timeout: 30))
    }

    func testTheButtonOpensTheSheetAndAWayLeadsToPantessaWithItsSentence() {
        app.launchForTest(["-chart", "BTC", "-chartScroll", "bottom", "-intentProbe", "YES", "-intentDelay", "0.1"] + wallet)
        let trade = app.buttons["chart.intent"]
        XCTAssertTrue(trade.waitForExistence(timeout: 30))
        for _ in 0..<4 where !trade.isHittable { app.swipeUp() }
        XCTAssertEqual(trade.label, "Trade BTC")
        XCTAssertFalse(app.links["Trade BTC on pantessa.com"].exists)
        XCTAssertFalse(any("intent.amount").exists, "nothing is open until the button is pressed")
        trade.tap()

        // 1. What do you want.
        let amount = app.textFields["intent.amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 10))
        let go = app.buttons["intent.go"]
        XCTAssertFalse(go.isEnabled, "no size yet")
        amount.tap()
        amount.typeText("0.5")
        XCTAssertEqual(any("intent.problem").label, "The smallest size here is $1.")
        XCTAssertFalse(go.isEnabled)
        amount.typeText(XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue + "10")
        XCTAssertTrue(go.isEnabled)
        XCTAssertEqual(probe("routes"), "routes=nil", "typing asks the site nothing")
        go.tap()

        // 2. How it gets done.
        XCTAssertTrue(any("intent.wish").waitForExistence(timeout: 10))
        XCTAssertEqual(any("intent.wish").label, "Buy $10 of BTC")
        let base = app.buttons["intent.way.spot:uniswap:8453"]
        XCTAssertTrue(base.waitForExistence(timeout: 10))
        XCTAssertTrue(base.label.contains("Uniswap on Base"), base.label)
        XCTAssertTrue(base.label.contains("You hold 12.50 USDC here"), base.label)
        XCTAssertTrue(any("intent.funds.row").exists)
        XCTAssertTrue(app.buttons["intent.way.bring:near:1"].exists, "the wallet's ETH on Ethereum can be brought over")
        XCTAssertTrue(app.buttons["intent.way.perp:hyperliquid:1337"].exists)
        XCTAssertTrue(probe("routes").contains("/api/markets/routes?symbol=BTC&amount=10&last="), probe("routes"))
        XCTAssertTrue(probe("funding").contains("/api/markets/routes/funding?symbol=BTC&amount=10&address=0x"), probe("funding"))
        XCTAssertFalse(any("intent.continue").exists, "a way's last step is behind a tap")
        shot("intent-how")

        base.tap()
        let on = app.buttons["intent.continue"]
        XCTAssertTrue(on.waitForExistence(timeout: 5))
        XCTAssertTrue(any("intent.continue.sentence").label.contains("\u{201C}Buy $10 of BTC on Base\u{201D}"), any("intent.continue.sentence").label)
        XCTAssertEqual(probe("opened"), "opened=nil", "nothing opens by itself")
        shot("intent-way-open")
        on.tap()
        let opened = probe("opened")
        XCTAssertTrue(opened.hasPrefix("opened=https://www.pantessa.com/chat?prompt=Buy"), opened)
        XCTAssertTrue(opened.hasSuffix("of%20BTC%20on%20Base"), opened)
        XCTAssertFalse(opened.contains("0x"), "the hand-off carries the sentence and nothing else")
    }

    func testChangeGoesBackToTheSizeAndASellSaysWhatTheWalletHolds() {
        openHow(side: "sell", amount: "25", extra: wallet)
        XCTAssertEqual(any("intent.wish").label, "Sell $25 of BTC")
        XCTAssertTrue(app.buttons["intent.way.spot:uniswap:8453"].waitForExistence(timeout: 10))
        XCTAssertEqual(any("intent.funds.sentence").label, "Your wallet holds no BTC.")
        XCTAssertEqual(probe("funding"), "funding=nil", "a sell asks for no funding")
        XCTAssertTrue(app.buttons["intent.way.perp:hyperliquid:1337"].label.contains("Short on Hyperliquid"))
        shot("intent-sell")
        app.buttons["intent.change"].tap()
        XCTAssertTrue(app.textFields["intent.amount"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["intent.amount"].value as? String, "25")
        XCTAssertFalse(any("intent.wish").exists)
    }

    func testSignedOutTheWaysAreShownAndTheWalletPartOffersLogIn() {
        openHow(extra: ["-walletPreview", "signedout"])
        XCTAssertTrue(app.buttons["intent.login"].waitForExistence(timeout: 10))
        let base = app.buttons["intent.way.spot:uniswap:8453"]
        XCTAssertTrue(base.exists)
        XCTAssertTrue(base.label.contains("Spends USDC on Base"), base.label)
        XCTAssertEqual(probe("funding"), "funding=nil", "no wallet, no address to ask about")
        XCTAssertFalse(probe("routes").contains("address"))
        shot("intent-signed-out")
    }

    func testAStockAndAPerpOnlyMarket() {
        openHow("AAPL", extra: wallet)
        let stock = app.buttons["intent.way.stock:robinhood:4663"]
        XCTAssertTrue(stock.waitForExistence(timeout: 10))
        XCTAssertTrue(stock.label.contains("Robinhood Chain"), stock.label)
        XCTAssertTrue(stock.label.contains("No USDG on Robinhood Chain yet"), stock.label)
        shot("intent-stock")
        app.terminate()

        openHow("BTC", extra: ["-intentFixture", "perponly"] + wallet)
        XCTAssertTrue(app.buttons["intent.way.perp:hyperliquid:1337"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["intent.way.spot:uniswap:8453"].exists)
        XCTAssertTrue(any("intent.note").label.hasPrefix("BTC lives on its own chain"), any("intent.note").label)
        shot("intent-perp-only")
    }

    func testAFailureCanBeTriedAgainAndAMarketWithNoWaySaysSo() {
        openHow(extra: ["-intentFixture", "offline"] + wallet)
        XCTAssertTrue(any("intent.failed").waitForExistence(timeout: 10))
        XCTAssertTrue(any("intent.failed").label.contains("You are offline"), any("intent.failed").label)
        shot("intent-offline")
        app.buttons["intent.retry"].tap()
        XCTAssertTrue(app.buttons["intent.way.spot:uniswap:8453"].waitForExistence(timeout: 10))
        app.terminate()

        openHow(extra: ["-intentFixture", "nomarket"] + wallet)
        XCTAssertTrue(any("intent.failed").waitForExistence(timeout: 10))
        XCTAssertTrue(any("intent.failed").label.contains("no way to trade this market"), any("intent.failed").label)
        XCTAssertFalse(app.buttons["intent.retry"].exists)
        app.terminate()

        openHow(extra: ["-intentFixture", "empty"] + wallet)
        XCTAssertTrue(any("intent.ways.none").waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["intent.continue"].exists)
    }

    func testNothingAHostileAnswerCarriesIsOnTheScreen() {
        openHow(extra: ["-intentFixture", "hostile", "-intentOpen", "spot:uniswap:8453"] + wallet)
        XCTAssertTrue(app.buttons["intent.continue"].waitForExistence(timeout: 10))
        XCTAssertTrue(any("intent.continue.sentence").label.contains("\u{201C}Buy $10 of BTC on Base\u{201D}"))
        XCTAssertFalse(app.buttons["intent.way.bring:near:1"].exists, "a funding row that carries a send is dropped")
        XCTAssertFalse(app.buttons["intent.way.spot:uniswap:1"].exists, "a row with a fee no venue charges is dropped")
        for bad in ["0x5aAeb", "FREE MONEY", "example.com", "Elsewhere", "evilswap", "send 500"] {
            let found = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", bad)).firstMatch
            XCTAssertFalse(found.exists, "\(bad) is on the screen")
        }
        XCTAssertTrue(app.links.count == 0, "nothing in the sheet is a link")
        shot("intent-hostile")
    }

    func testEtherStillOpensItsOwnTradeSheet() {
        app.launchForTest(["-chart", "ETH", "-chartScroll", "bottom", "-chartIntent", "YES"] + wallet)
        XCTAssertTrue(app.buttons["chart.trade"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["chart.intent"].exists)
        sleep(2)
        XCTAssertFalse(any("intent.amount").exists)
    }
}
