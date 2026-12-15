import XCTest

/// Squad ios-plan (2026-12-15), lane moves: the apps come to you. Only stand-ins are driven:
/// `-walletPreview` (a wallet that talks to nothing), `-walletBalances sample` and
/// `-movesDemo YES` (the demo's own offers, position and receipt). Nothing is read from the
/// network, nothing is signed, and a sentence is typed, never run.
final class MovesUITests: XCTestCase {
    private let app = XCUIApplication()
    private let wallet = ["-walletPreview", "ready", "-demoLinks", "YES", "-walletBalances", "sample", "-tab", "wallet"]
    private let demo = ["-movesDemo", "YES"]
    private let usdc = "holding:8453:0x833589fcd6edb6e08f4c7c32d4f71b54bda02913:USDC"
    private let weth = "holding:8453:0x4200000000000000000000000000000000000006:WETH"

    override func setUpWithError() throws { continueAfterFailure = false }

    /// A holding's move types its whole sentence, with the real amount rounded down, into
    /// the prompt. It is not run: the prompt is still up, with Go waiting, and no plan opened.
    func testAHoldingsMoveTypesItsSentenceAndDoesNotRunIt() {
        app.launchForTest(wallet + demo + ["-walletPlace", usdc])
        XCTAssertTrue(app.staticTexts["holding-amount"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.staticTexts["holding-amount"].label, "120.537 USDC")
        let moves = app.buttons.matching(identifier: "holding-move")
        XCTAssertTrue(moves.firstMatch.waitForExistence(timeout: 5))
        // One row: what spends this holding. The position is on the app's page.
        XCTAssertEqual(moves.allElementsBoundByIndex.map(\.label), ["Lend 120 USDC on Morpho"])
        // Send and Swap are where they were.
        XCTAssertTrue(app.buttons["holding-send"].exists)
        XCTAssertTrue(app.buttons["holding-swap"].exists)
        moves.firstMatch.tap()
        let field = app.descendants(matching: .any)["ask.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "Lend 120 USDC on Morpho")
        // Typed, not run: Go is still there to press, and no plan sheet came up by itself.
        XCTAssertTrue(app.descendants(matching: .any)["ask.go"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["plan.sheet"].waitForExistence(timeout: 2))
        XCTAssertFalse(app.descendants(matching: .any)["plan.card"].exists)
        XCTAssertEqual(field.value as? String, "Lend 120 USDC on Morpho")
    }

    /// WETH unwraps; ETH gets no wrap row, though the demo's recipe offers one.
    func testWethUnwrapsAndEthGetsNoRow() {
        app.launchForTest(wallet + demo + ["-walletPlace", weth])
        let move = app.buttons["holding-move"]
        XCTAssertTrue(move.waitForExistence(timeout: 15))
        XCTAssertEqual(move.label, "Unwrap all my WETH")
        app.terminate()
        app.launchForTest(wallet + demo + ["-walletPlace", "holding:8453:0x0000000000000000000000000000000000000000:ETH"])
        XCTAssertTrue(app.buttons["holding-send"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["holding-chart"].exists)
        XCTAssertFalse(app.buttons["holding-move"].exists)
    }

    /// A holding on another chain never has a row: the phone signs on Base only.
    func testAHoldingOnAnotherChainHasNoRow() {
        app.launchForTest(wallet + demo + ["-walletPlace", "holding:1:0x0000000000000000000000000000000000000000:ETH"])
        XCTAssertTrue(app.descendants(matching: .any)["holding-site"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["holding-move"].exists)
    }

    /// An app's page: the sentences the phone can sign itself lead, with the real amounts,
    /// each tagged "In the app". The starter the move already says is gone.
    func testAnAppsPageLeadsWithTheSentencesThePhoneCanSign() {
        app.launchForTest(wallet + demo + ["-walletPlace", "apps", "-appsOn", "uniswap,aave,morpho", "-appsOpen", "morpho"])
        let moves = app.buttons.matching(identifier: "app-move")
        XCTAssertTrue(moves.firstMatch.waitForExistence(timeout: 15))
        XCTAssertEqual(moves.allElementsBoundByIndex.map(\.label),
                       ["Lend 120 USDC on Morpho, In the app", "Withdraw all my USDC from Morpho, In the app"])
        // The site's "Lend 100 USDC" is not beside the phone's own "Lend 120 USDC on Morpho".
        XCTAssertEqual(app.buttons.matching(identifier: "app-ask").allElementsBoundByIndex.map(\.label), ["Best lending rates"])
        moves.element(boundBy: 1).tap()
        let field = app.descendants(matching: .any)["ask.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "Withdraw all my USDC from Morpho")
        XCTAssertFalse(app.descendants(matching: .any)["plan.sheet"].waitForExistence(timeout: 2))
    }

    /// An app with no offer is unchanged, and an app the wallet has money in is listed even
    /// when it is switched off.
    func testAnAppWithNoOfferIsUnchangedAndAnAppWithMoneyInItIsListed() {
        app.launchForTest(wallet + demo + ["-walletPlace", "apps"])
        // Morpho is not among the apps that are on (Uniswap, CoW Swap, Aave); the wallet
        // has USDC in it, so its line is there.
        let morpho = app.buttons["apps-row-morpho"]
        XCTAssertTrue(morpho.waitForExistence(timeout: 15))
        let aave = app.buttons["apps-row-aave"]
        XCTAssertTrue(aave.exists)
        aave.tap()
        XCTAssertTrue(app.staticTexts["app-headline"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["app-move"].exists)
        XCTAssertEqual(app.buttons.matching(identifier: "app-ask").allElementsBoundByIndex.map(\.label),
                       ["Supply 10 USDC", "Withdraw my USDC", "Best supply APYs"])
    }

    /// The sentence is the receipt: a finished plan is one row in the activity. Its row says
    /// the amount that moved, so the same transaction is not listed a second time as a transfer.
    func testAFinishedPlanIsItsSentenceInTheActivity() {
        app.launchForTest(wallet + demo + ["-walletPlace", "activity"])
        let plan = app.descendants(matching: .any)["wallet-activity-plan"]
        XCTAssertTrue(plan.waitForExistence(timeout: 15))
        // The title is the phone's own sentence for what was done; what the person typed
        // stands under it, never in its place (security M3).
        XCTAssertTrue(plan.label.hasPrefix("Lend 50 USDC on Morpho"), plan.label)
        XCTAssertTrue(plan.label.contains("put 50 usdc to work on morpho"), plan.label)
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "wallet-activity-plan").count, 1)
        // The site's line for the same transaction ("Sent 50 USDC") is not there.
        XCTAssertFalse(app.staticTexts["Sent 50 USDC"].exists)
        // The other transfers are.
        XCTAssertTrue(app.staticTexts["Received 12.5 USDC"].exists)
        XCTAssertTrue(app.staticTexts["Sent 0.001 ETH"].exists)
    }

    /// The prompt's strip: an app the phone can sign through leads with its own sentence,
    /// composed from what the wallet holds. The starter with a made-up amount is gone.
    func testThePromptsStripLeadsWithTheInAppSentence() {
        app.launchForTest(wallet + demo + ["-appsOn", "uniswap,morpho", "-askRoute", ""])
        let field = app.descendants(matching: .any)["ask.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        let morpho = app.buttons["app-strip-morpho"]
        XCTAssertTrue(morpho.waitForExistence(timeout: 5))
        morpho.tap()
        let lend = app.buttons["Lend 120 USDC on Morpho"]
        XCTAssertTrue(lend.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Lend 100 USDC"].exists)
        XCTAssertTrue(app.buttons["Best lending rates"].exists)
        lend.tap()
        XCTAssertEqual(field.value as? String, "Lend 120 USDC on Morpho")
        XCTAssertTrue(app.buttons["ask.go"].isEnabled, "the sentence was typed, not run")
        XCTAssertFalse(app.descendants(matching: .any)["plan.sheet"].waitForExistence(timeout: 2))
        // An app with no recipe keeps the starters as written.
        app.terminate()
        app.launchForTest(wallet + demo + ["-appsOn", "uniswap,aave", "-askRoute", ""])
        XCTAssertTrue(app.buttons["app-strip-aave"].waitForExistence(timeout: 15))
        app.buttons["app-strip-aave"].tap()
        XCTAssertTrue(app.buttons["Supply 10 USDC"].waitForExistence(timeout: 5))
    }

    /// Without the demo the rows come from the recipes compiled into the app (lane lend:
    /// Morpho lends USDC on Base): the sample wallet's 12.5 USDC gets its sentence, typed
    /// and not run. ETH on Ethereum and the activity are as they were.
    func testTheRecipesOfThisBuildMakeTheRowWithoutTheDemo() {
        app.launchForTest(wallet + ["-walletPlace", usdc])
        let move = app.buttons["holding-move"]
        XCTAssertTrue(move.waitForExistence(timeout: 15))
        XCTAssertEqual(move.label, "Lend 12.5 USDC on Morpho")
        move.tap()
        let field = app.descendants(matching: .any)["ask.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "Lend 12.5 USDC on Morpho")
        XCTAssertFalse(app.descendants(matching: .any)["plan.sheet"].waitForExistence(timeout: 2))
    }

    /// The seam with lanes lend and guard: the real Morpho recipe says what a stand-in has
    /// there (`-planPosition sample`, answered by the recipe and `PlanChain` from no
    /// network), and the app's page offers to take it back.
    func testTheRealRecipeTakesBackAStandInsPosition() {
        app.launchForTest(wallet + ["-planPosition", "sample", "-walletPlace", "apps", "-appsOn", "uniswap,aave,morpho", "-appsOpen", "morpho"])
        let moves = app.buttons.matching(identifier: "app-move")
        XCTAssertTrue(moves.element(boundBy: 1).waitForExistence(timeout: 20))
        XCTAssertEqual(moves.allElementsBoundByIndex.map(\.label),
                       ["Lend 12.5 USDC on Morpho, In the app", "Withdraw all my USDC from Morpho, In the app"])
        // Without a position there is nothing to take back.
        app.terminate()
        app.launchForTest(wallet + ["-walletPlace", "apps", "-appsOn", "uniswap,aave,morpho", "-appsOpen", "morpho"])
        XCTAssertTrue(moves.firstMatch.waitForExistence(timeout: 20))
        XCTAssertEqual(moves.allElementsBoundByIndex.map(\.label), ["Lend 12.5 USDC on Morpho, In the app"])
    }
}
