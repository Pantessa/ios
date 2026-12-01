import Foundation
import Testing
@testable import Pantessa

@Suite struct PKCETests {
    @Test func verifierIs43URLSafeCharacters() {
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        var seen = Set<String>()
        for _ in 0..<50 {
            let verifier = PKCE.verifier()
            #expect(verifier.count == 43)
            #expect(verifier.allSatisfy { allowed.contains($0) })
            seen.insert(verifier)
        }
        #expect(seen.count == 50, "every verifier is new")
    }

    /// RFC 7636, appendix B.
    @Test func challengeMatchesTheRFCVector() {
        #expect(PKCE.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    @Test func signInPageCarriesChallengeStateAndName() throws {
        let attempt = SignInAttempt(verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk", state: "st4te")
        let url = attempt.pageURL(base: URL(string: "http://localhost:4010")!, deviceName: "  Nate's iPhone  ")
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(components.scheme == "http")
        #expect(components.host == "localhost")
        #expect(components.port == 4010)
        #expect(components.path == "/app/connect")
        let items = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(items == [
            "challenge": "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM",
            "state": "st4te",
            "name": "Nate's iPhone",
        ])
        #expect(!url.absoluteString.contains(attempt.verifier), "the verifier never leaves the app in a URL")
    }

    @Test func everyAttemptHasItsOwnState() {
        #expect(SignInAttempt().state != SignInAttempt().state)
        #expect(SignInAttempt().state.count >= 16)
    }

    @Test func deviceNameFollowsTheServerRule() {
        #expect(DeviceName.clean("   ") == "iPhone")
        #expect(DeviceName.clean(String(repeating: "a", count: 60)).count == 40)
    }
}

@Suite struct PairCodeTests {
    @Test(arguments: [
        ("abcd-efgh", "ABCDEFGH"),
        ("ABCDEFGH", "ABCDEFGH"),
        ("  abcd efgh \n", "ABCDEFGH"),
        ("AB-CD-23-45", "ABCD2345"),
        ("ABCD-EFGH-JKMN", "ABCDEFGH"),
        ("pantessa://pair?code=abcd-2345", "ABCD2345"),
        ("abc", "ABC"),
        ("", ""),
    ])
    func cleans(_ raw: String, _ expected: String) {
        #expect(PairCode.clean(raw) == expected)
    }

    @Test func dropsCharactersACodeNeverHas() {
        #expect(PairCode.clean("A0O1ILUB") == "AB")
        #expect(PairCode.hasStrayCharacters("ABC0"))
        #expect(!PairCode.hasStrayCharacters("abcd-2345"))
        #expect(PairCode.alphabet.count == 30)
    }

    @Test func aPastedWebAddressIsNotACode() {
        #expect(PairCode.clean("https://www.pantessa.com/app/pair") == "")
    }

    @Test func showsTheGroupingWhileTyping() {
        #expect(PairCode.display("abcd") == "ABCD")
        #expect(PairCode.display("abcde") == "ABCD-E")
        #expect(PairCode.display("abcdefgh") == "ABCD-EFGH")
        #expect(PairCode.display("ABCD-") == "ABCD", "the dash can be deleted")
        #expect(PairCode.isComplete("abcd-efgh"))
        #expect(!PairCode.isComplete("abcd-efg"))
    }

    @Test func aScanOnlyCountsWhenItIsAPairCode() {
        #expect(PairCode.fromScan("pantessa://pair?code=ABCD2345") == "ABCD2345")
        #expect(PairCode.fromScan("abcd-2345") == "ABCD2345")
        #expect(PairCode.fromScan("https://example.com/ABCDEFGHJK") == nil)
        #expect(PairCode.fromScan("WIFI:S:HomeNetwork;T:WPA;P:pass;;") == nil)
        #expect(PairCode.fromScan("ABCD-234O") == nil)
    }
}

@Suite struct ConnectLinkTests {
    private let code = String(repeating: "ab12", count: 16)

    @Test func readsASignInCallback() throws {
        let url = try #require(URL(string: "pantessa://connect?code=\(code)&state=xyz"))
        #expect(ConnectLink(url: url) == .signIn(code: code, state: "xyz"))
    }

    @Test func readsAPairLink() throws {
        let url = try #require(URL(string: "pantessa://pair?code=abcd-2345"))
        #expect(ConnectLink(url: url) == .pair(code: "ABCD2345"))
        let upper = try #require(URL(string: "PANTESSA://pair?code=ABCD2345"))
        #expect(ConnectLink(url: upper) == .pair(code: "ABCD2345"))
    }

    @Test(arguments: [
        "pantessa://connect?code=abc&state=xyz",
        "pantessa://connect?state=xyz",
        "pantessa://connect?code=ab12ab12ab12ab12ab12",
        "pantessa://pair?code=ABC",
        "pantessa://pair",
        "pantessa://trade?code=ABCD2345",
        "https://www.pantessa.com/connect?code=ab12ab12ab12ab12ab12&state=xyz",
        "other://pair?code=ABCD2345",
    ])
    func ignoresEverythingElse(_ raw: String) throws {
        let url = try #require(URL(string: raw))
        #expect(ConnectLink(url: url) == nil)
    }

    @Test func aCallbackWithSomeoneElsesStateGivesNoCode() throws {
        let attempt = SignInAttempt(verifier: "v", state: "mine")
        let good = try #require(ConnectLink(url: URL(string: "pantessa://connect?code=\(code)&state=mine")!))
        let wrong = try #require(ConnectLink(url: URL(string: "pantessa://connect?code=\(code)&state=theirs")!))
        #expect(good.signInCode(for: attempt) == code)
        #expect(wrong.signInCode(for: attempt) == nil)
        #expect(good.signInCode(for: nil) == nil, "no sign-in was started")
        #expect(ConnectLink.pair(code: "ABCD2345").signInCode(for: attempt) == nil)
    }
}

@Suite struct CredentialTests {
    private let hex = String(repeating: "0a1b", count: 16)

    @Test func tellsATokenFromAKey() {
        #expect(Credential(stored: "yfa_\(hex)") == .deviceToken("yfa_\(hex)"))
        #expect(Credential(stored: "yf_\(hex)\n") == .accessKey("yf_\(hex)"))
        #expect(Credential(stored: "yfa_\(hex)")?.isDeviceToken == true)
        #expect(Credential(stored: "yf_\(hex)")?.isDeviceToken == false)
        #expect(Credential(stored: "yfa_short") == nil)
        #expect(Credential(stored: "demo") == nil)
    }

    @Test func shortensAnAddress() {
        #expect(WalletAddress.short("0x8f3a41c07d2be95a66f01c2d94e7b35a0c1d2e4f") == "0x8f3a…2e4f")
    }
}

@Suite struct AppRouteDecoding {
    @Test func readsTheTokenBody() throws {
        let hex = String(repeating: "c3", count: 32)
        let json = Data(#"{"token":"yfa_\#(hex)","address":"0x8f3a41c07d2be95a66f01c2d94e7b35a0c1d2e4f","deviceId":"dev_123"}"#.utf8)
        let response = try JSONDecoder().decode(AppTokenResponse.self, from: json)
        #expect(response.token == "yfa_\(hex)")
        #expect(response.address == "0x8f3a41c07d2be95a66f01c2d94e7b35a0c1d2e4f")
        #expect(response.deviceId?.value == "dev_123")
    }

    @Test func readsANumericDeviceId() throws {
        let json = Data(#"{"token":"t","address":"0xabc","deviceId":42}"#.utf8)
        #expect(try JSONDecoder().decode(AppTokenResponse.self, from: json).deviceId?.value == "42")
    }

    @Test func readsMeWithAndWithoutAHandle() throws {
        let with = Data(#"{"address":"0xabc","handle":"nate","device":{"id":"d1","name":"Nate's iPhone","createdAt":"2026-11-30T13:00:00.000Z"}}"#.utf8)
        let me = try JSONDecoder().decode(AppMeResponse.self, from: with)
        #expect(me.address == "0xabc")
        #expect(me.handle == "nate")
        #expect(me.device?.name == "Nate's iPhone")
        #expect(me.device?.id?.value == "d1")

        let without = Data(#"{"address":"0xabc","handle":null,"device":{"id":7,"name":"iPhone","createdAt":"2026-11-30T13:00:00.000Z"}}"#.utf8)
        let bare = try JSONDecoder().decode(AppMeResponse.self, from: without)
        #expect(bare.handle == nil)
        #expect(bare.device?.id?.value == "7")
    }

    /// What the local server answered a brand-new wallet on 2026-11-30.
    @Test func aWalletWithNoLinksYetStillDecodes() throws {
        let response = try JSONDecoder().decode(CreatorLinksResponse.self, from: Data(#"{"links":[]}"#.utf8))
        #expect(response.links.isEmpty)
        #expect(response.earnings.totalEarnedUsd == 0)
        #expect(response.earnings.minClaimUsd == 10)
        let handle = try JSONDecoder().decode(CreatorHandleResponse.self, from: Data(#"{"handle":null,"brand":null}"#.utf8))
        #expect(handle.handle == nil)
    }

    @Test func mapsTheSitesErrors() {
        func body(_ code: String) -> Data { Data(#"{"error":"\#(code)"}"#.utf8) }
        #expect(APIError(status: 200, body: Data()) == nil)
        #expect(APIError(status: 401, body: body("unauthorized")) == .unauthorized)
        #expect(APIError(status: 400, body: body("invalid_or_expired")) == .invalidCode)
        #expect(APIError(status: 400, body: body("bad_request")) == .http(400))
        #expect(APIError(status: 429, body: body("rate_limited")) == .rateLimited)
        #expect(APIError(status: 400, body: body("too_many_devices")) == .tooManyDevices)
        #expect(APIError(status: 502, body: Data("<html>".utf8)) == .http(502))
    }
}

// MARK: - The account against a pretend site

/// Answers every request from a table, so the account can be driven without a network.
final class StubSite: URLProtocol {
    struct Answer {
        var status = 200
        var body = "{}"
    }

    nonisolated(unsafe) static var answers: [String: Answer] = [:]
    nonisolated(unsafe) static var seen: [URLRequest] = []
    private static let lock = NSLock()

    static func reset(_ answers: [String: Answer]) {
        lock.lock(); defer { lock.unlock() }
        self.answers = answers
        seen = []
    }

    static func requests(_ key: String) -> [URLRequest] {
        lock.lock(); defer { lock.unlock() }
        return seen.filter { "\($0.httpMethod ?? "GET") \($0.url?.path ?? "")" == key }
    }

    static func client() -> APIClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubSite.self]
        return APIClient(session: URLSession(configuration: config), base: URL(string: "https://stub.test")!)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let key = "\(request.httpMethod ?? "GET") \(request.url?.path ?? "")"
        Self.lock.lock()
        Self.seen.append(request)
        let answer = Self.answers[key] ?? Answer(status: 404, body: #"{"error":"not_found"}"#)
        Self.lock.unlock()
        let response = HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(answer.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor
@Suite(.serialized) struct AccountTests {
    private let token = "yfa_" + String(repeating: "d4", count: 32)
    private let address = "0x8f3a41c07d2be95a66f01c2d94e7b35a0c1d2e4f"

    private func defaults() -> UserDefaults {
        let name = "AccountTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private var tokenBody: String { #"{"token":"\#(token)","address":"\#(address)","deviceId":"d1"}"# }
    private var meBody: String { #"{"address":"\#(address)","handle":"nate","device":{"id":"d1","name":"iPhone","createdAt":"2026-11-30T13:00:00.000Z"}}"# }

    @Test func pairingSavesTheTokenAndLoadsWhoItIs() async {
        StubSite.reset([
            "POST /api/app/token": .init(body: tokenBody),
            "GET /api/app/me": .init(body: meBody),
        ])
        let vault = MemoryVault()
        let store = defaults()
        let account = Account(api: StubSite.client(), vault: vault, defaults: store)
        #expect(!account.isConnected)

        await account.pair(code: "abcd-2345")

        #expect(account.isConnected)
        #expect(account.credential == .deviceToken(token))
        #expect(account.method == .paired)
        #expect(account.address == address)
        #expect(account.handle == "nate")
        #expect(account.problem == nil)
        #expect(vault.read() == token)
        #expect(StubSite.requests("GET /api/app/me").first?.value(forHTTPHeaderField: "Authorization") == "Bearer \(token)")

        // The next launch finds the same connection.
        let again = Account(api: StubSite.client(), vault: vault, defaults: store)
        #expect(again.credential == .deviceToken(token))
        #expect(again.method == .paired)
        #expect(again.address == address)
    }

    @Test func aWrongCodeSaysSoAndSavesNothing() async {
        StubSite.reset(["POST /api/app/token": .init(status: 400, body: #"{"error":"invalid_or_expired"}"#)])
        let vault = MemoryVault()
        let account = Account(api: StubSite.client(), vault: vault, defaults: defaults())
        await account.pair(code: "ABCD2345")
        #expect(!account.isConnected)
        #expect(account.problem?.kind == .pairCode)
        #expect(account.problem?.message == "That code did not work. Codes last five minutes. Get a new one on your computer.")
        #expect(account.problem?.retry == nil, "a dead code is not retried")
        #expect(account.activity == .idle)
        #expect(vault.read() == nil)
    }

    @Test func rateLimitAndServerErrorsOfferARetry() async {
        let account = Account(api: StubSite.client(), vault: MemoryVault(), defaults: defaults())

        StubSite.reset(["POST /api/app/token": .init(status: 429, body: #"{"error":"rate_limited"}"#)])
        await account.pair(code: "ABCD2345")
        #expect(account.problem?.kind == .rateLimited)
        #expect(account.problem?.retry == .pair(code: "ABCD2345"))

        StubSite.reset(["POST /api/app/token": .init(status: 500, body: "oops")])
        await account.retry()
        #expect(account.problem?.kind == .server)

        StubSite.reset(["POST /api/app/token": .init(body: tokenBody), "GET /api/app/me": .init(body: meBody)])
        await account.retry()
        #expect(account.isConnected)
        #expect(account.problem == nil)
    }

    @Test func a401OnAReadSignsThePhoneOut() async {
        StubSite.reset(["GET /api/app/me": .init(status: 401, body: #"{"error":"unauthorized"}"#)])
        let vault = MemoryVault(token)
        let account = Account(api: StubSite.client(), vault: vault, defaults: defaults())
        #expect(account.isConnected)

        await account.refreshIdentity()

        #expect(!account.isConnected)
        #expect(account.bearer == nil)
        #expect(account.notice == Account.removedNotice)
        #expect(vault.read() == nil, "the dead token is forgotten")
    }

    @Test func a401OnTheLinksReadIsReportedAsUnauthorized() async {
        StubSite.reset(["GET /api/intent-links": .init(status: 401, body: #"{"error":"unauthorized"}"#)])
        let store = LinksStore(api: StubSite.client())
        await store.refresh(key: token)
        #expect(store.error == .unauthorized)
    }

    @Test func aServerHiccupKeepsThePhoneConnected() async {
        StubSite.reset(["GET /api/app/me": .init(status: 503, body: "")])
        let vault = MemoryVault(token)
        let account = Account(api: StubSite.client(), vault: vault, defaults: defaults())
        await account.refreshIdentity()
        #expect(account.isConnected)
        #expect(account.notice == nil)
    }

    @Test func signOutTellsTheSiteAndForgets() async {
        StubSite.reset(["DELETE /api/app/me": .init(body: #"{"ok":true}"#)])
        let vault = MemoryVault(token)
        let account = Account(api: StubSite.client(), vault: vault, defaults: defaults())
        await account.signOut()
        #expect(!account.isConnected)
        #expect(vault.read() == nil)
        #expect(account.notice == nil, "signing out yourself needs no notice")
        #expect(StubSite.requests("DELETE /api/app/me").first?.value(forHTTPHeaderField: "Authorization") == "Bearer \(token)")
    }

    @Test func signOutStillForgetsWhenTheSiteCannotBeReachedAndSaysSo() async {
        StubSite.reset(["DELETE /api/app/me": .init(status: 500, body: "")])
        let vault = MemoryVault(token)
        let account = Account(api: StubSite.client(), vault: vault, defaults: defaults())
        await account.signOut()
        #expect(!account.isConnected)
        #expect(vault.read() == nil)
        #expect(account.notice == "This iPhone is signed out. Remove it at pantessa.com/app/pair when you are back online.")
    }

    @Test func signOutOfAPhoneTheSiteAlreadyForgotNeedsNoNotice() async {
        StubSite.reset(["DELETE /api/app/me": .init(status: 401, body: #"{"error":"unauthorized"}"#)])
        let account = Account(api: StubSite.client(), vault: MemoryVault(token), defaults: defaults())
        await account.signOut()
        #expect(!account.isConnected)
        #expect(account.notice == nil)
    }

    @Test func aFullAccountGetsItsOwnSentence() async {
        StubSite.reset(["POST /api/app/token": .init(status: 400, body: #"{"error":"too_many_devices"}"#)])
        let account = Account(api: StubSite.client(), vault: MemoryVault(), defaults: defaults())
        await account.pair(code: "ABCD2345")
        #expect(account.problem?.kind == .tooManyDevices)
        #expect(account.problem?.message == "This account already has 10 phones. Remove one at pantessa.com/app/pair.")
        #expect(!account.isConnected)
    }

    @Test func aKeySavedByVersionOneStillConnects() {
        let key = "yf_" + String(repeating: "a1", count: 32)
        let account = Account(api: StubSite.client(), vault: MemoryVault(key), defaults: defaults())
        #expect(account.credential == .accessKey(key))
        #expect(account.method == .key)
        #expect(account.bearer == key)
    }

    @Test func aStrayConnectLinkIsIgnored() async throws {
        StubSite.reset(["POST /api/app/token": .init(body: tokenBody), "GET /api/app/me": .init(body: meBody)])
        let account = Account(api: StubSite.client(), vault: MemoryVault(), defaults: defaults())

        // Nobody pressed "Sign in", so no state is ours.
        let stray = try #require(URL(string: "pantessa://connect?code=\(String(repeating: "ab12", count: 16))&state=theirs"))
        #expect(await account.open(stray) == false)
        #expect(!account.isConnected)
        #expect(StubSite.requests("POST /api/app/token").isEmpty, "the code is never sent")
        #expect(account.attention == 0)
    }

    /// Anyone can send a pair link. Opening one must never connect the phone by itself.
    @Test func aPairLinkOnlyOffersTheCodeAndNeverPairsByItself() async throws {
        StubSite.reset(["POST /api/app/token": .init(body: tokenBody), "GET /api/app/me": .init(body: meBody)])
        let account = Account(api: StubSite.client(), vault: MemoryVault(), defaults: defaults())

        let pair = try #require(URL(string: "pantessa://pair?code=ABCD-2345"))
        #expect(await account.open(pair))

        #expect(StubSite.requests("POST /api/app/token").isEmpty, "the token route is not called")
        #expect(!account.isConnected)
        #expect(account.activity == .idle)
        #expect(account.offeredPairCode == "ABCD2345")
        #expect(account.attention == 1, "the pair screen is shown")

        // The person presses Pair: now, and only now, the code is sent.
        let code = try #require(account.takeOfferedPairCode())
        #expect(account.offeredPairCode == nil)
        await account.pair(code: code)
        #expect(StubSite.requests("POST /api/app/token").count == 1)
        #expect(account.isConnected)
    }

    @Test func aPairLinkDoesNothingToAConnectedPhone() async throws {
        StubSite.reset([:])
        let account = Account(api: StubSite.client(), vault: MemoryVault(token), defaults: defaults())
        #expect(await account.open(try #require(URL(string: "pantessa://pair?code=ABCD-2345"))))
        #expect(account.offeredPairCode == nil)
        #expect(account.credential == .deviceToken(token))
        #expect(StubSite.requests("POST /api/app/token").isEmpty)
    }
}

@Suite struct RedirectGuardTests {
    private func request(_ url: String, token: Bool) -> URLRequest {
        var request = URLRequest(url: URL(string: url)!)
        if token { request.setValue("Bearer yfa_x", forHTTPHeaderField: "Authorization") }
        return request
    }

    @Test func aRequestWithTheTokenIsNeverFollowedToAnotherHost() {
        let signedIn = request("https://www.pantessa.com/api/app/me", token: true)
        #expect(!RedirectGuard.allows(from: signedIn, to: request("https://evil.example/api/app/me", token: false)))
        #expect(!RedirectGuard.allows(from: signedIn, to: request("http://www.pantessa.com/api/app/me", token: false)), "not down to http either")
        #expect(!RedirectGuard.allows(from: signedIn, to: request("https://pantessa.com/api/app/me", token: false)))
        #expect(RedirectGuard.allows(from: signedIn, to: request("https://www.pantessa.com/api/app/me/", token: false)))
    }

    @Test func publicReadsFollowRedirectsAsBefore() {
        let open = request("https://www.pantessa.com/api/quotes", token: false)
        #expect(RedirectGuard.allows(from: open, to: request("https://cdn.example/quotes", token: false)))
    }
}
