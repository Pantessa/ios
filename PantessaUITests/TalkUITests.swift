import XCTest

/// Squad ios-seamless, lane talk. The Talk screen alone (`-talk "<question>"`), answering
/// from fixed answers (`-talkFixture <name>`). Nothing is sent to the site, nothing is
/// signed, and the harness records where a button would lead instead of leaving the app.
final class TalkUITests: XCTestCase {
    private let base = ["-walletPreview", "ready", "-talkDelay", "0.3"]

    override func setUp() { continueAfterFailure = false }

    private func launch(_ question: String, fixture: String, _ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchForTest(base + ["-talk", question, "-talkFixture", fixture] + extra)
        XCTAssertTrue(app.staticTexts["talk.asked"].waitForExistence(timeout: 15))
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func probe(_ app: XCUIApplication, _ id: String) -> String {
        element(app, id).label
    }

    func testAQuestionIsAnsweredInTheApp() {
        let app = launch("What does Lido do with my ETH?", fixture: "reply")
        XCTAssertEqual(app.staticTexts["talk.asked"].label, "You asked: What does Lido do with my ETH?")
        let answer = element(app, "talk.answer")
        XCTAssertTrue(answer.waitForExistence(timeout: 5))
        XCTAssertTrue(answer.label.hasPrefix("Pantessa: Lido stakes ETH for you"))
        // The marks of the starting apps are at the head; nothing offers the site.
        XCTAssertEqual(element(app, "talk.apps").label, "Apps on: Uniswap, CoW Swap, Aave")
        XCTAssertFalse(app.buttons["talk.continue"].exists)
        // What left the screen: the words and the apps' slugs. No address was connected.
        let sent = probe(app, "talk-probe-sent")
        XCTAssertTrue(sent.contains("\"message\":\"What does Lido do with my ETH?\""))
        XCTAssertTrue(sent.contains("uniswap-free"))
        XCTAssertFalse(sent.contains("walletAddress"))
        XCTAssertFalse(sent.contains("yfa_"))
    }

    func testTheNextQuestionIsAskedFromTheField() {
        let app = launch("What does Lido do with my ETH?", fixture: "reply")
        XCTAssertTrue(element(app, "talk.answer").waitForExistence(timeout: 5))
        let send = app.buttons["talk.send"]
        XCTAssertFalse(send.isEnabled)
        let field = element(app, "talk.field")
        field.tap()
        field.typeText("How long does a withdrawal take?")
        XCTAssertTrue(send.isEnabled)
        send.tap()
        let asked = app.staticTexts.matching(identifier: "talk.asked")
        XCTAssertTrue(asked.element(boundBy: 1).waitForExistence(timeout: 5))
        XCTAssertEqual(asked.element(boundBy: 1).label, "You asked: How long does a withdrawal take?")
        let answers = app.descendants(matching: .any).matching(identifier: "talk.answer")
        XCTAssertTrue(answers.element(boundBy: 1).waitForExistence(timeout: 5))
        XCTAssertTrue(answers.element(boundBy: 1).label.contains("one to five days"))
        // The field is empty again (an empty field reads as nothing or as its placeholder).
        XCTAssertTrue(["", "Ask the next thing"].contains(field.value as? String ?? ""))
        // The second turn carried the first as history.
        XCTAssertTrue(probe(app, "talk-probe-sent").contains("\"role\":\"assistant\""))
    }

    func testAChoiceUnderAnAnswerIsSentAsTheNextQuestion() {
        let app = launch("Show the open Aave proposals", fixture: "clarify")
        let first = app.buttons["talk.clarify.0"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        // A choice says what pressing it sends.
        XCTAssertEqual(first.label, "Aave DAO. Asks: Show the open proposals for Aave DAO on Snapshot")
        XCTAssertEqual(app.buttons["talk.clarify.2"].label, "Aavegotchi")
        first.tap()
        let asked = app.staticTexts.matching(identifier: "talk.asked")
        XCTAssertTrue(asked.element(boundBy: 1).waitForExistence(timeout: 5))
        XCTAssertEqual(asked.element(boundBy: 1).label, "You asked: Show the open proposals for Aave DAO on Snapshot")
        // The old choices are gone once the conversation has moved on.
        XCTAssertFalse(app.buttons["talk.clarify.0"].waitForExistence(timeout: 1))
    }

    func testAnAnswerWithSomethingToSignOffersTheSiteAndSignsNothing() {
        let app = launch("Swap 5 USDC for ETH on Base", fixture: "sign")
        let card = element(app, "talk.site")
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        // Squad ios-plan: the card no longer says "This iPhone does not sign it". This
        // answer's transaction is not one the phone's recipes read and its `buildPath` is
        // not in the phone's table, so no app is named and it is finished on the site.
        XCTAssertTrue(card.label.contains("This is finished on pantessa.com"), card.label)
        XCTAssertTrue(card.label.contains("You sign there, in your own wallet"), card.label)
        XCTAssertFalse(element(app, "talk.plan").exists)
        XCTAssertEqual(probe(app, "talk-probe-opened"), "opened=nil")
        app.buttons["talk.continue"].tap()
        let opened = probe(app, "talk-probe-opened")
        XCTAssertTrue(opened.hasPrefix("opened=https://www.pantessa.com/chat?prompt=Swap"), opened)
        // No trade sheet, no review, no Face ID question came up.
        XCTAssertFalse(app.buttons["trade.confirm"].exists)
        XCTAssertFalse(app.buttons["send.confirm"].exists)
    }

    func testAChartInAnAnswerIsOneRowThatAsksForTheChart() {
        let app = launch("Show me ETH", fixture: "chart")
        let row = app.buttons["talk.chart"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertEqual(row.label, "Open the ETH chart")
        XCTAssertEqual(probe(app, "talk-probe-chart"), "chart=nil")
        row.tap()
        XCTAssertEqual(probe(app, "talk-probe-chart"), "chart=ETH")
    }

    func testOfflineIsAStateWithAWayBack() {
        let app = launch("What does Lido do with my ETH?", fixture: "offline")
        let failed = element(app, "talk.failed")
        XCTAssertTrue(failed.waitForExistence(timeout: 5))
        XCTAssertTrue(failed.label.contains("You are offline"))
        // The site's own page stays one tap away when the chat is not answering.
        XCTAssertTrue(app.buttons["talk.failed.continue"].exists)
        app.buttons["talk.retry"].tap()
        let answer = element(app, "talk.answer")
        XCTAssertTrue(answer.waitForExistence(timeout: 5))
        XCTAssertTrue(answer.label.contains("Back online"))
        XCTAssertFalse(app.buttons["talk.retry"].exists)
    }

    func testAPasteWithLineBreaksWaitsAndARecoveryPhraseIsNotSent() {
        let app = launch("What does Lido do with my ETH?", fixture: "reply")
        XCTAssertTrue(element(app, "talk.answer").waitForExistence(timeout: 5))
        let field = element(app, "talk.field")
        field.tap()
        // Twelve words from the standard list's own published test phrase (nobody's
        // wallet), pasted one per line with a line break at the end. The prompt's check
        // (`AskSecret`) looks for words from that list; the older narrow one refuses them too.
        UIPasteboard.general.string = "legal\nwinner\nthank\nyear\nwave\nsausage\nworth\nuseful\nlegal\nwinner\nthank\nyellow\n"
        field.press(forDuration: 1.2)
        let paste = app.menuItems["Paste"]
        XCTAssertTrue(paste.waitForExistence(timeout: 5))
        paste.tap()
        // Nothing was sent by the paste: still one question on screen.
        let asked = app.staticTexts.matching(identifier: "talk.asked")
        XCTAssertFalse(asked.element(boundBy: 1).waitForExistence(timeout: 2))
        XCTAssertTrue((field.value as? String ?? "").hasPrefix("legal winner thank"))
        // Pressing Send does not send it either, and says why.
        app.buttons["talk.send"].tap()
        let notice = app.staticTexts["talk.notice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        XCTAssertTrue(notice.label.contains("recovery phrase"))
        XCTAssertFalse(asked.element(boundBy: 1).exists)
        XCTAssertFalse(probe(app, "talk-probe-sent").contains("legal"))
    }

    func testTheHourlyLimitIsSaidPlainly() {
        let app = launch("What does Lido do with my ETH?", fixture: "rate")
        let limit = element(app, "talk.limit")
        XCTAssertTrue(limit.waitForExistence(timeout: 5))
        XCTAssertTrue(limit.label.contains("That is a lot of questions in one hour"))
        // The site's own words for its own page are not shown.
        XCTAssertFalse(element(app, "talk.answer").exists)
        XCTAssertTrue(app.buttons["talk.continue"].exists)
    }

    func testAHostileAnswerIsOnlyText() {
        let app = launch("What is this?", fixture: "hostile")
        let answer = element(app, "talk.answer")
        XCTAssertTrue(answer.waitForExistence(timeout: 5))
        XCTAssertFalse(answer.label.contains("evil.example/claim"))
        XCTAssertEqual(app.links.count, 0)
        XCTAssertEqual(app.images.matching(NSPredicate(format: "identifier BEGINSWITH 'talk'")).count, 0)
        XCTAssertEqual(app.webViews.count, 0)
        XCTAssertFalse(app.buttons["talk.chart"].exists)
        XCTAssertFalse(element(app, "talk.added").exists)
        // The choice that asked to send to an address is not offered, nor the card payment.
        XCTAssertFalse(app.buttons["talk.clarify.0"].exists)
        // Nothing opened by itself.
        XCTAssertEqual(probe(app, "talk-probe-opened"), "opened=nil")
        XCTAssertEqual(probe(app, "talk-probe-chart"), "chart=nil")
    }

    func testAppsTheSiteSwitchedOnJoinTheHead() {
        let app = launch("How does Aave pay?", fixture: "added", ["-talkApps", "uniswap"])
        XCTAssertTrue(element(app, "talk.added").waitForExistence(timeout: 5))
        XCTAssertEqual(element(app, "talk.added").label, "Switched on: Aave, Morpho")
        XCTAssertEqual(element(app, "talk.apps").label, "Apps on: Uniswap, Aave, Morpho")
    }

    // MARK: Squad ios-plan: a plan in the conversation, and the hand-off card

    /// The harness with the stand-in wallet signed in (`-planTalkWallet YES`): a wish is
    /// read only for the address the turn sent. The wallet talks to nothing and signs nothing.
    private let withWallet = ["-planTalkWallet", "YES"]

    func testAnAnswerThePhoneCanDoItselfIsAPlanInTheConversation() {
        let app = launch("I want my ETH as WETH", fixture: "wrap", withWallet)
        let plan = element(app, "talk.plan")
        XCTAssertTrue(plan.waitForExistence(timeout: 8))
        // The phone's own card stands in for the site's words and for the hand-off card.
        XCTAssertFalse(element(app, "talk.answer").exists)
        XCTAssertFalse(element(app, "talk.site").exists)
        XCTAssertFalse(app.buttons["talk.continue"].exists)
        // The site's words for its own transaction are nowhere on the screen.
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'checked and ready'")).count, 0)
        // The turn carried the stand-in wallet's address, to the fixture only.
        XCTAssertTrue(probe(app, "talk-probe-sent").contains("walletAddress"))
        XCTAssertEqual(probe(app, "talk-probe-opened"), "opened=nil")
        // The conversation goes on under the card.
        let field = element(app, "talk.field")
        field.tap()
        field.typeText("What is WETH for?")
        app.buttons["talk.send"].tap()
        let answers = app.descendants(matching: .any).matching(identifier: "talk.answer")
        XCTAssertTrue(answers.firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(plan.exists)
    }

    func testAnApprovalAndALendAreOnePlanInTheConversation() {
        let app = launch("put my idle dollars to work", fixture: "lend", withWallet)
        XCTAssertTrue(element(app, "talk.plan").waitForExistence(timeout: 8))
        XCTAssertFalse(element(app, "talk.answer").exists)
        XCTAssertFalse(element(app, "talk.site").exists)
        XCTAssertFalse(app.buttons["talk.continue"].exists)
    }

    /// A stand-in launch signs with parts that talk to nothing (`-planRun`): the real
    /// runner and the real door, and nothing is sent.
    func testAPlanSignedInTheConversationHoldsTheScreenThenStaysAsTheReceipt() {
        let app = launch("put my idle dollars to work", fixture: "lend", withWallet + ["-planRun", "slow"])
        let sign = element(app, "plan.sign")
        XCTAssertTrue(sign.waitForExistence(timeout: 20))
        // Loose words are not the plan's words: the card's line is the phone's own sentence.
        XCTAssertEqual(element(app, "plan.line").label, "Lend 120 USDC on Morpho")
        sign.press(forDuration: 1.3)
        XCTAssertTrue(element(app, "plan.status").waitForExistence(timeout: 3))
        // Security L9: Close while the plan is signing closes nothing, and one line says why.
        app.buttons["talk.close"].tap()
        let held = app.staticTexts["talk.signing"]
        XCTAssertTrue(held.waitForExistence(timeout: 2))
        XCTAssertTrue(element(app, "talk.plan").exists)
        keep("talk-plan-signing-dark.png")
        let done = element(app, "plan.done")
        XCTAssertTrue(done.waitForExistence(timeout: 30))
        // Landed: the line goes, the card stays as the receipt, and the conversation goes on.
        XCTAssertTrue(held.waitForNonExistence(timeout: 3))
        keep("talk-plan-receipt-dark.png")
        let field = element(app, "talk.field")
        field.tap()
        field.typeText("How do I take it back?")
        app.buttons["talk.send"].tap()
        XCTAssertTrue(element(app, "talk.answer").waitForExistence(timeout: 5))
        XCTAssertTrue(done.exists)
        XCTAssertEqual(probe(app, "talk-probe-opened"), "opened=nil")
    }

    /// `TEST_RUNNER_TALK_SHOT_DIR=<folder> xcodebuild test …` keeps a picture of the screen
    /// in that folder. Without it, nothing is written.
    private func keep(_ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["TALK_SHOT_DIR"], !folder.isEmpty else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name))
    }

    func testWithNoWalletTheSameAnswerIsAHandOff() {
        // No address left with the turn, so nothing is read into a wish.
        let app = launch("I want my ETH as WETH", fixture: "wrap")
        let card = element(app, "talk.site")
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(card.label.contains("This wrap is finished on pantessa.com"), card.label)
        XCTAssertFalse(element(app, "talk.plan").exists)
        XCTAssertFalse(probe(app, "talk-probe-sent").contains("walletAddress"))
    }

    func testAHandOffNamesTheAppInThePhonesOwnWords() {
        let app = launch("Supply 100 USDC to Aave", fixture: "aave", withWallet)
        let card = element(app, "talk.site")
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        XCTAssertEqual(card.label, "Aave is finished on pantessa.com, pantessa.com opens with your words typed in. You sign there, in your own wallet.")
        XCTAssertFalse(element(app, "talk.plan").exists)
        // Neither the site's summary nor its step titles are on the card.
        XCTAssertFalse(card.label.contains("Approve USDC"))
        XCTAssertFalse(card.label.contains("Supply 100 USDC to Aave"))
        // The one button carries the words the person typed, and nothing was opened before it.
        XCTAssertEqual(probe(app, "talk-probe-opened"), "opened=nil")
        app.buttons["talk.continue"].tap()
        let opened = probe(app, "talk-probe-opened")
        XCTAssertTrue(opened.hasPrefix("opened=https://www.pantessa.com/chat?prompt=Supply%20100%20USDC%20to%20Aave"), opened)
        XCTAssertFalse(app.buttons["trade.confirm"].exists)
        XCTAssertFalse(app.buttons["send.confirm"].exists)
    }

    func testAChainWithAStepTheRecipesDoNotReadIsAHandOff() {
        let app = launch("Swap 25 USDC for ETH", fixture: "unread", withWallet)
        let card = element(app, "talk.site")
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        XCTAssertTrue(card.label.hasPrefix("Uniswap is finished on pantessa.com"), card.label)
        XCTAssertFalse(element(app, "talk.plan").exists)
        XCTAssertTrue(app.buttons["talk.continue"].exists)
    }
}
