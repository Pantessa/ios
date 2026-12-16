import XCTest

/// Squad ios-plan, lane card: the plan's card, driven through its Debug demo (`-planDemo`,
/// plans made by hand, "Demo, nothing is sent"). No recipe, no runner, no wallet: the demo
/// plays the phases and nothing can sign. Every launch names `-walletPreview`.
final class PlanCardUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws { continueAfterFailure = false }

    private func launch(_ state: String, wallet: String = "ready", _ extra: [String] = []) {
        app.launchForTest(["-walletPreview", wallet, "-planDemo", state] + extra)
    }

    /// Anything with this identifier, whatever kind of element SwiftUI made it.
    private func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    // MARK: At rest

    /// Two steps at rest: the words, the line, what leaves and arrives, one line for the
    /// checks, the button. The checks are closed.
    func testReadyShowsThePlanAndNothingElse() {
        launch("ready2")
        XCTAssertTrue(el("plan.sheet").waitForExistence(timeout: 20))
        XCTAssertTrue(el("plan.demoBand").exists)
        XCTAssertEqual(el("plan.words").label, "You asked: lend 50 usdc on morpho")
        XCTAssertEqual(el("plan.line").label, "Lend 50 USDC on Morpho")
        XCTAssertEqual(el("plan.leaves").label, "Leaves, 50 USDC")
        XCTAssertEqual(el("plan.arrives").label, "Arrives, 50 USDC in Morpho")
        XCTAssertTrue(el("plan.rate").label.contains("a year now"))
        XCTAssertEqual(el("plan.mosaic").value as? String,
                       "Step 1 of 2: Let Morpho take 50 USDC, not sent yet. Step 2 of 2: Lend 50 USDC, not sent yet")
        XCTAssertEqual(el("plan.checks").label, "7 checks passed on this iPhone")
        XCTAssertEqual(el("plan.sign").label, "Sign")
        // Closed by default: no check's own line is on screen.
        XCTAssertFalse(app.staticTexts["Goes to Morpho on Base"].exists)
        XCTAssertFalse(el("plan.status").exists)
        XCTAssertFalse(el("plan.done").exists)
    }

    /// One step, and the phone's own sentence as the words: it is written once.
    func testOneStepAtRest() {
        launch("ready")
        XCTAssertTrue(el("plan.sheet").waitForExistence(timeout: 20))
        XCTAssertEqual(el("plan.line").label, "Wrap 0.01 ETH")
        XCTAssertEqual(el("plan.leaves").label, "Leaves, 0.01 ETH")
        XCTAssertEqual(el("plan.arrives").label, "Arrives, 0.01 WETH")
        XCTAssertEqual(el("plan.checks").label, "3 checks passed on this iPhone")
        // No rate for a wrap.
        XCTAssertFalse(el("plan.rate").exists)
    }

    /// A tap opens the plain lines under each step's title, with the contract's short address.
    func testATapOpensTheChecksAndAnotherClosesThem() {
        launch("ready2")
        let checks = el("plan.checks")
        XCTAssertTrue(checks.waitForExistence(timeout: 20))
        checks.tap()
        let detail = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Only your wallet can take it back")).firstMatch
        XCTAssertTrue(detail.waitForExistence(timeout: 5))
        XCTAssertTrue(detail.label.contains("Lend 50 USDC"))
        XCTAssertTrue(detail.label.contains("Morpho on Base 0xbbbb\u{2026}ffcb"))
        let approval = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "The approval is for exactly 50 USDC")).firstMatch
        XCTAssertTrue(approval.label.contains("USDC on Base 0x8335\u{2026}2913"))
        checks.tap()
        XCTAssertFalse(detail.waitForExistence(timeout: 1))
    }

    // MARK: Hold to sign

    /// A short press is not a signature: the fill runs back and nothing happens.
    func testAShortPressDoesNotSign() {
        launch("ready2")
        let sign = el("plan.sign")
        XCTAssertTrue(sign.waitForExistence(timeout: 20))
        sign.tap()
        sign.press(forDuration: 0.25)
        // Longer than the whole demo run would need to get past Face ID.
        XCTAssertFalse(el("plan.status").waitForExistence(timeout: 2))
        XCTAssertTrue(sign.exists)
        XCTAssertFalse(el("plan.done").exists)
        XCTAssertTrue(app.buttons["plan.close"].isEnabled)
    }

    /// Hold: one gesture, both steps, and the card becomes the receipt in place.
    func testHoldingSignsBothStepsAndBecomesTheReceipt() {
        launch("ready2")
        let sign = el("plan.sign")
        XCTAssertTrue(sign.waitForExistence(timeout: 20))
        sign.press(forDuration: 1.3)
        // The button gives way to one line, and the sheet cannot be closed.
        XCTAssertTrue(el("plan.status").waitForExistence(timeout: 3))
        XCTAssertFalse(el("plan.sign").exists)
        XCTAssertFalse(app.buttons["plan.close"].isEnabled)
        let done = el("plan.done")
        XCTAssertTrue(done.waitForExistence(timeout: 15))
        XCTAssertTrue(done.label.hasPrefix("Done"))
        // The sentence is the receipt: the words and the line are still there.
        XCTAssertEqual(el("plan.words").label, "You asked: lend 50 usdc on morpho")
        XCTAssertEqual(el("plan.line").label, "Lend 50 USDC on Morpho")
        XCTAssertEqual(el("plan.hash.0").label, "Approval, 0x3f1c\u{2026}e1c4")
        XCTAssertEqual(el("plan.hash.1").label, "Lend, 0x8a27\u{2026}5d19")
        XCTAssertEqual(el("plan.mosaic").value as? String,
                       "Step 1 of 2: Let Morpho take 50 USDC, done. Step 2 of 2: Lend 50 USDC, done")
        XCTAssertFalse(el("plan.status").exists)
        // A quiet Close, and the sheet goes.
        XCTAssertTrue(app.buttons["plan.close"].isEnabled)
        app.buttons["plan.done.close"].tap()
        XCTAssertFalse(el("plan.sheet").waitForExistence(timeout: 3))
    }

    /// With VoiceOver the control is an ordinary button named "Sign": one plain activation
    /// signs. (`-planPlainSign YES` gives the same button without VoiceOver running.)
    func testThePlainButtonSignsOnOneActivation() {
        launch("ready", ["-planPlainSign", "YES"])
        let sign = app.buttons["plan.sign"]
        XCTAssertTrue(sign.waitForExistence(timeout: 20))
        XCTAssertEqual(sign.label, "Sign")
        sign.tap()
        XCTAssertTrue(el("plan.done").waitForExistence(timeout: 15))
        XCTAssertEqual(el("plan.hash.0").label, "Wrap, 0x3f1c\u{2026}e1c4")
        XCTAssertFalse(el("plan.hash.1").exists)
    }

    // MARK: In flight

    /// Face ID is up: one line where the button was.
    func testConfirmingShowsOneLine() {
        launch("confirming")
        XCTAssertTrue(el("plan.status").waitForExistence(timeout: 20))
        XCTAssertEqual(el("plan.status").label, "Confirm with Face ID")
        XCTAssertFalse(el("plan.sign").exists)
    }

    /// A step in flight: the line says what is happening, the mosaic says which tile is in
    /// hand, and neither Close nor a swipe takes the sheet away.
    func testAStepInFlightCannotBeLeft() {
        launch("working")
        XCTAssertTrue(el("plan.status").waitForExistence(timeout: 20))
        XCTAssertEqual(el("plan.status").label, "Waiting for Base")
        XCTAssertEqual(el("plan.mosaic").value as? String,
                       "Step 1 of 2: Let Morpho take 50 USDC, done. Step 2 of 2: Lend 50 USDC, in hand")
        XCTAssertFalse(el("plan.sign").exists)
        XCTAssertFalse(app.buttons["plan.close"].isEnabled)
        app.buttons["plan.close"].tap()
        el("plan.line").swipeDown(velocity: .fast)
        XCTAssertTrue(el("plan.status").waitForExistence(timeout: 2))
        XCTAssertTrue(el("plan.sheet").exists)
    }

    // MARK: Done, refused, failed

    func testDoneIsTheReceipt() {
        launch("done")
        XCTAssertTrue(el("plan.done").waitForExistence(timeout: 20))
        XCTAssertTrue(el("plan.hash.0").exists)
        XCTAssertTrue(el("plan.hash.1").exists)
        XCTAssertFalse(el("plan.sign").exists)
        XCTAssertFalse(el("plan.checks").exists)
        XCTAssertTrue(app.buttons["plan.done.close"].exists)
    }

    /// Not logged in: the refusal's sentence and one way on, the app's own door to log in.
    func testRefusedForNoWalletOffersLogIn() {
        launch("refused", wallet: "signedout")
        XCTAssertTrue(el("plan.refused").waitForExistence(timeout: 20))
        XCTAssertEqual(el("plan.refused").label, "Log in to your wallet first.")
        XCTAssertEqual(el("plan.words").label, "You asked: lend 50 usdc on morpho")
        XCTAssertTrue(app.buttons["plan.login"].exists)
        XCTAssertFalse(el("plan.sign").exists)
        XCTAssertFalse(el("plan.mosaic").exists)
    }

    /// Offline: "Try again" makes the plan from the wish again, and it comes up ready.
    func testRefusedOfflineTriesAgain() {
        launch("refusedOffline")
        XCTAssertTrue(el("plan.refused").waitForExistence(timeout: 20))
        XCTAssertTrue(el("plan.refused").label.hasPrefix("The app could not read your wallet on Base just now."))
        app.buttons["plan.retry"].tap()
        XCTAssertTrue(el("plan.sign").waitForExistence(timeout: 8))
        XCTAssertFalse(el("plan.refused").exists)
    }

    /// Nothing the card can do: the sentence and Close. Never a dead end.
    func testRefusedWithNoWayOnOffersClose() {
        launch("refusedClose")
        XCTAssertTrue(el("plan.refused").waitForExistence(timeout: 20))
        XCTAssertEqual(el("plan.refused").label, "This version of the app cannot do that itself yet.")
        XCTAssertFalse(app.buttons["plan.retry"].exists)
        XCTAssertFalse(app.buttons["plan.login"].exists)
        app.buttons["plan.refused.close"].tap()
        XCTAssertFalse(el("plan.sheet").waitForExistence(timeout: 3))
    }

    /// A failure that cannot be retried: its two sentences as written, the hash of the step
    /// that did go through, and no "Try again".
    func testFailedShowsBothSentencesAndWhatWentThrough() {
        launch("failed")
        XCTAssertTrue(el("plan.failed").waitForExistence(timeout: 20))
        XCTAssertEqual(el("plan.failed").label, "Base did not confirm the lend in time.")
        XCTAssertEqual(el("plan.failed.money").label,
                       "The approval went through and nothing else was sent. Your 50 USDC is still in your wallet.")
        XCTAssertEqual(el("plan.hash.0").label, "Approval, 0x3f1c\u{2026}e1c4")
        XCTAssertFalse(el("plan.hash.1").exists)
        XCTAssertEqual(el("plan.mosaic").value as? String,
                       "Step 1 of 2: Let Morpho take 50 USDC, done. Step 2 of 2: Lend 50 USDC, stopped")
        XCTAssertFalse(app.buttons["plan.retry"].exists)
        XCTAssertFalse(el("plan.sign").exists)
        XCTAssertTrue(app.buttons["plan.failed.close"].exists)
    }

    /// A failure that can be retried: "Try again" makes the plan again and shows it. The
    /// person holds again; nothing is signed by the tap.
    func testFailedRetryMakesThePlanAgainAndWaitsForTheHold() {
        launch("failedRetry")
        XCTAssertTrue(el("plan.failed").waitForExistence(timeout: 20))
        XCTAssertEqual(el("plan.failed.money").label, "Nothing was sent.")
        app.buttons["plan.retry"].tap()
        XCTAssertTrue(el("plan.sign").waitForExistence(timeout: 8))
        XCTAssertFalse(el("plan.failed").exists)
        XCTAssertFalse(el("plan.status").exists)
        XCTAssertFalse(el("plan.done").exists)
    }

    /// Making: the words are already there, and no button yet.
    func testMakingShowsTheWordsAndNoButton() {
        launch("making")
        XCTAssertTrue(el("plan.making").waitForExistence(timeout: 20))
        XCTAssertEqual(el("plan.words").label, "You asked: lend 50 usdc on morpho")
        XCTAssertEqual(el("plan.line").label, "Lend 50 USDC on Morpho")
        XCTAssertFalse(el("plan.sign").exists)
        XCTAssertFalse(el("plan.checks").exists)
    }

    // MARK: A real plan (the real recipes and the real door, on a stand-in wallet)

    /// `-planWish`: no demo plan. The phone's own recipe builds the lend, the door reads it
    /// back, and the card shows the door's sentence. A stand-in wallet reads no network.
    func testARealLendOnAStandInWalletComesUpReady() {
        app.launchForTest(["-walletPreview", "ready", "-planWish", "supply morpho USDC 50"])
        XCTAssertTrue(el("plan.sheet").waitForExistence(timeout: 20))
        XCTAssertTrue(el("plan.sign").waitForExistence(timeout: 10))
        XCTAssertEqual(el("plan.line").label, "Lend 50 USDC on Morpho")
        XCTAssertEqual(el("plan.leaves").label, "Leaves, 50 USDC")
        XCTAssertEqual(el("plan.arrives").label, "Arrives, 50 USDC in Morpho")
        XCTAssertTrue(el("plan.checks").label.hasSuffix("checks passed on this iPhone"))
        // An approval, then the lend: two tiles, one signature.
        XCTAssertTrue((el("plan.mosaic").value as? String ?? "").hasPrefix("Step 1 of 2: "))
        // The phone composed the sentence, so it is written once.
        XCTAssertFalse(el("plan.words").exists)
        XCTAssertFalse(el("plan.refused").exists)
    }

    /// A withdraw of everything: the line says "all your" (what the bytes carry), the rows
    /// carry the amount read from the chain, and there is no rate on a withdraw.
    func testARealWithdrawOfEverythingShowsTheAmountFromTheChain() {
        app.launchForTest(["-walletPreview", "ready", "-planWish", "withdraw morpho USDC all", "-planPosition", "sample"])
        XCTAssertTrue(el("plan.sign").waitForExistence(timeout: 30))
        XCTAssertEqual(el("plan.line").label, "Withdraw all your USDC from Morpho")
        // The phone composed "Withdraw all my USDC from Morpho": its own sentence is not
        // written above the line that says the same thing (lane polish).
        XCTAssertFalse(el("plan.words").exists)
        XCTAssertEqual(el("plan.leaves").label, "Leaves, 50.25 USDC in Morpho")
        XCTAssertEqual(el("plan.arrives").label, "Arrives, 50.25 USDC")
        XCTAssertFalse(el("plan.rate").exists)
        // The chain already has the position: one step, no approval.
        XCTAssertTrue((el("plan.mosaic").value as? String ?? "").hasPrefix("Step 1 of 1: "))
    }

    /// With nothing in Morpho the recipe refuses in its own words, and the sheet offers Close.
    func testARealRefusalIsTheRecipesSentenceAndAWayOut() {
        app.launchForTest(["-walletPreview", "ready", "-planWish", "withdraw morpho USDC all"])
        XCTAssertTrue(el("plan.refused").waitForExistence(timeout: 30))
        XCTAssertFalse(el("plan.refused").label.isEmpty)
        XCTAssertFalse(el("plan.sign").exists)
        XCTAssertTrue(app.buttons["plan.refused.close"].exists)
    }

    /// The whole thing, real but for the wallet: the recipe's plan, the door, the runner's
    /// stand-in run (`-planRun ok`, which sends nothing), one hold, both steps, the receipt.
    func testARealLendRunsToDoneOnAStandInWithOneHold() {
        app.launchForTest(["-walletPreview", "ready", "-planWish", "supply morpho USDC 50", "-planRun", "ok"])
        let sign = el("plan.sign")
        XCTAssertTrue(sign.waitForExistence(timeout: 30))
        // A stand-in's run sends nothing, and the sheet says so.
        XCTAssertTrue(el("plan.demoBand").exists)
        // (The stand-in's run is about a second a step: it can be over before the press
        // has been let go, so the line in between is asserted on the demo, not here.)
        sign.press(forDuration: 1.3)
        XCTAssertTrue(el("plan.done").waitForExistence(timeout: 40))
        XCTAssertTrue(el("plan.hash.0").exists)
        XCTAssertTrue(el("plan.hash.1").exists)
        XCTAssertFalse(el("plan.hash.2").exists)
        XCTAssertEqual(el("plan.line").label, "Lend 50 USDC on Morpho")
        XCTAssertTrue((el("plan.mosaic").value as? String ?? "").hasSuffix(", done"))
        XCTAssertTrue(app.buttons["plan.close"].isEnabled)
    }

    /// A lend from a wallet that holds only ETH (`-planFacts ethonly`): the phone puts a
    /// swap in front. Three tiles, the ETH in the Leaves row, the swap's fee, one hold.
    func testALendFromAWalletWithOnlyEthIsOnePlanWithASwapInFront() {
        app.launchForTest(["-walletPreview", "ready", "-planFacts", "ethonly", "-planWish", "supply morpho USDC 1", "-planRun", "ok"])
        let sign = el("plan.sign")
        XCTAssertTrue(sign.waitForExistence(timeout: 30))
        XCTAssertEqual(el("plan.line").label, "Swap 0.000403 ETH, then lend 1 USDC on Morpho")
        XCTAssertEqual(el("plan.leaves").label, "Leaves, 0.000403 ETH")
        XCTAssertEqual(el("plan.arrives").label, "Arrives, 1 USDC in Morpho")
        XCTAssertEqual(el("plan.fee").label, "Fee, 0.20% of the swap")
        XCTAssertTrue((el("plan.mosaic").value as? String ?? "").hasPrefix("Step 1 of 3: Swap 0.000403 ETH for at least 1 USDC"))
        XCTAssertFalse(el("plan.refused").exists)
        sign.press(forDuration: 1.3)
        XCTAssertTrue(el("plan.done").waitForExistence(timeout: 40))
        XCTAssertTrue(el("plan.hash.2").exists)
        XCTAssertFalse(el("plan.hash.3").exists)
    }

    /// A plan with no swap has no Fee row: the card at rest is as it was.
    func testALendWithEnoughOfTheTokenHasNoFeeRow() {
        app.launchForTest(["-walletPreview", "ready", "-planWish", "supply morpho USDC 1"])
        XCTAssertTrue(el("plan.sign").waitForExistence(timeout: 30))
        XCTAssertEqual(el("plan.leaves").label, "Leaves, 1 USDC")
        XCTAssertFalse(el("plan.fee").exists)
    }

    /// Short of the token with no ETH to swap for it: both are said, and there is a way out.
    func testShortOfTheTokenWithNoEthSaysBoth() {
        app.launchForTest(["-walletPreview", "ready", "-planFacts", "empty", "-planWish", "supply morpho USDC 1"])
        XCTAssertTrue(el("plan.refused").waitForExistence(timeout: 30))
        XCTAssertEqual(el("plan.refused").label, "You are short 1 USDC in your wallet on Base, and there is not enough ETH there to swap for it.")
        XCTAssertFalse(el("plan.sign").exists)
    }

    /// A step Base rejects: the runner's own two sentences, and the tile it stopped on.
    func testARealRunThatIsRejectedShowsTheRunnersSentences() {
        app.launchForTest(["-walletPreview", "ready", "-planWish", "wrap weth ETH 0.01", "-planRun", "revert"])
        let sign = el("plan.sign")
        XCTAssertTrue(sign.waitForExistence(timeout: 30))
        sign.press(forDuration: 1.3)
        XCTAssertTrue(el("plan.failed").waitForExistence(timeout: 40))
        XCTAssertFalse(el("plan.failed").label.isEmpty)
        XCTAssertFalse(el("plan.failed.money").label.isEmpty)
        XCTAssertFalse(el("plan.done").exists)
        XCTAssertFalse(el("plan.sign").exists)
        XCTAssertTrue((el("plan.mosaic").value as? String ?? "").hasSuffix(", stopped"))
    }

    // MARK: The bare card, as it sits in a conversation

    /// The card by itself runs in place, becomes the receipt, and tells its host once.
    func testTheBareCardRunsInPlaceAndCallsOnDone() {
        launch("ready", ["-planDemoInline", "YES"])
        XCTAssertTrue(el("plan.card").waitForExistence(timeout: 20))
        XCTAssertFalse(el("plan.sheet").exists)
        XCTAssertFalse(el("plan.demo.onDone").exists)
        let sign = el("plan.sign")
        XCTAssertTrue(sign.waitForExistence(timeout: 5))
        sign.press(forDuration: 1.3)
        XCTAssertTrue(el("plan.done").waitForExistence(timeout: 15))
        XCTAssertEqual(el("plan.demo.onDone").label, "onDone: 1")
        // In a conversation there is no Close: the card stands as the answer.
        XCTAssertFalse(app.buttons["plan.done.close"].exists)
    }

    /// The largest text size: the button and the checks are still there and can be reached.
    func testTheLargestTextStillFits() {
        launch("ready2", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        XCTAssertTrue(el("plan.sheet").waitForExistence(timeout: 20))
        XCTAssertTrue(el("plan.line").exists)
        let sign = el("plan.sign")
        if !sign.isHittable { el("plan.line").swipeUp() }
        XCTAssertTrue(sign.waitForExistence(timeout: 5))
        XCTAssertTrue(sign.isHittable)
        XCTAssertGreaterThanOrEqual(sign.frame.height, 44)
        XCTAssertGreaterThanOrEqual(el("plan.checks").frame.height, 44)
        // Nothing runs off the side of the screen.
        XCTAssertLessThanOrEqual(sign.frame.maxX, app.frame.maxX)
        XCTAssertLessThanOrEqual(el("plan.arrives").frame.maxX, app.frame.maxX)
    }
}
