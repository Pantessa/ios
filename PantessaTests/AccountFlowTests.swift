import Foundation
import Testing
@testable import Pantessa

/// Answers 200 `{}` to everything, so a sign-out reaches "the site" without a network.
private final class OKSite: URLProtocol {
    static func client() -> APIClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [OKSite.self]
        return APIClient(session: URLSession(configuration: config), base: URL(string: "https://ok.test")!)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"ok":true}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor
private final class FakeWallet: NativeSignIn {
    var state: NativeSignInState = .ready(address: "0x8f3a41c07d2be95a66f01c2d94e7b35a0c1d2e4f")
    var signOuts = 0
    var token: AppTokenResponse?

    func signIn(_ method: SignInMethod, email: String?) async {}
    func verifyEmail(code: String) async {}
    func restore() async {}
    func retry() async {}
    func signOut() async {
        signOuts += 1
        state = .signedOut
    }
    func deviceToken(deviceName: String) async throws -> AppTokenResponse {
        guard let token else { throw APIError.offline }
        return token
    }
}

@Suite struct SignInPageTests {
    private let attempt = SignInAttempt(verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk", state: "st4te")
    private let base = URL(string: "https://www.pantessa.com")!

    private func items(_ url: URL) -> [String: String] {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        return Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
    }

    @Test(arguments: [(SignInMethod.apple, "apple"), (.google, "google"), (.email, "email")])
    func aProviderButtonAddsStart(method: SignInMethod, value: String) {
        let url = attempt.pageURL(base: base, deviceName: "iPhone", start: method)
        #expect(url.path == "/app/connect")
        #expect(items(url) == [
            "challenge": "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM",
            "state": "st4te",
            "name": "iPhone",
            "start": value,
        ])
        #expect(!url.absoluteString.contains(attempt.verifier), "the verifier never leaves the app in a URL")
    }

    @Test func noProviderMeansNoStart() {
        #expect(items(attempt.pageURL(base: base, deviceName: "iPhone"))["start"] == nil)
    }

    @Test func theProvidersComeInTheAgreedOrder() {
        #expect(SignInMethod.allCases == [.apple, .google, .email])
    }
}

@Suite struct AccountFlowCopyTests {
    @Test func onlyTheHeadingAndSentenceChangeWithTheReason() {
        #expect(AccountFlow.Reason.firstRun.heading == "Create an account or log in")
        #expect(AccountFlow.Reason.manual.heading == "Create an account or log in")
        #expect(AccountFlow.Reason.links.heading == "Log in to see your links")
        #expect(AccountFlow.Reason.reconnect(nil).heading == "Log in again")
        #expect(AccountFlow.Reason.trade.heading == "Log in to trade")
        #expect(AccountFlow.Reason.reconnect("Removed.").sentence == "Removed.")
        #expect(!AccountFlow.Reason.reconnect(nil).sentence.isEmpty)
    }

    @Test func noCopyBreaksTheRules() {
        let reasons: [AccountFlow.Reason] = [.firstRun, .links, .reconnect(nil), .reconnect(Account.removedNotice), .trade, .manual]
        let all = reasons.flatMap { [$0.heading, $0.sentence] } + [AccountFlow.newHere, AccountFlow.readOnlyPromise]
        for text in all {
            let lower = text.lowercased()
            for banned in ["yeetful", "profit", "seed", "private key", "guarantee", "earn more"] {
                #expect(!lower.contains(banned), "\(text)")
            }
        }
    }

    @Test func theWalletSwitchIsOffByDefault() {
        // Tests run in a simulator, where the default is off.
        #expect(Features.walletDefault == false)
        #expect(Features.wallet == false)
    }

    @Test func theWalletSwitchOrder() throws {
        let name = "features-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        // Nothing set: the default for the place the build runs.
        #expect(Features.wallet(in: defaults, fallback: true) == true)
        #expect(Features.wallet(in: defaults, fallback: false) == false)
        // The About toggle beats the default, both ways.
        defaults.set(false, forKey: Features.walletKey)
        #expect(Features.wallet(in: defaults, fallback: true) == false)
        defaults.set(true, forKey: Features.walletKey)
        #expect(Features.wallet(in: defaults, fallback: false) == true)
        // `-wallet NO` beats the toggle for that launch.
        defaults.set("NO", forKey: "wallet")
        #expect(Features.wallet(in: defaults, fallback: true) == false)
        defaults.set("YES", forKey: "wallet")
        defaults.set(false, forKey: Features.walletKey)
        #expect(Features.wallet(in: defaults, fallback: false) == true)
    }
}

/// One sign-out, one signed-out state: whatever ends the connection leaves the
/// account, the watchlists, the links and the wallet the same way.
@MainActor
@Suite struct OneSignedOutStateTests {
    private let token = "yfa_" + String(repeating: "d4", count: 32)

    private struct World {
        let account: Account
        let markets: MarketsStore
        let links: LinksStore
        let wallet: FakeWallet
        let vault: MemoryVault
    }

    private func connected() -> World {
        let name = "OneSignedOutStateTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let vault = MemoryVault(token)
        let account = Account(api: OKSite.client(), vault: vault, defaults: defaults)
        let markets = MarketsStore(api: OKSite.client(), defaults: defaults)
        let links = LinksStore(api: OKSite.client())
        let wallet = FakeWallet()
        // The same wiring as `RootView`.
        account.onSignedOut = {
            markets.clearAccountLists()
            links.clearMine()
        }
        account.native = wallet
        markets.setAccountLists([AccountWatchlist(id: "a1", name: "Majors", symbols: ["BTC"])])
        if let sample = DebugLaunch.sampleLinks { links.adopt(sample) }
        return World(account: account, markets: markets, links: links, wallet: wallet, vault: vault)
    }

    private func expectSignedOut(_ world: World, walletToo: Bool = true) {
        #expect(!world.account.isConnected)
        #expect(world.account.bearer == nil)
        #expect(world.account.connectionID == nil)
        #expect(world.account.credential == nil)
        #expect(world.account.address == nil)
        #expect(world.account.handle == nil)
        #expect(world.account.method == nil)
        #expect(world.account.deviceName == nil)
        #expect(world.account.activity == .idle)
        #expect(world.account.problem == nil)
        #expect(world.vault.read() == nil)
        #expect(world.markets.accountLists.isEmpty)
        #expect(world.markets.chosenList == nil)
        #expect(world.markets.activeAccountList == nil)
        #expect(world.links.mine == nil)
        if walletToo {
            #expect(world.wallet.signOuts == 1)
            #expect(world.wallet.state == .signedOut)
        }
    }

    @Test func theWorldStartsConnected() {
        let world = connected()
        #expect(world.account.isConnected)
        #expect(world.markets.chosenList == "a1")
        #expect(world.links.mine != nil)
    }

    /// The account screen, Links and About all show the same `SignOutButton`,
    /// which calls this one function.
    @Test func signOutLandsInTheSignedOutState() async {
        let world = connected()
        await world.account.signOut()
        expectSignedOut(world)
        #expect(world.account.notice == nil)
    }

    @Test func aRemovedPhoneLandsInTheSameStateWithItsNotice() async {
        let world = connected()
        world.account.connectionEnded()
        for _ in 0..<50 { await Task.yield() }
        // Lane join: the site forgot this iPhone, not the person. The wallet session
        // stays, so "Log in again" is one tap; only Sign out ends it.
        expectSignedOut(world, walletToo: false)
        #expect(world.wallet.signOuts == 0)
        #expect(world.account.notice == Account.removedNotice)
        #expect(AccountFlow.Reason.reconnect(world.account.notice).sentence == Account.removedNotice)
    }

    @Test func signingOutTwiceChangesNothingMore() async {
        let world = connected()
        await world.account.signOut()
        await world.account.signOut()
        #expect(!world.account.isConnected)
        #expect(world.markets.accountLists.isEmpty)
        #expect(world.links.mine == nil)
    }

    @Test func anInAppSignInEndsAsTheSameConnectedAccount() async {
        let world = connected()
        await world.account.signOut()
        world.wallet.state = .ready(address: "0x8f3a41c07d2be95a66f01c2d94e7b35a0c1d2e4f")
        world.wallet.token = AppTokenResponse(token: token, address: "0x8f3a41c07d2be95a66f01c2d94e7b35a0c1d2e4f", deviceId: nil)
        await world.account.finishNative()
        #expect(world.account.isConnected)
        #expect(world.account.credential == .deviceToken(token))
        #expect(world.account.method == .wallet)
        #expect(world.vault.read() == token)
    }

    @Test func anInAppSignInThatCannotGetATokenSaysSo() async {
        let world = connected()
        await world.account.signOut()
        world.wallet.token = nil
        await world.account.finishNative()
        #expect(!world.account.isConnected)
        #expect(world.account.problem?.kind == .offline)
    }
}
