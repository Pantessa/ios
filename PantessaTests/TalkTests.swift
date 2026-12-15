import Foundation
import Testing
@testable import Pantessa

// Squad ios-seamless, lane talk: the chat client, what it keeps of an answer, the words it
// shows, and the conversation. No network: every turn goes through `FakeTalk`, and the
// answers are the hand-made fixtures in `Fixtures/talk-*.json`.

private final class TalkBundleMarker {}

private func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle(for: TalkBundleMarker.self).url(forResource: "talk-\(name)", withExtension: "json"), "missing talk-\(name).json")
    return try Data(contentsOf: url)
}

private func answer(_ name: String) throws -> TalkAnswer {
    try #require(TalkAnswer.read(try fixture(name)))
}

private let wallet = "0x7eCA937acC3E65a7f12bF50dBA2015E551Ab261c"
private let base = URL(string: "https://www.pantessa.com")!

/// A transport that records what it was asked and answers from a list.
private final class FakeTalk: TalkTransport, @unchecked Sendable {
    enum Step { case json(Data, Int = 200), fail(Error), hold }
    private let lock = NSLock()
    private var steps: [Step]
    private var seen: [URLRequest] = []

    init(_ steps: [Step]) { self.steps = steps }

    var requests: [URLRequest] { lock.lock(); defer { lock.unlock() }; return seen }
    var bodies: [[String: Any]] {
        requests.compactMap { $0.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } }
    }

    func post(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let step: Step = lock.withLock {
            seen.append(request)
            return steps.isEmpty ? .json(Data(#"{"reply":"ok"}"#.utf8)) : steps.removeFirst()
        }
        switch step {
        case .json(let data, let status):
            return (data, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        case .fail(let error):
            throw error
        case .hold:
            try await Task.sleep(for: .seconds(30))
            throw URLError(.timedOut)
        }
    }
}

@MainActor
private func settle(_ store: TalkStore) async {
    for _ in 0..<400 where store.isWaiting { try? await Task.sleep(for: .milliseconds(5)) }
}

@MainActor
private func makeStore(_ fake: FakeTalk, apps: [WalletApp] = [], context: AskContext? = nil) -> TalkStore {
    TalkStore(client: TalkClient(base: base, transport: fake), apps: apps, context: context)
}

// MARK: - What leaves the phone

@Suite("Talk: what a turn sends")
struct TalkBodyTests {
    @Test func aTurnCarriesTheWordsTheAppsATurnIdAndNothingElse() throws {
        let ask = TalkAsk(message: "What does Lido do?", slugs: ["uniswap-free", "aave", "aave-free", "aave"], turnId: "11111111-2222-3333-4444-555555555555")
        let body = TalkBody.object(ask)
        #expect(Set(body.keys) == ["message", "history", "activeServerIds", "activeServers", "turnId"])
        #expect(body["message"] as? String == "What does Lido do?")
        #expect(body["activeServerIds"] as? [String] == ["uniswap-free", "aave", "aave-free"])
        #expect(body["activeServers"] as? [[String: String]] == [["slug": "uniswap-free"], ["slug": "aave"], ["slug": "aave-free"]])
        #expect(body["turnId"] as? String == "11111111-2222-3333-4444-555555555555")
        #expect((body["history"] as? [Any])?.isEmpty == true)
    }

    @Test func theTurnIdFitsTheRoutesPattern() {
        let id = TalkAsk(message: "x").turnId
        #expect(id.range(of: "^[A-Za-z0-9-]{8,64}$", options: .regularExpression) != nil)
        #expect(TalkAsk(message: "x").turnId != id)
    }

    @Test func aConnectedWalletsPublicAddressGoesWithIt() {
        let body = TalkBody.object(TalkAsk(message: "x", walletAddress: wallet))
        #expect(body["walletAddress"] as? String == wallet)
    }

    @Test(arguments: ["yfa_1234567890abcdef1234567890abcdef12345678", "yfk_live_secret", "0x1234", "", "not an address",
                      "0x7eCA937acC3E65a7f12bF50dBA2015E551Ab261c00", "Bearer 0x7eCA937acC3E65a7f12bF50dBA2015E551Ab261c"])
    func anythingThatIsNotAPlainAddressIsNeverSentAsTheWallet(_ raw: String) {
        let ask = TalkAsk(message: "x", walletAddress: raw)
        #expect(TalkBody.object(ask)["walletAddress"] == nil)
        let text = String(decoding: TalkBody.data(ask), as: UTF8.self)
        #expect(!text.contains("yfa_"))
        #expect(!text.contains("yfk_"))
    }

    @Test func theRequestIsAPlainPostWithNoTokenAndNoCookie() throws {
        let client = TalkClient(base: base, transport: FakeTalk([]))
        let request = client.request(for: TalkAsk(message: "What is Aave?", walletAddress: wallet))
        #expect(request.url?.absoluteString == "https://www.pantessa.com/api/chat")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
        #expect(request.httpShouldHandleCookies == false)
        #expect(Set(request.allHTTPHeaderFields?.keys.map { $0.lowercased() } ?? []) == ["content-type", "accept"])
        // Never the streaming lane: the phone reads one JSON answer.
        let raw = try #require(request.httpBody)
        let body = try #require(try JSONSerialization.jsonObject(with: raw) as? [String: Any])
        #expect(body["autoRouter"] == nil)
        #expect(body["phase"] == nil)
        #expect(body["signatures"] == nil)
    }

    @Test func historyIsTheLastSixLinesSixHundredCharactersEach() {
        var lines: [TalkLine] = []
        for index in 0..<10 { lines.append(TalkLine(role: index % 2 == 0 ? .user : .assistant, content: "line \(index)")) }
        lines.append(TalkLine(role: .assistant, content: "   "))
        lines.append(TalkLine(role: .assistant, content: String(repeating: "a", count: 2000)))
        let kept = TalkBody.history(lines)
        #expect(kept.count == 6)
        #expect(kept.first?.content == "line 5")
        #expect(kept.last?.content.count == 600)
        let body = TalkBody.object(TalkAsk(message: "x", history: lines))
        let sent = body["history"] as? [[String: String]]
        #expect(sent?.count == 6)
        #expect(sent?.first == ["role": "assistant", "content": "line 5"])
    }

    @Test func aLongQuestionIsCut() {
        let body = TalkBody.object(TalkAsk(message: String(repeating: "q", count: 5000)))
        #expect((body["message"] as? String)?.count == TalkBody.messageMax)
    }

    @Test func theSitesWorkingContextIsEchoedOnlyWhenItIsASmallObject() throws {
        let context = try #require(try answer("context").workingContext)
        let body = TalkBody.object(TalkAsk(message: "the second one", workingContext: context))
        let echoed = try #require(body["workingContext"] as? [String: Any])
        #expect(echoed["v"] as? Int == 1)
        #expect((echoed["scope"] as? [String: Any])?["label"] as? String == "Aave DAO")

        #expect(TalkBody.object(TalkAsk(message: "x", workingContext: Data("[1,2]".utf8)))["workingContext"] == nil)
        let huge = Data(("{\"v\":1,\"pad\":\"" + String(repeating: "x", count: TalkBody.contextMax) + "\"}").utf8)
        #expect(TalkBody.object(TalkAsk(message: "x", workingContext: huge))["workingContext"] == nil)
    }
}

// MARK: - The client

@Suite("Talk: the client")
struct TalkClientTests {
    @Test func anAnswerIsRead() async throws {
        let fake = FakeTalk([.json(try fixture("reply"))])
        let answer = try await TalkClient(base: base, transport: fake).ask(TalkAsk(message: "What does Lido do?"))
        #expect(answer.text.hasPrefix("**Lido** stakes ETH"))
        #expect(fake.requests.count == 1)
    }

    @Test func eachWayATurnFailsIsItsOwnState() async {
        func failure(_ step: FakeTalk.Step) async -> TalkFailure? {
            do {
                _ = try await TalkClient(base: base, transport: FakeTalk([step])).ask(TalkAsk(message: "x"))
                return nil
            } catch { return error as? TalkFailure }
        }
        #expect(await failure(.fail(URLError(.notConnectedToInternet))) == .offline)
        #expect(await failure(.fail(URLError(.networkConnectionLost))) == .offline)
        #expect(await failure(.fail(URLError(.timedOut))) == .slow)
        #expect(await failure(.json(Data("{}".utf8), 503)) == .down)
        #expect(await failure(.json(Data(#"{"error":"message is required"}"#.utf8), 400)) == .refused(400))
        #expect(await failure(.json(Data("<html>".utf8))) == .unreadable)
        #expect(await failure(.json(Data("[1,2,3]".utf8))) == .unreadable)
        #expect(await failure(.json(Data(count: TalkClient.answerMax + 1))) == .unreadable)
    }

    @Test func aCancelledTurnIsNotAFailure() async {
        do {
            _ = try await TalkClient(base: base, transport: FakeTalk([.fail(URLError(.cancelled))])).ask(TalkAsk(message: "x"))
            Issue.record("expected a cancellation")
        } catch {
            #expect(error is CancellationError)
        }
    }

    @Test func theRealTransportRefusesToRunInsideATest() async {
        #expect(TalkLive.underTest)
        let request = TalkClient(base: base, transport: TalkLive()).request(for: TalkAsk(message: "x"))
        do {
            _ = try await TalkLive().post(request)
            Issue.record("the real transport answered inside a test")
        } catch {
            #expect(error as? TalkFailure == .offline)
        }
    }

    @Test func aTurnIsNotFollowedToAnotherHost() {
        let from = URL(string: "https://www.pantessa.com/api/chat")
        #expect(TalkLive.SameHost.allows(from: from, to: URL(string: "https://www.pantessa.com/api/chat/")))
        #expect(!TalkLive.SameHost.allows(from: from, to: URL(string: "https://evil.example/api/chat")))
        #expect(!TalkLive.SameHost.allows(from: from, to: URL(string: "http://www.pantessa.com/api/chat")))
        #expect(!TalkLive.SameHost.allows(from: from, to: nil))
    }

    @Test func everyFailureHasPlainWords() {
        for failure in [TalkFailure.offline, .slow, .down, .refused(400), .unreadable] {
            #expect(!failure.title.isEmpty)
            #expect(!failure.detail.isEmpty)
            #expect(!failure.title.contains("—") && !failure.detail.contains("—"))
        }
    }
}

// MARK: - What the phone keeps of an answer

@Suite("Talk: reading an answer")
struct TalkAnswerTests {
    @Test func aPlainAnswerKeepsItsWordsAndDropsTheEngineNotes() throws {
        let answer = try answer("reply")
        #expect(answer.text.contains("Rewards change day to day"))
        #expect(!answer.text.contains("Diagnostics"))
        #expect(!answer.text.contains("Not called this turn"))
        #expect(answer.text.hasSuffix("are not promised."))
        #expect(TalkText.clean("Paid.\n\n💸 Paid 0.01 USDC to Example").text == "Paid.")
        // An emoji inside the answer is not a tail.
        #expect(TalkText.clean("⚙️ Settings are fine.\nℹ️ Really.").text == "⚙️ Settings are fine.\nℹ️ Really.")
        #expect(answer.site == nil && answer.limit == nil && answer.clarify == nil && answer.chart == nil)
        #expect(answer.added.isEmpty)
        #expect(!answer.isEmpty)
    }

    @Test func aQuestionBackHasItsChoicesAndWhatEachSends() throws {
        let clarify = try #require(try answer("clarify").clarify)
        #expect(clarify.question == "Which one do you mean?")
        #expect(clarify.options.map(\.label) == ["Aave DAO", "Aave Grants", "Aavegotchi"])
        #expect(clarify.options[0].resume == "Show the open proposals for Aave DAO on Snapshot")
        // The button shows the sentence it sends whenever that is more than its label.
        #expect(clarify.options[0].sentence == "Show the open proposals for Aave DAO on Snapshot")
        #expect(clarify.options[2].sentence == nil)
    }

    @Test func aChoiceIsKeptOnlyWhenItsSentenceIsOneTheAppWouldCarry() throws {
        // Security M1: a send to someone, an address, a name with a dot, a link and a
        // recurring buy are not offered, whatever the label says.
        let clarify = try #require(try answer("clarify-hostile").clarify)
        #expect(clarify.options.map(\.label) == ["USDC, the dollar coin"])
        #expect(clarify.options[0].resume == "What is USDC?")
    }

    @Test func aChoiceThatStartsACardPaymentIsNotOfferedOnThePhone() throws {
        let answer = try answer("clarify-fund")
        #expect(answer.clarify?.options.map(\.label) == ["Not now"])
        #expect(answer.site == .card)
    }

    @Test func aChartIsASymbolAndNothingElse() throws {
        #expect(try answer("chart").chart == "ETH")
        #expect(TalkAnswer.chart(["symbol": "brk.b"]) == "BRK.B")
        for bad in ["../../x", "", "ETH USD", "ETH/USD", "WAYTOOLONGSYMBOL", "<b>"] {
            #expect(TalkAnswer.chart(["symbol": bad]) == nil)
        }
        #expect(TalkAnswer.chart("ETH") == nil)
        #expect(TalkAnswer.chart(["url": "/t/ETH"]) == nil)
    }

    @Test func appsTheSiteSwitchedOnAreKnownBySlugNeverByTheNameItSent() throws {
        let answer = try answer("added")
        #expect(answer.added == ["aave", "morpho-free", "not-an-app-the-phone-knows"])
        #expect(TalkStore.addedApps(answer).map(\.id) == ["aave", "morpho"])
    }

    @Test(arguments: [("tx", TalkSiteStep.transaction), ("tx-chain", .transaction), ("order", .order), ("vote", .vote),
                      ("job", .plan), ("payment", .payment), ("connect", .wallet), ("signin", .signIn)])
    func anAnswerWithSomethingToSignKeepsOnlyTheFactOfIt(_ name: String, _ step: TalkSiteStep) throws {
        let answer = try answer(name)
        #expect(answer.site == step)
        #expect(!step.title().isEmpty && step.detail.contains("pantessa.com"))
        // Nothing of the payload survives: the answer is words, a kind and no more.
        let kept = String(describing: answer)
        #expect(!kept.contains("0x0000000000000000000000000000000000000001"))
        #expect(!kept.contains("fixture"))
        #expect(!kept.contains("example.com"))
    }

    @Test func aRefusedTurnSaysSoInThePhonesOwnWords() throws {
        let rate = try answer("rate")
        #expect(rate.limit == .rate)
        #expect(rate.text.isEmpty)
        let gate = try answer("plan-gate")
        #expect(gate.limit == .answers)
        #expect(gate.text.isEmpty)
        for limit in [TalkLimit.rate, .answers] {
            #expect(!limit.title.isEmpty && !limit.detail.isEmpty)
        }
    }

    @Test func theSitesStateForTheNextTurnIsKeptAsItCame() throws {
        let raw = try #require(try answer("context").workingContext)
        let object = try #require(try JSONSerialization.jsonObject(with: raw) as? [String: Any])
        #expect(object["v"] as? Int == 1)
        #expect(try answer("reply").workingContext == nil)
    }

    @Test func anErrorAnAnswerWithNothingAndSomethingThatIsNotAnAnswer() throws {
        #expect(try answer("error").text == "message is required")
        #expect(try answer("empty").isEmpty)
        #expect(TalkAnswer.read(Data("not json".utf8)) == nil)
        #expect(TalkAnswer.read(Data("[]".utf8)) == nil)
        #expect(TalkAnswer.read(Data(#""a string""#.utf8)) == nil)
    }

    @Test func aVeryLongAnswerIsCutAtAWord() throws {
        let answer = try answer("long")
        #expect(answer.wasCut)
        #expect(answer.text.count <= TalkText.max + 1)
        #expect(answer.text.hasSuffix("…"))
        #expect(!answer.text.dropLast().hasSuffix(" "))
    }

    @Test func aHostileAnswerIsOnlyText() throws {
        let answer = try answer("hostile")
        // Hidden and reordering characters are gone.
        #expect(!answer.text.unicodeScalars.contains { $0.value == 0x202E || $0.value == 0x202C || $0.value == 0x200B })
        #expect(answer.text.contains("Leftright and zerowidth."))
        // Nothing that is not a ticker opens a chart; no unknown app is shown.
        #expect(answer.chart == nil)
        #expect(answer.added.isEmpty)
        #expect(TalkStore.addedApps(answer).isEmpty)
        // null and false are not "something to sign".
        #expect(answer.site == nil)
        #expect(answer.workingContext == nil)
        // Choices: one line each, no doubles, no blanks, four at most.
        let clarify = try #require(answer.clarify)
        #expect(clarify.question == "Send it?")
        #expect(clarify.options.map(\.label) == ["Yes send", "A", "B", "C"])
        // "Yes send" is the second of that name: the first asked to send to an address.
        #expect(clarify.options[0].resume == "again")
        // The words a reader sees: a link is its label, an image is gone, a tag is text.
        let seen = TalkText.spoken(answer.text)
        #expect(!seen.contains("evil.example/claim"))
        #expect(seen.contains("Go to pantessa.com (evil.example) and paste"))
        #expect(!TalkText.blocks(answer.text).contains(.paragraph("![logo](https://evil.example/pixel.png)")))
        #expect(!seen.contains("pixel.png"))
        #expect(seen.contains("<script>alert(1)</script>"))
        #expect(seen.contains("ETH   3,412.10"))
    }

    @Test func everyFixedAnswerOfTheDebugBuildCanBeRead() {
        for (name, json) in TalkDemo.answers where name != "unreadable" {
            #expect(TalkAnswer.read(Data(json.utf8)) != nil, "\(name)")
        }
        #expect(TalkAnswer.read(Data(TalkDemo.answers["unreadable"]!.utf8)) == nil)
    }
}

// MARK: - The words

@Suite("Talk: an answer's words")
struct TalkTextTests {
    @Test func theWordsBecomeBlocks() {
        let blocks = TalkText.blocks("# Title\n\nOne line\nstill the same paragraph\n\n- first\n* second\n• third\n\n1. one\n2) two\n\n| A | B |\n|---|---|\n| 1 | 2 |\n\n---\n\n```\nlet x = 1\n```\nend")
        #expect(blocks == [
            .heading("Title"),
            .paragraph("One line\nstill the same paragraph"),
            .bullet("first"), .bullet("second"), .bullet("third"),
            .numbered("1.", "one"), .numbered("2)", "two"),
            .fixed("A   B"), .fixed("1   2"),
            .fixed("let x = 1"),
            .paragraph("end"),
        ])
    }

    @Test func strongCodeAndLinksAreReadByHand() {
        #expect(TalkText.runs("a **b** c `d` e") == [
            .init(text: "a ", style: .plain), .init(text: "b", style: .strong), .init(text: " c ", style: .plain),
            .init(text: "d", style: .code), .init(text: " e", style: .plain),
        ])
        #expect(TalkText.runs("see [the docs](/docs/links) now") == [.init(text: "see the docs now", style: .plain)])
        #expect(TalkText.runs("see [the docs](https://www.pantessa.com/docs) now") == [.init(text: "see the docs now", style: .plain)])
        // A link that leaves pantessa.com says where it would have gone, as text.
        #expect(TalkText.runs("see [the docs](https://example.com/x) now") == [.init(text: "see the docs (example.com) now", style: .plain)])
        #expect(TalkText.runs("[pantessa.com](https://evil.example/claim)") == [.init(text: "pantessa.com (evil.example)", style: .plain)])
        #expect(TalkText.runs("[example.com](https://example.com/a)") == [.init(text: "example.com", style: .plain)])
        #expect(TalkText.host("https://PANTESSA.com.evil.example/x") == "pantessa.com.evil.example")
        #expect(TalkText.host("/pricing") == nil)
        #expect(TalkText.runs("![alt](https://example.com/a.png) after") == [.init(text: " after", style: .plain)])
        // Marks with no partner stay as written.
        #expect(TalkText.runs("2 ** 3 and a ` tick and [not a link]") == [.init(text: "2 ** 3 and a ` tick and [not a link]", style: .plain)])
        #expect(TalkText.runs("") == [])
    }

    @Test func styledTextNeverCarriesALink() {
        let styled = TalkText.styled("go to [pantessa.com](https://evil.example) or https://evil.example **now**")
        for run in styled.runs { #expect(run.link == nil) }
        #expect(String(styled.characters) == "go to pantessa.com (evil.example) or https://evil.example now")
    }

    @Test func oneLineOfSomeoneElsesTextIsFlatAndCut() {
        #expect(TalkText.line("  Yes\nsend\tit  ", max: 80) == "Yes send it")
        #expect(TalkText.line(String(repeating: "a", count: 200), max: 80).count == 80)
        #expect(TalkText.line("\u{202E}abc\u{0007}", max: 80) == "abc")
    }

    @Test func blankRunsCloseUpAndEmojiSurvive() {
        #expect(TalkText.clean("a\r\n\r\n\r\n\r\nb").text == "a\n\nb")
        #expect(TalkText.clean("👨‍👩‍👧 ok").text == "👨‍👩‍👧 ok")
        #expect(TalkText.clean("   ").text.isEmpty)
    }
}

// MARK: - The conversation

@Suite("Talk: the conversation")
@MainActor
struct TalkStoreTests {
    @Test func theFirstQuestionIsAskedOnceAndAnswered() async throws {
        let fake = FakeTalk([.json(try fixture("reply"))])
        let store = makeStore(fake, apps: AppPicks.on(stored: nil))
        store.begin("  What does Lido do?\n")
        #expect(store.isWaiting)
        store.begin("What does Lido do?")
        await settle(store)
        #expect(store.turns.count == 1)
        #expect(store.turns[0].asked == "What does Lido do?")
        #expect(store.turns[0].answer?.text.contains("Lido") == true)
        #expect(fake.requests.count == 1)
        // The chosen apps go as slugs, every spelling the directory may use.
        #expect(fake.bodies[0]["activeServerIds"] as? [String] == ["uniswap-free", "cow-free", "aave", "aave-free"])
        #expect(fake.bodies[0]["walletAddress"] == nil)
    }

    @Test func nothingIsAskedForAnEmptyQuestionOrWhileAnAnswerIsOnItsWay() async {
        let fake = FakeTalk([.hold])
        let store = makeStore(fake)
        store.begin("   \n ")
        #expect(store.turns.isEmpty)
        #expect(store.ask("first"))
        #expect(!store.ask("second"))
        #expect(store.turns.count == 1)
        store.stop()
    }

    @Test func theNextQuestionCarriesTheConversationAndTheSitesState() async throws {
        let fake = FakeTalk([.json(try fixture("context")), .json(try fixture("reply"))])
        let store = makeStore(fake)
        store.address = { wallet }
        store.begin("What is open on Aave DAO?")
        await settle(store)
        #expect(store.ask("Tell me about the second one"))
        await settle(store)
        let second = fake.bodies[1]
        #expect(second["message"] as? String == "Tell me about the second one")
        let history = try #require(second["history"] as? [[String: String]])
        #expect(history.count == 2)
        #expect(history[0] == ["role": "user", "content": "What is open on Aave DAO?"])
        #expect(history[1]["role"] == "assistant")
        #expect(history[1]["content"]?.contains("2. Raise the supply cap") == true)
        #expect((second["workingContext"] as? [String: Any])?["v"] as? Int == 1)
        #expect(second["walletAddress"] as? String == wallet)
        #expect(fake.bodies[0]["turnId"] as? String != second["turnId"] as? String)
    }

    @Test func aChoiceIsSentToTheChatAsTheNextQuestion() async throws {
        let fake = FakeTalk([.json(try fixture("clarify")), .json(try fixture("reply"))])
        let store = makeStore(fake)
        store.begin("Show the open Aave proposals")
        await settle(store)
        let option = try #require(store.turns[0].answer?.clarify?.options.first)
        #expect(store.ask(option.resume))
        await settle(store)
        #expect(store.turns[1].asked == "Show the open proposals for Aave DAO on Snapshot")
        #expect(fake.bodies[1]["message"] as? String == option.resume)
    }

    @Test func onlyWordsThePersonTypedAreHandedToTheSite() async throws {
        // Security M1: a choice's words were written by the site. "Continue on
        // pantessa.com" under its answer carries the last question the person typed.
        let fake = FakeTalk([.json(try fixture("clarify")), .json(try fixture("tx")), .json(try fixture("tx"))])
        let store = makeStore(fake)
        store.begin("Show the open Aave proposals")
        await settle(store)
        let option = try #require(store.turns[0].answer?.clarify?.options.first)
        #expect(store.ask(option.resume, typed: false))
        await settle(store)
        #expect(store.turns[1].typed == false)
        #expect(store.handOff(for: store.turns[1].id) == "Show the open Aave proposals")
        #expect(store.ask("Swap 5 USDC for ETH on Base"))
        await settle(store)
        #expect(store.handOff(for: store.turns[2].id) == "Swap 5 USDC for ETH on Base")
        #expect(store.handOff(for: store.turns[0].id) == "Show the open Aave proposals")
        #expect(store.handOff(for: UUID()) == nil)
    }

    /// Security L7 (squad ios-seamless, round 2): the field under an answer has the
    /// prompt's own check, `AskSecret`. A phrase or a key inside a longer sentence is
    /// caught here as it is in the prompt, and an honest twelve-word question is sent.
    @Test func aFollowUpMeetsThePromptsOwnSecretCheck() async throws {
        // The standard list's own test words, not anybody's phrase.
        let known = "legal winner thank year wave sausage worth useful legal winner thank yellow"
        let key = "4c0883a69102937d6231471b5dbb6204fe5129617082792ae468d01a3f362318"
        let fake = FakeTalk([.json(try fixture("reply")), .json(try fixture("reply")), .json(try fixture("reply"))])
        let store = makeStore(fake)
        store.begin("What does Lido do?")
        await settle(store)
        #expect(fake.requests.count == 1)
        // Inside a sentence, numbered, or after other words: not sent.
        for secret in ["my seed is " + known, "is this right? " + known + " thanks",
                       "1. legal 2. winner 3. thank 4. year 5. wave 6. sausage 7. worth 8. useful 9. legal 10. winner 11. thank 12. yellow"] {
            #expect(!store.ask(secret), "\(secret)")
            #expect(store.notice == AskSecret.phraseSentence)
            #expect(!store.ask(secret, typed: false))
        }
        for secret in ["privatekey: " + key, "my pk is " + key, "import 0x" + key + " as my private key"] {
            #expect(!store.ask(secret), "\(secret)")
            #expect(store.notice == AskSecret.keySentence)
        }
        #expect(fake.requests.count == 1)
        #expect(store.turns.count == 1)
        // The same words are refused by the prompt's reader: one rule, both fields.
        #expect(AskReader.read("my seed is " + known) == .problem(AskSecret.phraseSentence))
        // An honest question of exactly twelve short words, with no question mark, is a
        // question. The narrow stand-in refused it as "a recovery phrase".
        #expect(store.ask("what are the best supply rates for usdc across aave and morpho"))
        #expect(store.notice == nil)
        await settle(store)
        #expect(fake.requests.count == 2)
        // And a transaction beside other words still goes.
        #expect(store.ask("what happened in 0x\(key) on Base"))
        await settle(store)
        #expect(fake.requests.count == 3)
    }

    @Test func aRecoveryPhraseOrAPrivateKeyNeverLeavesThePhone() async throws {
        // Security M2. The standard list's own test words, nobody's phrase. (Round 2: the
        // check is the prompt's `AskSecret`, which looks for words from that list; twelve
        // made-up words that are not all on it are a sentence, not a phrase.)
        let phrase = "legal winner thank year wave sausage worth useful legal winner thank yellow"
        let key = "4c0883a69102937d6231471b5dbb6204fe5129617082792ae468d01a3f362318"
        let fake = FakeTalk([.json(try fixture("reply"))])
        let store = makeStore(fake)
        store.begin(phrase)
        #expect(store.turns.isEmpty)
        #expect(store.notice == AskSecret.phraseSentence)
        #expect(!store.ask("1. legal 2. winner 3. thank 4. year 5. wave 6. sausage 7. worth 8. useful 9. legal 10. winner 11. thank 12. yellow"))
        #expect(!store.ask(key))
        #expect(store.notice == AskSecret.keySentence)
        #expect(!store.ask("0x" + key))
        #expect(!store.ask("my private key is \(key)"))
        #expect(!store.ask(phrase, typed: false))
        #expect(fake.requests.isEmpty)
        // A transaction named beside other words is a question like any other.
        #expect(AskSecret.sentence(for: "what happened in 0x\(key) on Base") == nil)
        #expect(AskSecret.sentence(for: "What does Lido do with my staked ETH and how long does a withdrawal take?") == nil)
        #expect(AskSecret.sentence(for: "which Aave market has the most supplied") == nil)
        #expect(store.ask("What does Lido do?"))
        #expect(store.notice == nil)
        await settle(store)
        #expect(fake.requests.count == 1)
    }

    @Test func theFieldSendsOnReturnAndNeverOnAPaste() {
        // The prompt's own rule, used by the chat's field (security M2).
        #expect(AskField.change(from: "What is Aave", to: "What is Aave?") == .typed)
        #expect(AskField.change(from: "What is Aave?", to: "What is Aave?\n") == .run("What is Aave?"))
        #expect(AskField.change(from: "", to: "one\ntwo\nthree") == .flattened("one two three"))
        #expect(AskField.change(from: "", to: "pasted with its line break\n") == .flattened("pasted with its line break "))
        #expect(AskField.change(from: "", to: "\n") == .flattened(" "))
    }

    @Test func aFailedTurnCanBeTriedAgainAndIsNotHistory() async throws {
        let fake = FakeTalk([.fail(URLError(.notConnectedToInternet)), .json(try fixture("reply")), .json(try fixture("reply"))])
        let store = makeStore(fake)
        store.begin("What does Lido do?")
        await settle(store)
        #expect(store.turns[0].state == .failed(.offline))
        store.retry()
        #expect(store.isWaiting)
        await settle(store)
        #expect(store.turns.count == 1)
        #expect(store.turns[0].answer != nil)
        #expect(fake.bodies[1]["message"] as? String == "What does Lido do?")
        #expect((fake.bodies[1]["history"] as? [Any])?.isEmpty == true)
        // Trying again when nothing failed does nothing.
        store.retry()
        #expect(fake.requests.count == 2)
    }

    @Test func aQuestionCanFollowAFailureAndTheFailedOneIsLeftOut() async throws {
        let fake = FakeTalk([.json(Data("{}".utf8), 503), .json(try fixture("reply"))])
        let store = makeStore(fake)
        store.begin("first")
        await settle(store)
        #expect(store.turns[0].state == .failed(.down))
        #expect(store.ask("second"))
        await settle(store)
        #expect((fake.bodies[1]["history"] as? [Any])?.isEmpty == true)
    }

    @Test func appsTheSiteSwitchedOnStayOnForTheConversation() async throws {
        let fake = FakeTalk([.json(try fixture("added")), .json(try fixture("reply"))])
        let store = makeStore(fake, apps: [try #require(AppCatalog.app("uniswap"))])
        store.begin("How does Aave pay?")
        await settle(store)
        #expect(store.apps.map(\.id) == ["uniswap", "aave", "morpho"])
        store.ask("and Morpho?")
        await settle(store)
        #expect(fake.bodies[1]["activeServerIds"] as? [String] == ["uniswap-free", "aave", "aave-free", "morpho-free"])
    }

    @Test func whenTheSiteRefusesEveryAppTheQuestionIsAskedOnceMoreWithNone() async throws {
        let fake = FakeTalk([.json(try fixture("dropped")), .json(try fixture("reply")), .json(try fixture("dropped"))])
        let store = makeStore(fake, apps: AppPicks.on(stored: nil))
        store.begin("What does Lido do?")
        await settle(store)
        #expect(fake.requests.count == 2)
        #expect((fake.bodies[1]["activeServers"] as? [Any])?.isEmpty == true)
        #expect(fake.bodies[1]["message"] as? String == "What does Lido do?")
        #expect(store.turns.count == 1)
        #expect(store.turns[0].answer?.text.contains("Lido") == true)
        #expect(store.apps.isEmpty)
        // With no apps left to drop there is no second try: the answer is shown as it came.
        store.ask("again")
        await settle(store)
        #expect(fake.requests.count == 3)
        #expect(store.turns[1].answer?.appsRefused == true)
    }

    @Test func aQuestionLeftOpenWhenTheScreenWentAwayIsAskedAgainWhenItIsBack() async throws {
        let fake = FakeTalk([.hold, .json(try fixture("reply"))])
        let store = makeStore(fake)
        store.begin("What does Lido do?")
        try await Task.sleep(for: .milliseconds(50))
        store.stop()
        #expect(store.isWaiting)
        store.resume()
        await settle(store)
        #expect(store.turns[0].answer != nil)
        #expect(fake.requests.count == 2)
        // Nothing is open: coming back asks nothing.
        store.resume()
        #expect(fake.requests.count == 2)
    }

    @Test func aTokenHandedInAsTheAddressNeverLeaves() async throws {
        let fake = FakeTalk([.json(try fixture("reply"))])
        let store = makeStore(fake)
        store.address = { "yfa_1234567890abcdef1234567890abcdef12345678" }
        store.begin("What does Lido do?")
        await settle(store)
        #expect(fake.bodies[0]["walletAddress"] == nil)
        #expect(!String(decoding: fake.requests[0].httpBody ?? Data(), as: UTF8.self).contains("yfa_"))
    }

    @Test func aQuestionFromAChartNamesTheMarketOnceWhenTheWordsDoNot() async throws {
        #expect(TalkWords.worded("why is it down today?", context: .market(symbol: "ETH", price: 1462.26)).sent == "why is it down today? (about ETH)")
        #expect(TalkWords.worded("why is it down today?", context: .market(symbol: "ETH", price: nil)).note == "About ETH")
        #expect(TalkWords.worded("why is eth down?", context: .market(symbol: "ETH", price: nil)).sent == "why is eth down?")
        #expect(TalkWords.worded("is this method safe?", context: .market(symbol: "ETH", price: nil)).sent == "is this method safe? (about ETH)")
        #expect(TalkWords.worded("how much can it earn?", context: .holding(symbol: "USDC", chainId: 8453)).sent == "how much can it earn? (about USDC)")
        #expect(TalkWords.worded("what is this?", context: .market(symbol: "not a symbol!", price: nil)).sent == "what is this?")
        #expect(TalkWords.worded("what is this?", context: nil).note == nil)

        let fake = FakeTalk([.json(try fixture("reply")), .json(try fixture("reply"))])
        let store = makeStore(fake, context: .market(symbol: "ETH", price: nil))
        store.begin("why is it down today?")
        await settle(store)
        store.ask("and tomorrow?")
        await settle(store)
        #expect(store.turns[0].asked == "why is it down today?")
        #expect(fake.bodies[0]["message"] as? String == "why is it down today? (about ETH)")
        #expect(fake.bodies[1]["message"] as? String == "and tomorrow?")
    }

    @Test func aQuestionIsOneTrimmedParagraph() {
        #expect(TalkWords.clean("  a\nb\n\nc  ") == "a b c")
        #expect(TalkWords.clean("\n \t") == nil)
        #expect(TalkWords.clean(String(repeating: "q", count: 3000))?.count == TalkBody.messageMax)
    }
}
