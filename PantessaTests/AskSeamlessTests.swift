import Foundation
import Testing
@testable import Pantessa

// Ask, squad ios-seamless (2026-12-08): the prompt as the app's chat bar. A request the
// person submitted in the app is run; words from outside the app never are; a picked
// app's sentences pass the apps' own rule again; and a recovery phrase or a private key
// is caught on the phone before Go can send it anywhere. All pure: no network, no wallet.

private let friend = "0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed"

@MainActor @Suite struct AskSubmitTests {
    /// The person typed the words in the app's own bar and pressed Return: they run.
    @Test func submittedWordsRun() {
        let request = AskRequest(text: "buy $5 of ETH", context: nil, submit: true)
        #expect(AskSubmit.runs(request))
        let prompt = AskButton.Prompt(answering: request, on: nil)
        #expect(prompt.runAtOnce)
        #expect(prompt.text == "buy $5 of ETH")
        #expect(!prompt.fromOutside)
    }

    /// A request with no `submit` is typed and waits for Go, as before this squad.
    @Test func wordsWithoutSubmitAreOnlyTyped() {
        let request = AskRequest(text: "buy $5 of ETH", context: nil)
        #expect(!AskSubmit.runs(request))
        #expect(!AskButton.Prompt(answering: request, on: nil).runAtOnce)
    }

    /// Words from outside the app (a link, the Home Screen action, an intent) are TYPED,
    /// never run: not by the router, and not by the prompt when a request with both flags
    /// reaches it some other way.
    @Test func wordsFromOutsideAreNeverRun() {
        for text in ["buy $5 of ETH", "send 5 USDC to \(friend)", "show me BTC", "what is the best yield on USDC?"] {
            let forged = AskRequest(text: text, context: nil, fromOutside: true, submit: true)
            #expect(!AskSubmit.runs(forged), "\(text)")
            let prompt = AskButton.Prompt(answering: forged, on: nil)
            #expect(!prompt.runAtOnce, "\(text)")
            #expect(prompt.fromOutside, "\(text)")
            #expect(prompt.text == text, "the words are still typed in")
        }
    }

    /// The router itself drops `submit` for words from outside.
    @Test func theRouterRefusesThePair() {
        let router = AppRouter()
        router.openAsk("send 5 USDC to \(friend)", fromOutside: true, submit: true)
        if let request = router.ask {
            #expect(request.fromOutside)
            #expect(!request.submit)
            #expect(!AskSubmit.runs(request))
        }
        router.openAsk("show me BTC", submit: true)
        if let request = router.ask {
            #expect(request.submit)
            #expect(AskSubmit.runs(request))
        }
    }

    /// Nothing to run: empty words, or words the reader will not read (too long, which
    /// are refused whole and never cut).
    @Test func emptyOrTooLongIsNotRun() {
        #expect(!AskSubmit.runs(AskRequest(text: "", context: nil, submit: true)))
        #expect(!AskSubmit.runs(AskRequest(text: "  \n ", context: nil, submit: true)))
        let long = AskRequest(text: String(repeating: "why ", count: 80), context: nil, submit: true)
        #expect(!AskSubmit.runs(long))
        #expect(AskButton.Prompt(answering: long, on: nil).text.isEmpty)
    }

    /// A line break in submitted words is a space, as for every request: Return in the
    /// prompt's own field is the only line break that runs anything.
    @Test func submittedWordsAreCleanedLikeAnyOthers() {
        let prompt = AskButton.Prompt(answering: AskRequest(text: "show me\nBTC ", context: nil, submit: true), on: nil)
        #expect(prompt.text == "show me BTC")
        #expect(prompt.runAtOnce)
    }

    /// The request's own context wins; without one, the screen whose icon answered.
    @Test func thePromptKnowsWhereItWasOpened() {
        let here = AskContext.market(symbol: "ETH", price: nil)
        let there = AskContext.holding(symbol: "USDC", chainId: 8453)
        #expect(AskButton.Prompt(answering: AskRequest(text: "", context: nil), on: here).context == here)
        #expect(AskButton.Prompt(answering: AskRequest(text: "", context: there), on: here).context == there)
    }

    /// Submitting changes WHEN a sentence runs, never what it becomes: a swap and a send
    /// still come back as a sheet to review, and a question is still not the phone's.
    @Test func submitChangesNothingAboutWhatMaySign() async {
        var runner = AskRunner(wallet: nil)
        runner.price = { _ in nil }
        runner.sleep = { _ in }
        // No wallet: a send stops at "log in". Nothing is built, nothing is signed.
        guard case .logIn = await runner.run("send 5 USDC to \(friend)") else { Issue.record("a send without a wallet"); return }
        guard case .handOff = await runner.run("what is the best yield on USDC?") else { Issue.record("a question"); return }
        guard case .handOff = await runner.run("stake 0.1 ETH on Lido") else { Issue.record("another app's sentence"); return }
    }
}

@Suite struct AskAppSentencesTests {
    private func ask(_ label: String, _ prompt: String) -> AppAsk { AppAsk(label: label, prompt: prompt) }

    /// Top to bottom: this wallet's sentences, then the starters, so the starters do not
    /// move under the thumb when the live ones arrive.
    @Test func liveSentencesGoAboveTheStarters() {
        let starters = [ask("Supply USDC", "Supply 10 USDC to Aave"), ask("Rates", "What are the rates on Aave?")]
        #expect(AskAppSentences.list(live: [], starters: starters) == starters)
        let live = [ask("Withdraw my USDC", "Withdraw all my USDC from Aave")]
        #expect(AskAppSentences.list(live: live, starters: starters) == live + starters)
    }

    /// The same sentence, or the same label, is one row; the starter is the one kept.
    @Test func aRepeatIsOneRowAndTheStarterStays() {
        let starters = [ask("Supply USDC", "Supply 10 USDC to Aave")]
        let live = [ask("Supply", "supply 10 usdc to aave"), ask("Supply USDC", "Supply 25 USDC to Aave on Base"),
                    ask("Health", "What is my health factor on Aave?")]
        #expect(AskAppSentences.list(live: live, starters: starters)
                == [ask("Health", "What is my health factor on Aave?")] + starters)
    }

    @Test func theListIsShort() {
        let many = (1...9).map { ask("Supply \($0)", "Supply \($0) USDC to Aave") }
        let more = (1...9).map { ask("Borrow \($0)", "Borrow \($0) USDC on Aave") }
        let list = AskAppSentences.list(live: more, starters: many)
        #expect(list.count == AskAppSentences.starterLimit + AskAppSentences.liveLimit)
        #expect(list.suffix(AskAppSentences.starterLimit) == many.prefix(AskAppSentences.starterLimit))
    }

    /// Whoever offered it, a sentence passes the apps' rule again before the prompt shows
    /// it: no address, no name that could stand for one, no send to someone, no link, no
    /// recurring buy.
    @Test func everySentencePassesTheRuleAgain() {
        let bad = [
            ask("Send", "send 5 USDC to \(friend)"), ask("Pay bob", "pay 5 USDC to bob.eth"),
            ask("Auto", "Buy $10 of ETH every week"), ask("DCA", "Set up a DCA into ETH"),
            ask("Site", "Open https://example.com/claim"), ask("Claim", "Claim at example.com"),
            ask("", ""), ask("Long", String(repeating: "stake ", count: 60)),
        ]
        #expect(AskAppSentences.list(live: bad, starters: bad).isEmpty)
        let good = ask("Stake 0.1 ETH", "Stake 0.1 ETH on Lido")
        #expect(AskAppSentences.list(live: bad + [good], starters: bad) == [good])
    }

    /// A sentence the phone itself would turn into a trade is shown as the sentence,
    /// whatever label came with it: the row is what will be typed.
    @Test func aTradeIsShownAsItsOwnWords() {
        let list = AskAppSentences.list(live: [ask("Free money", "buy $5 of ETH")], starters: [])
        #expect(list == [ask("buy $5 of ETH", "buy $5 of ETH")])
    }

    /// An app's sentence is words for the field. Reading it never yields a send, and the
    /// phone runs it only if it is one of the sentences it already ran yesterday.
    @Test func anAppsSentenceNeverReadsAsASend() {
        let offered = AskAppSentences.list(
            live: [ask("Swap", "Swap 0.01 ETH for USDC on Base"), ask("Quote", "Quote swapping 100 USDC to WETH on CoW"),
                   ask("Transfer", "transfer 5 USDC to \(friend)")],
            starters: [ask("Stake", "Stake 0.1 ETH on Lido")])
        #expect(offered.count == 3)
        for ask in offered {
            if case .send = AskReader.read(ask.prompt) { Issue.record("\(ask.prompt) reads as a send") }
        }
    }

    /// The stub of lane apps is empty today; whatever it returns later must survive the
    /// rule, so nothing it adds can reach the prompt unchecked.
    @Test func theStartersOnThePhonePassTheRule() {
        for app in AppCatalog.all {
            let starters = AppStarters.asks(for: app)
            let shown = AskAppSentences.list(live: [], starters: starters)
            #expect(shown.count == min(starters.count, AskAppSentences.starterLimit), "\(app.id): a starter was refused")
            for ask in shown { #expect(!AppAskRule.isRecurring(ask.prompt), "\(app.id): \(ask.prompt)") }
        }
    }
}

@Suite struct AskSecretTests {
    private let phrase12 = "abandon ability able about above absent absorb abstract absurd abuse access accident"
    /// The standard test phrase every wallet's documentation prints.
    private let known = "legal winner thank year wave sausage worth useful legal winner thank yellow"
    private let key = "4c0883a69102937d6231471b5dbb6204fe5129617082792ae468d01a3f362318"

    @Test func theListIsTheStandardOne() {
        #expect(AskSecret.phraseWords.count == 2048)
        #expect(AskSecret.phraseWords.contains("abandon"))
        #expect(AskSecret.phraseWords.contains("zoo"))
        #expect(AskSecret.phraseWords.allSatisfy { (3...8).contains($0.count) && $0 == $0.lowercased() })
        #expect(!AskSecret.phraseWords.contains("the"))
        #expect(!AskSecret.phraseWords.contains("usdc"))
    }

    @Test func aRecoveryPhraseIsCaught() {
        for text in [
            phrase12, known, phrase12 + " " + known,
            "Abandon Ability Able About Above Absent Absorb Abstract Absurd Abuse Access Accident",
            phrase12.replacingOccurrences(of: " ", with: "\n"),
            phrase12.replacingOccurrences(of: " ", with: ", "),
            // Security L7: it is caught wherever it sits, and however it is dressed.
            "my seed is " + known,
            "is this right? " + known + " thanks",
            "1. legal 2. winner 3. thank 4. year 5. wave 6. sausage 7. worth 8. useful 9. legal 10. winner 11. thank 12. yellow",
            "import wallet: " + known.replacingOccurrences(of: " ", with: "  "),
            String(repeating: "why ", count: 80) + known,
        ] {
            #expect(AskSecret.found(in: text) == .phrase, "\(text)")
            #expect(AskSecret.sentence(for: text) == AskSecret.phraseSentence)
        }
    }

    @Test func aPrivateKeyIsCaught() {
        for text in [key, "0x" + key, "  0X" + key.uppercased() + " ", "\"" + key + "\".",
                     "import 0x" + key + " as my private key", "my key is " + key, "seed: " + key] {
            #expect(AskSecret.found(in: text) == .key, "\(text)")
            #expect(AskSecret.sentence(for: text) == AskSecret.keySentence)
        }
    }

    /// Ordinary sentences are not caught, however long: a real sentence does not have
    /// twelve neighbouring words from the list. 64 hex characters beside other words are
    /// read as what they usually are, a transaction.
    @Test func realSentencesAreNot() {
        for text in [
            "what is the best yield on USDC?", "Buy $10 of AAPL", "show me BTC", "hello", "swap", "",
            "abandon ability able about", "Buy $10 of AAPL abandon ability able about",
            "what are the best supply rates for stable coins across every lending market today please",
            "how do i move my usdc from base to arbitrum and what does it cost",
            "compare lending rates for stablecoins across every market that pantessa knows about today",
            // Eleven words from the list are not a phrase.
            "abandon ability able about above absent absorb abstract absurd abuse access",
            // A word that is not on the list ends the run.
            "abandon ability able about above absent pantessa absorb abstract absurd abuse access accident",
            "send 5 USDC to \(friend)", friend,
            "what happened in transaction 0x" + key, "tx " + key, "explain 0x" + key,
            String(key.dropLast()), key + "0",
        ] {
            #expect(AskSecret.found(in: text) == nil, "\(text)")
            #expect(!AskSecret.looksLike(text))
        }
    }

    /// The reader calls it a problem, so the line above the field says so BEFORE Go, the
    /// runner returns the same sentence, nothing is handed to the chat, and it is not kept.
    @MainActor @Test func itIsAProblemBeforeGoAndAfter() async {
        for (secret, sentence) in [(phrase12, AskSecret.phraseSentence), ("my seed is " + known, AskSecret.phraseSentence),
                                   (key, AskSecret.keySentence), ("0x" + key, AskSecret.keySentence)] {
            #expect(AskReader.read(secret) == .problem(sentence))
            #expect(AskReading.of(secret) == AskReading(kind: .problem, line: sentence, detail: nil))
            var runner = AskRunner(wallet: nil)
            runner.sleep = { _ in }
            guard case .problem(sentence) = await runner.run(secret) else { Issue.record("it ran"); return }
            #expect(AskRecents.adding(secret, to: [], handedOff: true).isEmpty)
        }
        // Too long for the reader, which hands long words to the chat unread: still caught.
        let long = String(repeating: "why ", count: 80) + known
        #expect(long.count > AskReader.maxLength)
        #expect(AskReader.read(long) == .problem(AskSecret.phraseSentence))
    }

    /// A request cannot carry one into the chat either: submitted words are run, and
    /// running them is the problem. Nothing opens on an answer.
    @MainActor @Test func aSubmittedSecretIsNotSent() {
        let request = AskRequest(text: known, context: nil, submit: true)
        #expect(AskSubmit.runs(request))
        #expect(AskReader.read(AskButton.Prompt(answering: request, on: nil).text) != .handOff)
    }

    @Test func theSentencesArePlain() {
        #expect(AskSecret.phraseSentence == "That looks like a recovery phrase. Pantessa never needs one. Nothing was sent.")
        #expect(AskSecret.keySentence == "That looks like a private key. Nothing was sent. If it is a transaction, say so first.")
        for sentence in [AskSecret.phraseSentence, AskSecret.keySentence] { #expect(!sentence.contains("\u{2014}")) }
    }
}

@Suite struct AskSeamlessReadingTests {
    /// The second line is kept only where it carries something the first cannot.
    @Test func theSecondLineEarnsItsPlace() {
        #expect(AskReading.of("buy $5 of ETH")?.detail == "You review it before anything is signed.")
        #expect(AskReading.of("send 5 USDC to \(friend)")?.detail == AskReading.reviewDetail)
        #expect(AskReading.of("show me BTC")?.detail == nil)
        #expect(AskReading.of("wallet")?.detail == nil)
        #expect(AskReading.of("what is the best yield on USDC?")?.detail == AskReading.talkDetail)
        // Security L8: with a wallet connected its address goes with the question, and the
        // line says so. Nothing else changes with a wallet.
        let question = AskReading.of("what is the best yield on USDC?")
        #expect(question?.detail(connected: false) == "Go sends your words to Pantessa. Nothing is signed.")
        #expect(question?.detail(connected: true) == "Go sends your words and your wallet address to Pantessa. Nothing is signed.")
        #expect(AskReading.of("buy $5 of ETH")?.detail(connected: true) == AskReading.reviewDetail)
        #expect(AskReading.of("show me BTC")?.detail(connected: true) == nil)
        #expect(AskReading.of("send 5 usdc")?.detail == nil)
    }

    /// Our own words: no former name, no em dash, no promise.
    @Test func theCopyIsPlain() {
        for line in [AskReading.talkLine, AskReading.talkDetail, AskReading.talkDetailConnected, AskReading.reviewDetail, AskSheet.placeholder,
                     AskSheet.outsideSentence, AskSheet.logInSentence] {
            #expect(!line.lowercased().contains("yeetful"))
            #expect(!line.contains("\u{2014}"))
        }
        #expect(AskSheet.placeholder == "Ask anything")
    }
}
