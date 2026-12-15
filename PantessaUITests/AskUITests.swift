import XCTest

/// Ask (2026-12-01): the prompt. Only stand-ins are driven (`-walletPreview`, `-tradeDemo`,
/// `-sendDemo`: fixtures and `MockSigner`). No real wallet, no network send.
final class AskUITests: XCTestCase {
    private let app = XCUIApplication()
    /// `-talkFixture reply`: a question is answered by lane talk's fixed answer, which talks
    /// to nothing. No test here sends a word to the site's chat.
    /// `-askRecents none`: the prompt's recent sentences start empty and are not written to
    /// the simulator, so every launch shows the same prompt. It stays LAST: one test
    /// replaces it.
    private let wallet = ["-walletPreview", "ready", "-demoLinks", "YES", "-walletBalances", "sample",
                          "-talkFixture", "reply", "-askRecents", "none"]

    /// The answer in the app (`TalkScreen`, lane talk), whatever kind of element it is.
    private var answer: XCUIElement { app.descendants(matching: .any)["talk-screen"].firstMatch }

    /// Closes the answer: with Talk's own way out, or (a Talk with none) by pulling the sheet down.
    private func closeAnswer() {
        let close = app.buttons["talk.close"]
        if close.exists { close.tap() } else { answer.swipeDown(velocity: .fast) }
    }

    private var field: XCUIElement {
        let field = app.textFields["ask.field"]
        return field.exists ? field : app.textViews["ask.field"]
    }

    private func waitForPrompt(_ timeout: TimeInterval = 15) {
        XCTAssertTrue(app.textFields["ask.field"].waitForExistence(timeout: timeout) || app.textViews["ask.field"].waitForExistence(timeout: 2))
    }

    /// Launches with the prompt open and nothing typed. It asks the router (`-askRoute ""`)
    /// instead of tapping an icon, so it holds on a Markets that shows no Ask icon.
    private func launchOnABlankPrompt(_ arguments: [String]? = nil) {
        app.launchForTest((arguments ?? wallet) + ["-askRoute", ""])
        waitForPrompt()
    }

    /// The app is back in front with no sheet over it: the tab bar can be pressed.
    private func waitForTheApp(_ timeout: TimeInterval = 5) {
        XCTAssertTrue(app.tabBars.buttons["Wallet"].waitForExistence(timeout: timeout))
        let hittable = NSPredicate(format: "isHittable == true")
        expectation(for: hittable, evaluatedWith: app.tabBars.buttons["Wallet"])
        waitForExpectations(timeout: timeout)
    }

    override func setUpWithError() throws { continueAfterFailure = false }

    /// Was `testSwitchOffHasNoAskIcon`. One app (2026-12-08): Ask is there with nobody
    /// logged in and no development argument, and `-wallet NO` (now ignored) does not take
    /// it away. Looked for on the Wallet tab, whose icon no lane removes. `-walletPreview
    /// signedout` is the squad's rule for every launch: the wallet talks to nothing.
    func testAPlainLaunchHasTheAskIcon() {
        app.launchForTest(["-walletPreview", "signedout", "-tab", "wallet", "-askRecents", "none"])
        XCTAssertTrue(app.buttons["ask-button"].waitForExistence(timeout: 15))
        app.terminate()
        app.launchForTest(["-wallet", "NO", "-walletPreview", "signedout", "-tab", "wallet", "-askRecents", "none"])
        XCTAssertTrue(app.buttons["ask-button"].waitForExistence(timeout: 15))
        app.buttons["ask-button"].tap()
        waitForPrompt(5)
    }

    /// The icon on the Wallet tab opens the prompt, and the X closes it. (Markets asks from
    /// its own bar since squad ios-seamless, so this test does not need an icon there.)
    func testTheIconOpensThePrompt() {
        app.launchForTest(wallet + ["-tab", "wallet"])
        XCTAssertTrue(app.buttons["ask-button"].waitForExistence(timeout: 15))
        app.buttons["ask-button"].tap()
        waitForPrompt(5)
        XCTAssertFalse(app.buttons["ask.go"].isEnabled)
        field.typeText("chart BTC")
        XCTAssertTrue(app.buttons["ask.go"].isEnabled)
        app.buttons["ask.close"].tap()
        waitForTheApp()
        XCTAssertFalse(field.exists)
        XCTAssertTrue(app.buttons["ask-button"].exists)
    }

    /// A sentence the phone cannot run itself is answered in the app (squad ios-seamless):
    /// the prompt's sheet becomes the answer. The site is not opened.
    func testWhatThePhoneCannotRunIsAnsweredInTheApp() {
        app.launchForTest(wallet + ["-ask", "Buy $10 of AAPL", "-askGo", "YES"])
        XCTAssertTrue(answer.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["ask.go"].exists)
        XCTAssertFalse(field.exists)
        sleep(2)
        XCTAssertEqual(app.state, .runningForeground)
        closeAnswer()
        waitForTheApp()
        XCTAssertFalse(answer.waitForExistence(timeout: 2))
    }

    /// A swap sentence opens the trade sheet already on its review (the demo, behind the band).
    func testASwapSentenceOpensTheTradeReview() {
        app.launchForTest(wallet + ["-ask", "buy $5 of ETH", "-askGo", "YES", "-tradeDemo", "entry"])
        XCTAssertTrue(app.staticTexts["trade.demoBand"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Allow the Uniswap router to take exactly 5 USDC"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["trade.continue"].exists)
    }

    /// A send sentence opens the send sheet on its review; nothing is sent until Face ID.
    func testASendSentenceOpensTheSendReview() {
        app.launchForTest(wallet + ["-ask", "send 5 USDC to 0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed", "-askGo", "YES", "-sendDemo", "entry"])
        XCTAssertTrue(app.staticTexts["send.demoBand"].waitForExistence(timeout: 20))
        XCTAssertEqual(app.staticTexts["send.review.amount"].label, "5 USDC")
        XCTAssertEqual(app.staticTexts["send.review.recipient"].label, "0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed")
        XCTAssertTrue(app.buttons["send.confirm"].exists)
    }

    func testAMistypedAddressIsCaughtInThePrompt() {
        app.launchForTest(wallet + ["-ask", "send 5 USDC to 0x5aaeb6053F3E94C9b9A09f33669435E7Ef1BeAed", "-askGo", "YES"])
        XCTAssertTrue(app.staticTexts["ask.problem"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.staticTexts["ask.problem"].label, "A letter in that address is off. Copy it again from where it came from.")
    }

    // MARK: Squad ios-act (2026-12-01)

    /// The line under the field reads the sentence back before Go is pressed, and follows
    /// the words as they change.
    func testTheLineSaysWhatGoWillDoBeforeGo() {
        app.launchForTest(wallet + ["-ask", "swap $1.32 worth of ETH to USDC on base", "-tradeDemo", "entry"])
        waitForPrompt()
        XCTAssertEqual(app.staticTexts["ask.reading"].label, "Sell $1.32 of ETH for USDC on Base.")
        XCTAssertEqual(app.staticTexts["ask.reading.detail"].label, "You review it before anything is signed.")
        // Nothing ran: the prompt is still open and no trade sheet is.
        XCTAssertFalse(app.staticTexts["trade.demoBand"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["ask.go"].isEnabled)
        field.typeText(" on arbitrum")
        XCTAssertEqual(app.staticTexts["ask.reading"].label, "Pantessa answers this here.")
        // The stand-in wallet is connected, so its address goes with a question.
        XCTAssertEqual(app.staticTexts["ask.reading.detail"].label, "Go sends your words and your wallet address to Pantessa. Nothing is signed.")
    }

    /// With nothing typed there is no line, and an example only fills the field.
    func testAnExampleFillsTheFieldAndTheLineReadsIt() {
        launchOnABlankPrompt()
        XCTAssertFalse(app.staticTexts["ask.reading"].exists)
        app.buttons["Show me BTC"].tap()
        XCTAssertTrue(app.staticTexts["ask.reading"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["ask.reading"].label, "Opens the BTC chart.")
        // A screen of the app needs no second line (squad ios-seamless).
        XCTAssertFalse(app.staticTexts["ask.reading.detail"].exists)
        XCTAssertTrue(app.buttons["ask.go"].exists, "the example did not run")
    }

    /// A sentence that only goes somewhere: the prompt closes and Markets shows that chart.
    func testASentenceOpensAChart() {
        app.launchForTest(wallet + ["-tab", "wallet", "-ask", "show me BTC", "-askGo", "YES"])
        // The chart covers the tab bar: its own expand button and title say where we are.
        XCTAssertTrue(app.buttons["chart.expand"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["BTC"].exists || app.navigationBars["BTC"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["wallet-tab-total"].exists)
        XCTAssertFalse(field.exists)
    }

    /// "wallet" from Markets goes to the Wallet tab; the sentence is then kept as a recent
    /// one, and a tap on it types it back in without running it.
    func testASentenceOpensTheWalletAndIsRemembered() {
        app.launchForTest(wallet + ["-ask", "wallet", "-askGo", "YES"])
        XCTAssertTrue(app.staticTexts["wallet-tab-total"].waitForExistence(timeout: 20) || app.descendants(matching: .any)["wallet-tab-total"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.tabBars.buttons["Wallet"].isSelected)
        app.buttons["ask-button"].tap()
        waitForPrompt(5)
        XCTAssertTrue(app.staticTexts["Recent"].exists || app.staticTexts["RECENT"].exists)
        XCTAssertFalse(app.buttons["Buy $10 of AAPL"].exists)
        app.buttons["wallet"].tap()
        XCTAssertTrue(app.staticTexts["ask.reading"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["ask.reading"].label, "Opens your wallet.")
        XCTAssertTrue(app.buttons["ask.go"].exists)
    }

    /// "my address" goes to the Wallet tab (the tab opens Receive once it reads the router).
    func testReceiveGoesToTheWalletTab() {
        app.launchForTest(wallet + ["-ask", "my address", "-askGo", "YES"])
        XCTAssertTrue(app.tabBars.buttons["Wallet"].waitForExistence(timeout: 15))
        let selected = NSPredicate(format: "isSelected == true")
        expectation(for: selected, evaluatedWith: app.tabBars.buttons["Wallet"])
        waitForExpectations(timeout: 15)
        XCTAssertFalse(field.exists)
    }

    /// A request through the router TYPES the words into the prompt. It never runs them:
    /// a swap sentence sits in the field, the line reads it back, and no trade sheet opens.
    func testTheRouterTypesAndNeverRuns() {
        app.launchForTest(wallet + ["-askRoute", "sell $5 of ETH", "-tradeDemo", "entry"])
        waitForPrompt()
        XCTAssertEqual(field.value as? String, "sell $5 of ETH")
        XCTAssertEqual(app.staticTexts["ask.reading"].label, "Sell $5 of ETH for USDC on Base.")
        XCTAssertFalse(app.staticTexts["trade.demoBand"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["ask.go"].isEnabled)
    }

    /// The icon on screen answers the router: on the Wallet tab it is Wallet's own icon.
    /// Go then leaves for Markets, on that chart.
    func testTheRouterIsAnsweredOnTheWalletTab() {
        app.launchForTest(wallet + ["-tab", "wallet", "-askRoute", "chart ETH"])
        waitForPrompt()
        XCTAssertTrue(app.tabBars.buttons["Wallet"].isSelected)
        XCTAssertEqual(field.value as? String, "chart ETH")
        app.buttons["ask.go"].tap()
        XCTAssertTrue(app.buttons["chart.expand"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["ETH"].exists || app.navigationBars["ETH"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["wallet-tab-total"].exists)
    }

    /// Opened from a market's chart, the examples are about that market. On one the app
    /// cannot trade they are handed off, and the line says so.
    func testTheExamplesFitTheMarket() {
        app.launchForTest(wallet + ["-askContext", "market:AAPL"])
        waitForPrompt()
        XCTAssertTrue(app.buttons["Buy $10 of AAPL"].exists)
        XCTAssertTrue(app.buttons["Sell $10 of AAPL"].exists)
        XCTAssertFalse(app.buttons["Swap $5 of ETH to USDC"].exists)
        app.buttons["Sell $10 of AAPL"].tap()
        XCTAssertTrue(app.staticTexts["ask.reading"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["ask.reading"].label, "Pantessa answers this here.")
    }

    func testTheExamplesFitTheHolding() {
        app.launchForTest(wallet + ["-tab", "wallet", "-askContext", "holding:USDC:42161"])
        waitForPrompt()
        XCTAssertTrue(app.buttons["Swap 5 USDC to ETH on Arbitrum"].exists)
        XCTAssertFalse(app.buttons["Send 5 USDC to 0x\u{2026}"].exists)
    }

    /// Recent sentences replace "Try"; Clear brings the examples back.
    func testRecentSentencesReplaceTryAndCanBeCleared() {
        var arguments = wallet
        arguments.removeLast()
        launchOnABlankPrompt(arguments + ["Chart ETH|Buy $10 of NVDA|send 5 USDC to 0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed"])
        XCTAssertTrue(app.buttons["Chart ETH"].exists)
        XCTAssertTrue(app.buttons["Buy $10 of NVDA"].exists)
        XCTAssertFalse(app.buttons["Swap $5 of ETH to USDC"].exists)
        // A sentence with an address in it is never shown, even if it was stored.
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] '0x'")).count, 0)
        app.buttons["ask.recents.clear"].tap()
        XCTAssertTrue(app.buttons["Swap $5 of ETH to USDC"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Chart ETH"].exists)
    }

    /// A request made while Links is on screen is answered THERE: the person is not moved,
    /// the words are typed in, nothing runs. (`-tab links` is a tab before squad
    /// ios-seamless's shell and a page from the menu after it; the prompt rises over either.)
    func testARequestOnLinksIsAnsweredOnLinks() {
        app.launchForTest(wallet + ["-tab", "links", "-askRoute", "show me SOL", "-askRouteAfter", "3"])
        // Links is a page with its own bar (the shell) or the selected tab (before it).
        let links = { self.app.navigationBars["Links"].exists || self.app.tabBars.buttons["Links"].isSelected }
        XCTAssertTrue(app.navigationBars["Links"].waitForExistence(timeout: 10) || links())
        waitForPrompt(15)
        XCTAssertEqual(field.value as? String, "show me SOL")
        XCTAssertEqual(app.staticTexts["ask.reading"].label, "Opens the SOL chart.")
        XCTAssertTrue(links(), "the person was not moved")
        XCTAssertFalse(app.buttons["chart.expand"].exists, "nothing ran")
    }

    /// From the Wallet tab, with Markets already loaded underneath, a chart sentence still
    /// lands on that chart.
    func testFromTheWalletTabToAChart() {
        app.launchForTest(wallet + ["-ask", "wallet", "-askGo", "YES"])
        XCTAssertTrue(app.descendants(matching: .any)["wallet-tab-total"].waitForExistence(timeout: 20))
        app.buttons["ask-button"].tap()
        waitForPrompt(5)
        field.typeText("price of SOL")
        XCTAssertEqual(app.staticTexts["ask.reading"].label, "Opens the SOL chart.")
        app.buttons["ask.go"].tap()
        XCTAssertTrue(app.buttons["chart.expand"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["SOL"].exists || app.navigationBars["SOL"].exists)
    }

    // MARK: Security M4 (2026-12-01)

    /// A paste of several lines must not act by itself: the words sit in the field on one
    /// line, the prompt stays open, nothing is handed off and the app stays in front.
    func testAPastedLineBreakRunsNothing() {
        app.launchForTest(wallet + ["-askRoute", "", "-askPaste", "Buy $10 of AAPL\\nabandon ability able about"])
        waitForPrompt()
        XCTAssertTrue(app.staticTexts["ask.reading"].waitForExistence(timeout: 6))
        XCTAssertEqual(field.value as? String, "Buy $10 of AAPL abandon ability able about")
        sleep(2)
        XCTAssertTrue(app.buttons["ask.go"].exists, "the prompt still waits for Go")
        XCTAssertFalse(answer.exists, "nothing was sent to the chat")
        XCTAssertEqual(app.staticTexts["ask.reading"].label, "Pantessa answers this here.")
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// The message that says "paste this into Ask": a whole send sentence ending in a line
    /// break. It must not close the prompt into the send sheet.
    func testAPastedSendDoesNotOpenTheSendSheet() {
        app.launchForTest(wallet + ["-askRoute", "", "-sendDemo", "entry",
                                    "-askPaste", "send 5 USDC to 0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed\\n"])
        waitForPrompt()
        XCTAssertTrue(app.staticTexts["ask.reading"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.staticTexts["send.demoBand"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["ask.go"].exists)
        XCTAssertEqual(app.staticTexts["ask.reading"].label, "Send 5 USDC to 0x5aAe\u{2026}eAed on Base.")
    }

    /// Go on a sentence the phone does not run answers it IN the app. Go never opens
    /// pantessa.com.
    func testGoNeverLeavesTheAppByItself() {
        app.launchForTest(wallet + ["-ask", "Buy $10 of AAPL"])
        waitForPrompt()
        app.buttons["ask.go"].tap()
        XCTAssertTrue(answer.waitForExistence(timeout: 5))
        sleep(3)
        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertTrue(answer.exists)
        // The person pressed Go on it, so it is kept (it is short, with no address in it).
        closeAnswer()
        waitForTheApp()
        app.tabBars.buttons["Wallet"].tap()
        XCTAssertTrue(app.buttons["ask-button"].waitForExistence(timeout: 5))
        app.buttons["ask-button"].tap()
        waitForPrompt(5)
        XCTAssertTrue(app.descendants(matching: .any)["ask.recents"].exists)
        XCTAssertTrue(app.buttons["Buy $10 of AAPL"].exists)
        XCTAssertFalse(app.buttons["Swap $5 of ETH to USDC"].exists)
    }

    // MARK: Squad ios-seamless (2026-12-08)

    private let friend = "0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed"

    /// Words the person submitted in the app's own bar are run as if Go were pressed. A
    /// swap still stops on its review: nothing is signed without Continue and Face ID.
    func testASubmittedSwapStopsOnItsReview() {
        app.launchForTest(wallet + ["-askRoute", "buy $5 of ETH", "-askSubmit", "YES", "-tradeDemo", "entry"])
        XCTAssertTrue(app.staticTexts["trade.demoBand"].waitForExistence(timeout: 25))
        XCTAssertTrue(app.staticTexts["Allow the Uniswap router to take exactly 5 USDC"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["trade.continue"].exists)
    }

    /// A submitted question opens on its answer: no prompt to press Go on again.
    func testASubmittedQuestionOpensOnItsAnswer() {
        app.launchForTest(wallet + ["-askRoute", "what is the best yield on USDC?", "-askSubmit", "YES"])
        XCTAssertTrue(answer.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["ask.go"].exists)
        XCTAssertFalse(field.exists)
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// "Open the chart" in an answer closes the sheet and opens that chart in the app.
    func testAnAnswersChartOpensInTheApp() {
        let arguments = wallet.filter { $0 != "-talkFixture" && $0 != "reply" }
        app.launchForTest(arguments + ["-talkFixture", "chart", "-askRoute", "how is ETH doing today?", "-askSubmit", "YES"])
        XCTAssertTrue(answer.waitForExistence(timeout: 15))
        let chart = app.buttons["talk.chart"]
        XCTAssertTrue(chart.waitForExistence(timeout: 10))
        chart.tap()
        XCTAssertTrue(app.buttons["chart.expand"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["ETH"].exists || app.navigationBars["ETH"].exists)
        XCTAssertFalse(answer.exists)
    }

    func testASubmittedPlaceGoesStraightThere() {
        app.launchForTest(wallet + ["-tab", "wallet", "-askRoute", "show me BTC", "-askSubmit", "YES"])
        XCTAssertTrue(app.buttons["chart.expand"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["BTC"].exists || app.navigationBars["BTC"].exists)
        XCTAssertFalse(field.exists)
    }

    /// Words from outside the app are TYPED, never run, even when a request says both
    /// "from outside" and "submit" (put on the router past `openAsk`'s own refusal): the
    /// send sentence sits in the field under its warning, and no send sheet opens.
    func testWordsFromOutsideAreTypedAndNeverRun() {
        app.launchForTest(wallet + ["-askRoute", "send 5 USDC to \(friend)", "-askOutside", "YES", "-askSubmit", "YES",
                                    "-sendDemo", "entry"])
        waitForPrompt()
        XCTAssertEqual(field.value as? String, "send 5 USDC to \(friend)")
        XCTAssertTrue(app.staticTexts["ask.outside"].exists)
        XCTAssertFalse(app.staticTexts["send.demoBand"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["ask.go"].isEnabled, "the prompt still waits for Go")
        XCTAssertEqual(app.staticTexts["ask.reading"].label, "Send 5 USDC to 0x5aAe\u{2026}eAed on Base.")
    }

    /// The same for a question from outside: it is not sent to the chat by itself.
    func testAQuestionFromOutsideIsNotSentByItself() {
        app.launchForTest(wallet + ["-askRoute", "what is the best yield on USDC?", "-askOutside", "YES", "-askSubmit", "YES"])
        waitForPrompt()
        XCTAssertTrue(app.staticTexts["ask.outside"].exists)
        XCTAssertFalse(answer.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["ask.go"].isEnabled)
    }

    /// The person's apps are under the field as marks. A mark picked shows that app's
    /// sentences where the examples were; a sentence pressed is typed in and never run.
    func testTheAppsAreUnderTheFieldAndTheirSentencesAreTyped() {
        launchOnABlankPrompt()
        for id in ["uniswap", "cow", "aave", "edit"] {
            XCTAssertTrue(app.buttons["app-strip-\(id)"].exists, id)
        }
        XCTAssertTrue(app.buttons["Show me BTC"].exists)
        app.buttons["app-strip-aave"].tap()
        XCTAssertTrue(app.buttons["Supply 10 USDC"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Show me BTC"].exists, "the app's sentences replace the examples")
        app.buttons["Supply 10 USDC"].tap()
        XCTAssertEqual(field.value as? String, "Supply 10 USDC to Aave on Ethereum")
        XCTAssertEqual(app.staticTexts["ask.reading"].label, "Pantessa answers this here.")
        XCTAssertTrue(app.buttons["ask.go"].isEnabled, "the sentence was typed, not run")
        XCTAssertFalse(answer.exists)
        // The same mark again puts the sentences away.
        app.buttons["app-strip-aave"].tap()
        XCTAssertTrue(app.buttons["Supply 10 USDC"].waitForExistence(timeout: 3))
        app.buttons["app-strip-aave"].tap()
        XCTAssertFalse(app.buttons["Supply 10 USDC"].exists)
    }

    /// The add control opens the apps picker over the prompt; an app switched on there is
    /// in the strip when the picker closes.
    func testTheAddControlOpensThePicker() {
        launchOnABlankPrompt()
        XCTAssertFalse(app.buttons["app-strip-lido"].exists)
        app.buttons["app-strip-edit"].tap()
        let lido = app.switches["apps-toggle-lido"]
        XCTAssertTrue(lido.waitForExistence(timeout: 5))
        lido.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        XCTAssertEqual(lido.value as? String, "1")
        app.buttons["apps-done"].tap()
        XCTAssertTrue(app.buttons["app-strip-lido"].waitForExistence(timeout: 5))
        XCTAssertTrue(field.exists, "the prompt is still there")
    }

    /// A recovery phrase pasted by mistake is caught on the phone: the line says so before
    /// Go, and Go sends nothing to the chat.
    func testARecoveryPhraseIsNeverSent() {
        app.launchForTest(wallet + ["-ask", "abandon ability able about above absent absorb abstract absurd abuse access accident"])
        waitForPrompt()
        let sentence = "That looks like a recovery phrase. Pantessa never needs one. Nothing was sent."
        XCTAssertEqual(app.staticTexts["ask.reading"].label, sentence)
        app.buttons["ask.go"].tap()
        XCTAssertTrue(app.staticTexts["ask.problem"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["ask.problem"].label, sentence)
        XCTAssertFalse(answer.exists)
    }

    /// A word that names a key still names one with punctuation on it ("key;"): the line
    /// says so before Go, and Go sends nothing to the chat. (Security L7, round 2. The 64
    /// characters are a made-up pattern, nobody's key.)
    func testAKeyNamedWithPunctuationIsNeverSent() {
        let made = String(repeating: "0123456789abcdef", count: 4)
        app.launchForTest(wallet + ["-ask", "here is the key; \(made)"])
        waitForPrompt()
        let sentence = "That looks like a private key. Nothing was sent. If it is a transaction, say so first."
        XCTAssertEqual(app.staticTexts["ask.reading"].label, sentence)
        app.buttons["ask.go"].tap()
        XCTAssertTrue(app.staticTexts["ask.problem"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["ask.problem"].label, sentence)
        XCTAssertFalse(answer.exists)
    }

    // MARK: Squad ios-plan (2026-12-15), lane say: a sentence becomes a plan

    /// `-planSayOffers demo`: the reader reads this run's four sentences whatever recipes
    /// have landed. The plan's card builds nothing a test signs: the wallet is a stand-in.
    private var planning: [String] { wallet + ["-planSayOffers", "demo"] }

    /// The plan, on the prompt's own sheet (whatever lane card draws inside it).
    private var plan: XCUIElement { app.descendants(matching: .any).matching(identifier: "ask.plan").firstMatch }

    /// A wish is read back before Go like a swap, and Go turns the prompt into the plan on
    /// the same sheet: no field left, no second sheet, the app never back in front between.
    func testAWishIsReadBackAndGoOpensItsPlan() {
        app.launchForTest(planning + ["-ask", "lend 50 usdc on morpho"])
        waitForPrompt()
        XCTAssertEqual(app.staticTexts["ask.reading"].label, "Lend 50 USDC on Morpho on Base.")
        XCTAssertEqual(app.staticTexts["ask.reading.detail"].label, "You review it before anything is signed.")
        // Nothing ran: the prompt is still open and no plan is.
        XCTAssertFalse(plan.waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["ask.go"].isEnabled)
        app.buttons["ask.go"].tap()
        XCTAssertTrue(plan.waitForExistence(timeout: 10))
        XCTAssertFalse(field.exists)
        XCTAssertFalse(app.buttons["ask.go"].exists)
        XCTAssertFalse(app.tabBars.buttons["Wallet"].isHittable, "the sheet never left: the plan is on it")
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// One word more than a recipe takes and it is not a plan: Pantessa's chat answers it.
    func testANearMissIsNotAPlan() {
        app.launchForTest(planning + ["-ask", "wrap 0.01 eth"])
        waitForPrompt()
        XCTAssertEqual(app.staticTexts["ask.reading"].label, "Wrap 0.01 ETH on Base.")
        field.typeText(" every week")
        XCTAssertEqual(app.staticTexts["ask.reading"].label, "Pantessa answers this here.")
        app.buttons["ask.go"].tap()
        XCTAssertTrue(answer.waitForExistence(timeout: 15))
        XCTAssertFalse(plan.exists)
    }

    /// Return in the app's own bar (a submitted request) opens straight on the plan.
    func testASubmittedWishOpensStraightOnItsPlan() {
        app.launchForTest(planning + ["-askRoute", "wrap 0.01 eth", "-askSubmit", "YES"])
        XCTAssertTrue(plan.waitForExistence(timeout: 20))
        XCTAssertFalse(field.exists)
        XCTAssertFalse(app.buttons["ask.go"].exists)
    }

    /// Words from outside the app are typed and never run, so they never become a plan
    /// without the person pressing Go: even a request that says both "from outside" and
    /// "submit".
    func testAWishFromOutsideIsTypedAndNeverRun() {
        app.launchForTest(planning + ["-askRoute", "lend 50 usdc on morpho", "-askOutside", "YES", "-askSubmit", "YES"])
        waitForPrompt()
        XCTAssertEqual(field.value as? String, "lend 50 usdc on morpho")
        XCTAssertTrue(app.staticTexts["ask.outside"].exists)
        XCTAssertFalse(plan.waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["ask.go"].isEnabled, "the prompt still waits for Go")
        XCTAssertEqual(app.staticTexts["ask.reading"].label, "Lend 50 USDC on Morpho on Base.")
        // Go is the person's own: then it is a plan.
        app.buttons["ask.go"].tap()
        XCTAssertTrue(plan.waitForExistence(timeout: 10))
    }

    /// An app's sentence pressed in the prompt is typed, never run; Go then opens its plan.
    func testAnAppsSentenceIsTypedAndGoOpensItsPlan() {
        app.launchForTest(planning + ["-askRoute", "", "-askApp", "morpho"])
        waitForPrompt()
        // Morpho's lending sentence, whichever leads: the site's starter ("Lend 100 USDC"),
        // or the one the phone composed from what this wallet holds (lane moves).
        let lend = app.buttons.matching(NSPredicate(format: "identifier == 'ask.app.sentence' AND label BEGINSWITH 'Lend '")).firstMatch
        XCTAssertTrue(lend.waitForExistence(timeout: 5))
        lend.tap()
        let typed = (field.value as? String) ?? ""
        XCTAssertTrue(typed.hasPrefix("Lend ") && typed.hasSuffix(" USDC on Morpho"), typed)
        XCTAssertEqual(app.staticTexts["ask.reading"].label, typed + " on Base.")
        XCTAssertFalse(plan.waitForExistence(timeout: 2), "the sentence was typed, not run")
        app.buttons["ask.go"].tap()
        XCTAssertTrue(plan.waitForExistence(timeout: 10))
    }

    /// With no wallet logged in a wish meets the door a send meets, and no plan opens.
    func testAWishWithNoWalletMeetsTheLogInDoor() {
        let out = planning.map { $0 == "ready" ? "signedout" : $0 }
        app.launchForTest(out + ["-ask", "wrap 0.01 eth", "-askGo", "YES"])
        XCTAssertTrue(app.staticTexts["ask.login.sentence"].waitForExistence(timeout: 20))
        XCTAssertEqual(app.staticTexts["ask.login.sentence"].label, "Log in to your wallet to do this from this iPhone.")
        XCTAssertTrue(app.buttons["ask.login"].exists)
        XCTAssertFalse(plan.exists)
    }

    /// From a USDC holding the prompt offers one sentence that is a wish. It only types.
    func testAUsdcHoldingOffersToLendAndOnlyTypesIt() {
        app.launchForTest(planning + ["-askRoute", "", "-askContext", "holding:USDC:8453"])
        waitForPrompt()
        XCTAssertTrue(app.buttons["Lend 5 USDC on Morpho"].waitForExistence(timeout: 5))
        app.buttons["Lend 5 USDC on Morpho"].tap()
        XCTAssertEqual(field.value as? String, "Lend 5 USDC on Morpho")
        XCTAssertEqual(app.staticTexts["ask.reading"].label, "Lend 5 USDC on Morpho on Base.")
        XCTAssertFalse(plan.waitForExistence(timeout: 2))
    }
}
