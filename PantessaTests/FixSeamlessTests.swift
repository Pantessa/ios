import Foundation
import Testing
@testable import Pantessa

// Squad ios-seamless, round 2, lane fix. One test (or more) per finding of that squad's
// security read, named by the finding's number. Each failed on the merged tree before the
// fix beside it. Nothing here touches the network.

private let fixKey = "4c0883a69102937d6231471b5dbb6204fe5129617082792ae468d01a3f362318"
private let fixCatalog = MarketCatalog(sections: [MarketSection(id: .crypto, title: "All", rows: [
    Market(symbol: "BTC", name: "Bitcoin"),
    Market(symbol: "ETH", name: "Ethereum"),
])])

// MARK: - L7: one secret check for the app

@Suite("Fix L7: a private key, however it is named")
struct FixSecretTests {
    /// Security L7 (2): `privatekey: <64 hex>` and `my pk is <64 hex>` used to pass.
    @Test func aKeyNamedInOneWordIsCaught() {
        for text in ["privatekey: " + fixKey, "my pk is " + fixKey, "private_key=0x" + fixKey,
                     "PK " + fixKey, "PrivateKey: 0x" + fixKey] {
            #expect(AskSecret.found(in: text) == .key, "\(text)")
            #expect(AskReader.read(text) == .problem(AskSecret.keySentence), "\(text)")
        }
    }

    /// The other way round: a transaction beside ordinary words is still a question.
    @Test func aTransactionIsStillAQuestion() {
        for text in ["what happened in 0x" + fixKey + " on Base", "tx " + fixKey, "explain 0x" + fixKey,
                     "did my pkg ship in " + fixKey] {
            #expect(AskSecret.found(in: text) == nil, "\(text)")
        }
    }
}

// MARK: - L2: what typing sends

@Suite("Fix L2: what typing in the bar sends")
struct FixBarLookupTests {
    /// The start of an address is not a ticker. Before: "0x5aAeb605" went to the quotes
    /// route as a symbol after a 0.4 second pause.
    @Test func theStartOfAnAddressIsNeverLookedUp() {
        for text in ["0x", "0x5", "0x5aAe", "0x5aAeb605", "0X5AAEB605", " 0x5aAeb605 "] {
            #expect(OneBar.lookup(text, catalog: fixCatalog) == nil, "\(text)")
        }
    }

    /// Digits alone are a code, an amount or a phone number, never a market.
    @Test func digitsAloneAreNeverLookedUp() {
        for text in ["12", "482913", "0044207946", "2026"] {
            #expect(OneBar.lookup(text, catalog: fixCatalog) == nil, "\(text)")
        }
    }

    /// What is still looked up: one word of 2 to 10 letters and digits that the bundled
    /// list lacks and that does not open a sentence.
    @Test func aTickerIsStillLookedUp() {
        #expect(OneBar.lookup("sky", catalog: fixCatalog) == "SKY")
        #expect(OneBar.lookup("1000pepe", catalog: fixCatalog) == "1000PEPE")
        #expect(OneBar.lookup("0g", catalog: fixCatalog) == "0G")
        #expect(OneBar.lookup("zrx", catalog: fixCatalog) == "ZRX")
        #expect(OneBar.lookup("eth", catalog: fixCatalog) == nil)
        #expect(OneBar.lookup("why", catalog: fixCatalog) == nil)
        #expect(OneBar.lookup("why is sky up", catalog: fixCatalog) == nil)
    }

    /// Whatever the bar may send, `LiveSearch` asks about nothing else: the same rule
    /// decides both, so the screen and the request cannot disagree.
    @MainActor @Test func liveSearchAsksNothingAboutAnAddressOrACode() async {
        let asked = FixAsked()
        let live = LiveSearch(pause: .zero) { symbol in
            await asked.add(symbol)
            return nil
        }
        for text in ["0x5aAeb605", "482913", "why", "what is sky"] {
            await live.update(text: text, catalog: fixCatalog)
            #expect(live.state == .idle, "\(text)")
            #expect(live.subject == nil)
        }
        #expect(await asked.symbols.isEmpty)
        await live.update(text: "sky", catalog: fixCatalog)
        #expect(await asked.symbols == ["SKY"])
    }
}

private actor FixAsked {
    private(set) var symbols: [String] = []
    func add(_ symbol: String) { symbols.append(symbol) }
}

// MARK: - L1: a Return that waited

@Suite("Fix L1: a waiting Return fires only where it was pressed")
struct FixWaitingReturnTests {
    private let sky = Market(symbol: "SKY", name: "SKY")
    private let start = ContinuousClock.now

    private func standing(after seconds: Double = 1, barOpen: Bool = true, onMarketsList: Bool = true, covered: Bool = false) -> OneBar.Standing {
        OneBar.Standing(barOpen: barOpen, onMarketsList: onMarketsList, covered: covered, now: start + .seconds(seconds))
    }

    private var waited: OneBar.WaitingReturn { OneBar.WaitingReturn("SKY", pressed: start) }

    /// Still on the bar, a moment later: the press does what Return meant.
    @Test func itFiresWhileThePersonIsStillThere() {
        #expect(OneBar.afterWaiting(for: waited, leading: .market(sky), standing: standing()) == .open(sky))
        #expect(OneBar.afterWaiting(for: waited, leading: .ask("sky"), standing: standing()) == .ask("sky"))
        #expect(OneBar.afterWaiting(for: waited, leading: .wait("SKY"), standing: standing()) == .keepWaiting)
        #expect(OneBar.afterWaiting(for: waited, leading: .market(sky), standing: standing(after: 3)) == .open(sky))
    }

    /// Security L1: the answer (or the timeout) lands after the person has moved on.
    /// Before, each of these submitted the word with nothing pressed at that moment.
    @Test func itIsForgottenOnceThePersonHasMovedOn() {
        for leading in [OneBar.Leading.market(sky), .ask("sky")] {
            // The bar was closed.
            #expect(OneBar.afterWaiting(for: waited, leading: leading, standing: standing(barOpen: false)) == .forget)
            // Another tab, a page from the menu, or a chart pushed over the list.
            #expect(OneBar.afterWaiting(for: waited, leading: leading, standing: standing(onMarketsList: false)) == .forget)
            // A sheet is up (a trade on its review, the prompt, the account flow).
            #expect(OneBar.afterWaiting(for: waited, leading: leading, standing: standing(covered: true)) == .forget)
            // Too late: the request timed out long after the press.
            #expect(OneBar.afterWaiting(for: waited, leading: leading, standing: standing(after: 3.1)) == .forget)
            #expect(OneBar.afterWaiting(for: waited, leading: leading, standing: standing(after: 60)) == .forget)
        }
        // Even "still waiting" is forgotten then, so nothing is left to fire later.
        #expect(OneBar.afterWaiting(for: waited, leading: .wait("SKY"), standing: standing(after: 10)) == .forget)
        #expect(OneBar.afterWaiting(for: waited, leading: .wait("SKY"), standing: standing(covered: true)) == .forget)
    }

    /// Typing something else still forgets the press, as before.
    @Test func typingStillForgetsIt() {
        #expect(OneBar.afterWaiting(for: waited, leading: .ask("sky is up"), standing: standing()) == .forget)
        #expect(OneBar.afterWaiting(for: waited, leading: .nothing, standing: standing()) == .forget)
    }

    @Test func patienceIsAFewSeconds() {
        #expect(OneBar.WaitingReturn.patience == .seconds(3))
    }
}

// MARK: - L3: a page asked for under a sheet

@Suite("Fix L3: a link never moves the screen under a sheet")
struct FixPageUnderSheetTests {
    @Test func aPageDoesNotOpenWhileASheetIsUp() {
        #expect(AppRouter.pageMayOpen(sheetUp: true) == false)
        #expect(AppRouter.pageMayOpen(sheetUp: false) == true)
    }

    /// A refused request leaves the router on what the screen already shows.
    @Test func aRefusedPageChangesNothing() {
        #expect(AppRouter.tabToKeep(page: nil, bar: .markets) == .markets)
        #expect(AppRouter.tabToKeep(page: nil, bar: .wallet) == .wallet)
        // About is open and a pair link asks for Links: About stays.
        #expect(AppRouter.tabToKeep(page: .about, bar: .wallet) == .about)
        // What is kept is never a page that was not already open.
        for bar in [RootView.Tab.markets, .wallet] {
            #expect(Shell.page(for: AppRouter.tabToKeep(page: nil, bar: bar)) == nil)
        }
    }
}

// MARK: - L9: a made-up address never reaches the live site

@Suite("Fix L9: the stand-in wallet's address stays on the phone")
struct FixStandInAddressTests {
    private let base = URL(string: "https://www.pantessa.com")!
    private let standIn = "0x8f3a1B2c3D4e5F60718293a4B5c6D7e8F9a02E4f"

    private struct Quiet: TalkTransport {
        func post(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) { throw TalkFailure.offline }
    }

    private func body(_ client: TalkClient) throws -> [String: Any] {
        let request = client.request(for: TalkAsk(message: "What does Lido do?", walletAddress: standIn))
        let data = try #require(request.httpBody)
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return try #require(object)
    }

    /// `-talkLive YES` on a stand-in launch: the words go, the made-up address does not.
    /// (Building the request opens no connection.)
    @Test func theLiveSiteNeverGetsAMadeUpAddress() throws {
        let sent = try body(TalkClient(base: base, transport: TalkLive(), madeUpWallet: true))
        #expect(sent["walletAddress"] == nil)
        #expect(sent["message"] as? String == "What does Lido do?")
    }

    /// A real wallet's address still goes with a question, as the line above Go says.
    @Test func aRealWalletsAddressStillGoes() throws {
        let sent = try body(TalkClient(base: base, transport: TalkLive(), madeUpWallet: false))
        #expect(sent["walletAddress"] as? String == standIn)
    }

    /// A fixture talks to nothing, so it keeps the whole body for tests and screenshots.
    @Test func aFixtureKeepsTheWholeBody() throws {
        let sent = try body(TalkClient(base: base, transport: Quiet(), madeUpWallet: true))
        #expect(sent["walletAddress"] as? String == standIn)
    }

    @Test func theRule() {
        #expect(TalkClient.sendsWallet(live: true, madeUpWallet: true) == false)
        #expect(TalkClient.sendsWallet(live: true, madeUpWallet: false))
        #expect(TalkClient.sendsWallet(live: false, madeUpWallet: true))
        #expect(TalkClient.sendsWallet(live: false, madeUpWallet: false))
    }

    /// The live transport refuses to run inside a test, whatever was built by mistake.
    @Test func theLiveTransportDoesNotRunInATest() async {
        guard TalkLive.underTest else {
            Issue.record("the live transport does not know it is under test")
            return
        }
        await #expect(throws: TalkFailure.self) {
            _ = try await TalkLive().post(URLRequest(url: base))
        }
    }
}

// MARK: - L8: what Go sends

@Suite("Fix L8: the line above Go says what Go sends")
struct FixWhatGoSendsTests {
    /// The line promises an address goes exactly when the client would send one.
    @Test func theLineNamesTheAddressWheneverOneGoes() throws {
        let question = try #require(AskReading.of("what is the best yield on USDC?"))
        #expect(question.kind == .talk)
        #expect(question.detail(connected: false) == "Go sends your words to Pantessa. Nothing is signed.")
        #expect(question.detail(connected: true) == "Go sends your words and your wallet address to Pantessa. Nothing is signed.")
        // No wallet: no address in the body. A wallet: its address in the body.
        #expect(TalkBody.object(TalkAsk(message: "x", walletAddress: nil))["walletAddress"] == nil)
        let wallet = "0x7eCA937acC3E65a7f12bF50dBA2015E551Ab261c"
        #expect(TalkBody.object(TalkAsk(message: "x", walletAddress: TalkBody.address(wallet)))["walletAddress"] as? String == wallet)
    }

    /// Nothing but these fields is ever in a turn: no token, no device, no email.
    @Test func aTurnCarriesOnlyTheseFields() {
        let ask = TalkAsk(message: "x", history: [TalkLine(role: .user, content: "a")], slugs: ["aave"],
                          walletAddress: "0x7eCA937acC3E65a7f12bF50dBA2015E551Ab261c", workingContext: Data(#"{"k":1}"#.utf8))
        let allowed: Set<String> = ["message", "history", "activeServers", "activeServerIds", "turnId", "walletAddress", "workingContext"]
        #expect(Set(TalkBody.object(ask).keys).isSubset(of: allowed))
        #expect(TalkBody.object(ask)["walletAddress"] != nil)
    }
}

// MARK: - L10: no runtime hook

@Suite("Fix L10: the Talk harness has no Objective-C hook")
struct FixTalkBootTests {
    /// `TalkBoot.m` registered a class at load time in every unoptimised build, and found
    /// its Swift half by name at run time. Both are gone: the harness is started from
    /// Swift, inside `#if DEBUG`, and only when the launch has `-talk`.
    @Test func nothingIsLoadedOrFoundByName() {
        #expect(NSClassFromString("TalkBootLoader") == nil)
        #expect(NSClassFromString("TalkBoot") == nil)
    }

    #if DEBUG
    /// A launch without `-talk` (this test process) arms nothing.
    @MainActor @Test func aLaunchWithoutTheArgumentArmsNothing() {
        #expect(DebugLaunch.talk == nil)
        TalkBoot.arm()
        _ = AppRouter()
        #expect(TalkBoot.armed == false)
    }
    #endif
}
