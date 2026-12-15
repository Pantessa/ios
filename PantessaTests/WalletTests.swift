import Foundation
import Testing
@testable import Pantessa

// Lane wallet-core (2026-11-30). No wallet-provider account, no network: a fake backend,
// `MockSigner`, and a stubbed site. Nothing here signs with a real key or sends.

// MARK: - Fakes

final class FakeBackend: WalletBackend, @unchecked Sendable {
    var signedIn = false
    var user = WalletUser(evmAddresses: ["0x8f3a41C07d2bE95A66f01C2d94E7B35A0C1D2E4f"], methods: [.email])
    var createdAddress = "0x00000000000000000000000000000000000000c1"
    var signError: WalletSDKError?
    var sendCodeError: WalletSDKError?
    var verifyError: WalletSDKError?

    private(set) var starts = 0
    private(set) var emailsSent: [String] = []
    private(set) var signed: [String] = []
    private(set) var sends = 0
    private(set) var creates = 0
    private(set) var signOuts = 0

    func start() async throws { starts += 1 }
    func isSignedIn() async -> Bool { signedIn }
    func setListener(_ listener: @escaping @Sendable (WalletEvent) -> Void) async {}
    func sendEmailCode(_ email: String) async throws -> String {
        if let sendCodeError { throw sendCodeError }
        emailsSent.append(email)
        return "flow-1"
    }
    func verifyEmailCode(flowId: String, code: String) async throws -> Bool {
        if let verifyError { throw verifyError }
        signedIn = true
        return false
    }
    /// fix-ios #3: what an OAuth start does in the fake.
    var oauthSignsIn = false
    var oauthFlow: String?
    var callbackSignsIn = true
    private(set) var callbacks = 0
    func signInWithOAuth(_ provider: WalletOAuthProvider) async throws { _ = try await signInWithOAuthFlow(provider) }
    func signInWithOAuthFlow(_ provider: WalletOAuthProvider) async throws -> String? {
        if oauthSignsIn { signedIn = true }
        return oauthFlow
    }
    func handleOAuthCallback(_ url: URL) async throws {
        callbacks += 1
        if callbackSignsIn { signedIn = true }
    }
    func currentUser() async throws -> WalletUser { user }
    func createEoa() async throws -> String {
        creates += 1
        return createdAddress
    }
    func signMessage(address: String, message: String) async throws -> String {
        if let signError { throw signError }
        signed.append(message)
        return MockSigner.signature(for: message)
    }
    private(set) var sentNonces: [Int?] = []
    private(set) var sentKeys: [String?] = []
    func sendTransaction(address: String, tx: EvmTx, nonce: Int?, idempotencyKey: String?) async throws -> String {
        sentNonces.append(nonce)
        sentKeys.append(idempotencyKey)
        sends += 1
        return "0xhash"
    }
    func link(_ provider: WalletOAuthProvider) async throws {}
    func signOut() async throws {
        signOuts += 1
        signedIn = false
    }
    func projectInfo() async throws -> WalletProjectInfo {
        WalletProjectInfo(mfaEnabled: true, verificationWindowSeconds: 300, requireVerificationOnLogin: false, promptEnrollmentOnLogin: false)
    }
}

/// Our own stub, so these suites never race `ConnectTests`' `StubSite`.
final class WalletStubSite: URLProtocol {
    struct Answer {
        var status = 200
        var body = "{}"
    }

    nonisolated(unsafe) static var answers: [String: Answer] = [:]
    nonisolated(unsafe) static var bodies: [String: [String: Any]] = [:]
    nonisolated(unsafe) static var count = 0
    private static let lock = NSLock()

    static func reset(_ answers: [String: Answer]) {
        lock.lock(); defer { lock.unlock() }
        self.answers = answers
        bodies = [:]
        count = 0
    }

    static func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [WalletStubSite.self]
        return URLSession(configuration: config)
    }

    static func client() -> APIClient {
        APIClient(session: session(), base: URL(string: "https://www.pantessa.com")!)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let key = "\(request.httpMethod ?? "GET") \(request.url?.path ?? "")"
        var data = request.httpBody
        if data == nil, let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 65_536)
            let n = stream.read(&buffer, maxLength: buffer.count)
            data = Data(buffer.prefix(max(n, 0)))
            stream.close()
        }
        Self.lock.lock()
        Self.count += 1
        if let data, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] { Self.bodies[key] = json }
        let answer = Self.answers[key] ?? Answer(status: 404, body: #"{"error":"not_found"}"#)
        Self.lock.unlock()
        let response = HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(answer.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

// MARK: - The SIWE message (wire B)

@Suite struct SIWEMessageTests {
    private let address = "0x8f3a41C07d2bE95A66f01C2d94E7B35A0C1D2E4f"
    private let issued = Date(timeIntervalSince1970: 1_796_059_800) // 2026-11-30T17:30:00Z

    @Test func theMessageIsExactlyWireB() {
        let expected = [
            "www.pantessa.com wants you to sign in with your Ethereum account:",
            "0x8f3a41C07d2bE95A66f01C2d94E7B35A0C1D2E4f",
            "",
            "Connect this iPhone to Pantessa. This lets the app read your account. It cannot trade or move money on its own.",
            "",
            "URI: https://www.pantessa.com",
            "Version: 1",
            "Chain ID: 8453",
            "Nonce: n0nc3ABCDEF12345",
            "Issued At: 2026-11-30T17:30:00.000Z",
        ].joined(separator: "\n")
        let built = SIWEMessage.build(address: address, nonce: "n0nc3ABCDEF12345", base: URL(string: "https://www.pantessa.com")!, issuedAt: issued)
        #expect(built == expected)
        #expect(Array(built.utf8) == Array(expected.utf8))
    }

    @Test func domainAndURIFollowTheAPIBase() {
        let built = SIWEMessage.build(address: address, nonce: "n", base: URL(string: "http://localhost:3000")!, issuedAt: issued)
        #expect(built.hasPrefix("localhost:3000 wants you to sign in with your Ethereum account:\n"))
        #expect(built.contains("\nURI: http://localhost:3000\n"))
        #expect(SIWEMessage.domain(of: URL(string: "https://www.pantessa.com/api/")!) == "www.pantessa.com")
    }

    @Test func issuedAtHasMillisecondsAndZ() {
        #expect(SIWEMessage.iso8601(issued) == "2026-11-30T17:30:00.000Z")
    }
}

// MARK: - Problems

@Suite struct WalletProblemMappingTests {
    @Test func mfaAllowListAndAttestationAreThreeDifferentProblems() {
        let mfa = WalletProblem.from(.mfa(code: "listenerRequired", message: "MFA listener required"), during: .sign)
        let allow = WalletProblem.from(.api(status: 401, type: "unauthorized", message: "Origin not allowed for this project", correlationId: "c1"), during: .sendCode)
        let attest = WalletProblem.from(.api(status: 403, type: "forbidden", message: "App attestation failed", correlationId: nil), during: .sendCode)
        #expect(mfa.kind == .mfaNeeded)
        #expect(allow.kind == .notAllowed)
        #expect(attest.kind == .attestation)
        #expect(Set([mfa.sentence, allow.sentence, attest.sentence]).count == 3)
        #expect(mfa.sentence == "Signing needs a second step this version of the app cannot do yet.")
        // The raw text is kept for the details disclosure.
        #expect(allow.detail == "api 401 unauthorized: Origin not allowed for this project [correlation c1]")
        #expect(mfa.detail == "mfa(listenerRequired): MFA listener required")
    }

    @Test func otherMfaShapesAreStillMfa() {
        #expect(WalletProblem.from(.mfa(code: "cancelled", message: ""), during: .sign).kind == .mfaNeeded)
        #expect(WalletProblem.from(.api(status: 403, type: "mfa_required", message: "x", correlationId: nil), during: .sign).kind == .mfaNeeded)
        #expect(WalletProblem.from(.internalError("App Attest key missing"), during: .start).kind == .attestation)
    }

    @Test func everydayErrors() {
        #expect(WalletProblem.from(.network("offline"), during: .sendCode).kind == .offline)
        #expect(WalletProblem.from(.api(status: 429, type: "rate_limited", message: "", correlationId: nil), during: .sendCode).kind == .rateLimited)
        #expect(WalletProblem.from(.api(status: 400, type: "invalid_otp", message: "bad", correlationId: nil), during: .verifyCode).kind == .badCode)
        #expect(WalletProblem.from(.inputValidation("email"), during: .sendCode).kind == .invalidEmail)
        #expect(WalletProblem.from(.notSignedIn("x"), during: .sign).kind == .signedOut)
        #expect(WalletProblem.from(.cancelled("canceledLogin"), during: .oauth).kind == .cancelled)
        #expect(WalletProblem.from(.notInitialized("x"), during: .start).kind == .sdkStart)
        #expect(WalletProblem.from(.api(status: 502, type: "bad_gateway", message: "", correlationId: nil), during: .sign).kind == .server)
        #expect(WalletProblem.from(.other("??"), during: .sign).kind == .sdk)
    }

    @Test func linkingErrorsInPlainWords() {
        let linked = WalletProblem.from(.api(status: 409, type: "METHOD_ALREADY_LINKED", message: "x", correlationId: nil), during: .link)
        let exists = WalletProblem.from(.api(status: 409, type: "ACCOUNT_EXISTS", message: "x", correlationId: nil), during: .link)
        #expect(linked.kind == .alreadyLinked)
        #expect(exists.kind == .accountExists)
        #expect(exists.sentence == "That account already has its own Pantessa wallet. Sign in with it to use that one.")
    }
}

/// Every suite that uses `WalletStubSite` lives under this one serialized parent,
/// so they never reset the stub under each other.
@Suite(.serialized) enum WalletNetworked {}

// MARK: - The send floor

extension WalletNetworked { @Suite struct WalletSendFloorTests {
    private let baseTx = EvmTx(to: "0x2626664c2603336E57B271c5C0b26F421741e481", data: "0x", value: "0", chainId: 8453)

    // Lane trade: `issue` exists now; an unverifiable step still gets no permit.
    @Test func anUnverifiableStepGetsNoPermit() async throws {
        let build = try TradeFixtures.build(TradeFixtures.ethToUsdc)
        let step = SwapStep(kind: .swap, label: nil, title: nil, tx: baseTx, validUntil: nil)
        let verifier = TradeGuard(intent: TradeFixtures.ethIntent, wallet: TradeFixtures.wallet, now: { TradeFixtures.now })
        await #expect(throws: SendGuardError.refused(.nativeValue)) {
            _ = try await SendGuard.issue(for: step, in: build, verifier: verifier, authenticator: FakeAuthenticator())
        }
    }

    @Test func mockSendThrowsWithoutAPermit() async {
        let signer = MockSigner()
        await #expect(throws: SendRefusal.noPermit) { _ = try await signer.send(baseTx) }
        #expect(signer.sent.isEmpty)
    }

    @Test func mockRefusesAnyChainButBase() async {
        let signer = MockSigner()
        let mainnet = EvmTx(to: baseTx.to, data: nil, value: nil, chainId: 1)
        await #expect(throws: SendRefusal.wrongChain(1)) { _ = try await signer.send(mainnet) }
        let sepolia = EvmTx(to: baseTx.to, data: nil, value: nil, chainId: 84532)
        await #expect(throws: SendRefusal.wrongChain(84532)) { _ = try await signer.send(sepolia) }
    }

    @Test func realSignerNeverReachesTheSDKOrTheNetworkWithoutAPermit() async {
        WalletStubSite.reset([:])
        let backend = FakeBackend()
        let rpc = EvmRPC(endpoint: URL(string: "https://rpc.stub.test")!, session: WalletStubSite.session())
        let signer = BackendSigner(address: "0x8f3a41C07d2bE95A66f01C2d94E7B35A0C1D2E4f", backend: backend, rpc: rpc)
        await #expect(throws: SendRefusal.noPermit) { _ = try await signer.send(baseTx) }
        await #expect(throws: SendRefusal.wrongChain(10)) {
            _ = try await signer.send(EvmTx(to: baseTx.to, data: nil, value: nil, chainId: 10))
        }
        #expect(backend.sends == 0)
    }

    @Test func mockSignsMessagesForTests() async throws {
        let signer = MockSigner()
        let sig = try await signer.signMessage("hello")
        #expect(sig.count == 2 + 130)
        #expect(signer.signedMessages == ["hello"])
    }
}

} // WalletNetworked

// MARK: - RPC helpers

extension WalletNetworked { @Suite struct EvmRPCTests {
    @Test func balanceOfCalldata() throws {
        let data = try EvmRPC.balanceOfCalldata(owner: "0x8f3a41C07d2bE95A66f01C2d94E7B35A0C1D2E4f")
        #expect(data == "0x70a08231" + "000000000000000000000000" + "8f3a41c07d2be95a66f01c2d94e7b35a0c1d2e4f")
        #expect(throws: EvmRPCError.badResponse) { _ = try EvmRPC.balanceOfCalldata(owner: "0x12") }
    }

    @Test func hexQuantities() {
        #expect(EvmRPC.int("0x1f") == 31)
        #expect(EvmRPC.int("0x") == 0)
        #expect(EvmRPC.decimal("0x0de0b6b3a7640000") == "1000000000000000000")
        #expect(EvmRPC.decimal("0xffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff")
                == "115792089237316195423570985008687907853269984665640564039457584007913129639935")
        #expect(EvmRPC.decimal("0x0") == "0")
    }

    @Test func pendingNonceAsksForPending() async throws {
        WalletStubSite.reset(["POST /": .init(body: #"{"jsonrpc":"2.0","id":1,"result":"0x2a"}"#)])
        let rpc = EvmRPC(endpoint: URL(string: "https://rpc.stub.test/")!, session: WalletStubSite.session())
        let nonce = try await rpc.pendingNonce("0xabc")
        #expect(nonce == 42)
        let body = WalletStubSite.bodies["POST /"]
        #expect(body?["method"] as? String == "eth_getTransactionCount")
        #expect((body?["params"] as? [String]) == ["0xabc", "pending"])
    }

    @Test func receiptWaitsAndTimesOut() async throws {
        WalletStubSite.reset(["POST /": .init(body: #"{"jsonrpc":"2.0","id":1,"result":null}"#)])
        let rpc = EvmRPC(endpoint: URL(string: "https://rpc.stub.test/")!, session: WalletStubSite.session())
        await #expect(throws: EvmRPCError.timedOut) {
            _ = try await rpc.waitForReceipt("0xh", timeout: .milliseconds(30), every: .milliseconds(10))
        }
        WalletStubSite.reset(["POST /": .init(body: #"{"jsonrpc":"2.0","id":1,"result":{"transactionHash":"0xh","status":"0x1","blockNumber":"0x10"}}"#)])
        let receipt = try await rpc.waitForReceipt("0xh", timeout: .seconds(1))
        #expect(receipt == EvmReceipt(transactionHash: "0xh", succeeded: true, blockNumber: 16))
    }

    @Test func rpcErrorsAreTyped() async {
        WalletStubSite.reset(["POST /": .init(body: #"{"jsonrpc":"2.0","id":1,"error":{"code":-32000,"message":"nope"}}"#)])
        let rpc = EvmRPC(endpoint: URL(string: "https://rpc.stub.test/")!, session: WalletStubSite.session())
        await #expect(throws: EvmRPCError.rpc(code: -32000, message: "nope")) { _ = try await rpc.ethBalance("0xabc") }
    }
}

} // WalletNetworked

// MARK: - AppWallet: switch, restore, sign-in, connect

/// Serialized: these read `WalletStarter.started` and share `WalletStubSite`.
extension WalletNetworked { @MainActor @Suite struct AppWalletTests {
    private let token = "yfa_" + String(repeating: "e5", count: 32)
    private let address = "0x8f3a41C07d2bE95A66f01C2d94E7B35A0C1D2E4f"

    final class Counter { var n = 0 }

    private func wallet(_ backend: FakeBackend, on: Bool = true, made: Counter? = nil) -> AppWallet {
        AppWallet(isOn: { on }, makeBackend: {
            made?.n += 1
            return backend
        }, rpc: EvmRPC(endpoint: URL(string: "https://rpc.stub.test/")!, session: WalletStubSite.session()),
           knownAddress: { nil }, authenticator: FakeAuthenticator())
    }

    /// fix-ios #10: a nonce that could add a line to the signed message is refused.
    @Test func aNonceThatIsNotAlphanumericIsRefused() {
        #expect(SIWEMessage.isValidNonce("n0nc3ABCDEF12345"))
        for bad in ["short1", "n0nc3ABC\nURI: https://evil.test", "n0nc3 ABCDEF", "n0nc3ABCDEF\u{0661}", "n0nc3-ABCDEF", ""] {
            #expect(!SIWEMessage.isValidNonce(bad), "accepted \(bad)")
        }
    }

    private func defaults() -> UserDefaults {
        let name = "WalletTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    // Decision 2: switched off, nothing from the wallet provider is created or started.

    @Test func switchedOffTouchesNoBackend() async {
        let before = WalletStarter.started
        let made = Counter()
        let backend = FakeBackend()
        let w = wallet(backend, on: false, made: made)
        await w.restore()
        #expect(w.state == .failed(WalletProblem(.switchedOff)))
        await w.signIn(.apple)
        await w.signIn(.email, email: "someone@example.com")
        await w.verifyEmail(code: "123456")
        await w.signOut()
        #expect(made.n == 0)
        #expect(backend.starts == 0)
        #expect(backend.emailsSent.isEmpty)
        #expect(WalletStarter.started == before)
        #expect(w.signer == nil)
    }

    /// Was `theRealWalletWithTheSwitchOffCreatesNoCDPClient`. The switch is gone; what is
    /// pinned now is that a simulator launched without `-wallet YES` (as the test host is)
    /// never makes the real wallet client (Privy), even when something asks `AppWallet.shared`.
    @Test func inASimulatorTheRealWalletCreatesNoCDPClient() async {
        #expect(Features.realWalletClient == false)
        let before = WalletStarter.started
        let w = AppWallet() // the real factory (Privy)
        _ = AppWallet.shared
        await w.restore()
        await w.signIn(.google)
        #expect(w.state == .failed(WalletProblem(.switchedOff)))
        #expect(WalletStarter.started == before)
    }

    // Restore at first use after a relaunch, with no screen.

    @Test func restoresAnExistingSessionOnce() async {
        let backend = FakeBackend()
        backend.signedIn = true
        let w = wallet(backend)
        await w.restore()
        await w.restore()
        #expect(backend.starts == 1)
        #expect(w.state == .ready(address))
        #expect(w.signer?.address == address)
        #expect(w.accountOrigin == nil)
        #expect(w.project?.mfaEnabled == true)
    }

    @Test func noSessionMeansSignedOut() async {
        let backend = FakeBackend()
        let w = wallet(backend)
        await w.restore()
        #expect(w.state == .signedOut)
        #expect(w.signer == nil)
    }

    @Test func createsTheEOAOnlyWhenTheUserHasNone() async {
        let backend = FakeBackend()
        backend.signedIn = true
        backend.user = WalletUser(evmAddresses: [], methods: [.apple])
        let w = wallet(backend)
        await w.restore()
        #expect(backend.creates == 1)
        #expect(w.state == .ready(backend.createdAddress))
        #expect(w.accountOrigin == "created here, by this app")
    }

    // Email.

    @Test func anObviouslyBadEmailNeverLeavesThePhone() async {
        let backend = FakeBackend()
        let w = wallet(backend)
        await w.signIn(.email, email: "not-an-email")
        #expect(w.problem?.kind == .invalidEmail)
        #expect(backend.emailsSent.isEmpty)
    }

    @Test func emailCodeThenReady() async {
        let backend = FakeBackend()
        let w = wallet(backend)
        await w.signIn(.email, email: " someone@example.com ")
        #expect(backend.emailsSent == ["someone@example.com"])
        #expect(w.awaitingCode)
        await w.verifyEmail(code: "12 34 5")
        #expect(w.problem?.kind == .badCode) // five digits: local check
        await w.verifyEmail(code: "123456")
        #expect(w.state == .ready(address))
        #expect(w.accountOrigin == "existing")
        #expect(!w.awaitingCode)
        await w.signOut()
        #expect(w.state == .signedOut)
        #expect(w.signer == nil)
        #expect(backend.signOuts == 1)
    }

    @Test func aRefusedCodeIsBadCode() async {
        let backend = FakeBackend()
        backend.verifyError = .api(status: 400, type: "invalid_otp", message: "Invalid OTP", correlationId: nil)
        let w = wallet(backend)
        await w.signIn(.email, email: "someone@example.com")
        await w.verifyEmail(code: "000000")
        #expect(w.problem?.kind == .badCode)
        #expect(w.problem?.detail.contains("Invalid OTP") == true)
    }

    @Test func oauthCallbackIsRecognisedExactly() {
        let bundle = "com.pantessa.app.dev"
        #expect(AppWallet.isOAuthCallback(URL(string: "com.pantessa.app.dev://cdp-oauth-callback?code=abc&flow_id=1")!, bundleId: bundle))
        #expect(!AppWallet.isOAuthCallback(URL(string: "com.pantessa.app.dev://other")!, bundleId: bundle))
        #expect(!AppWallet.isOAuthCallback(URL(string: "pantessa://cdp-oauth-callback")!, bundleId: bundle))
        #expect(!AppWallet.isOAuthCallback(URL(string: "com.pantessa.app://cdp-oauth-callback")!, bundleId: bundle))
    }

    @Test func signingThatNeedsMFASaysSo() async {
        let backend = FakeBackend()
        backend.signedIn = true
        backend.signError = .mfa(code: "listenerRequired", message: "No MFA listener registered")
        let w = wallet(backend)
        await w.restore()
        let result = await w.signTestMessage()
        #expect(result == .failure(WalletProblem(.mfaNeeded, detail: "mfa(listenerRequired): No MFA listener registered")))
    }

    // Wire B.

    private func readyWallet(_ backend: FakeBackend = FakeBackend()) async -> AppWallet {
        backend.signedIn = true
        let w = wallet(backend)
        await w.restore()
        return w
    }

    private var nonceBody: String { #"{"nonce":"n0nc3ABCDEF12345","expiresAt":"2026-11-30T17:35:00.000Z"}"# }
    private var tokenBody: String { #"{"token":"\#(token)","address":"\#(address.lowercased())","deviceId":"d9"}"# }
    private var meBody: String { #"{"address":"\#(address.lowercased())","handle":null,"device":{"id":"d9","name":"Test iPhone","createdAt":"2026-11-30T17:30:00.000Z"}}"# }

    @Test func connectsTheAccountWithASignedMessage() async throws {
        WalletStubSite.reset([
            "POST /api/app/siwe/nonce": .init(body: nonceBody),
            "POST /api/app/siwe/token": .init(body: tokenBody),
            "GET /api/app/me": .init(body: meBody),
        ])
        let backend = FakeBackend()
        let w = await readyWallet(backend)
        let account = Account(api: WalletStubSite.client(), vault: MemoryVault(), defaults: defaults())
        let now = Date(timeIntervalSince1970: 1_796_059_800)

        try await w.connectAccount(using: account, api: WalletStubSite.client(), deviceName: "Test iPhone", now: now)

        let expected = SIWEMessage.build(address: address, nonce: "n0nc3ABCDEF12345", base: URL(string: "https://www.pantessa.com")!, issuedAt: now)
        #expect(backend.signed == [expected])
        #expect(WalletStubSite.bodies["POST /api/app/siwe/nonce"]?["address"] as? String == address)
        let posted = WalletStubSite.bodies["POST /api/app/siwe/token"]
        #expect(posted?["message"] as? String == expected)
        #expect(posted?["signature"] as? String == MockSigner.signature(for: expected))
        #expect(posted?["deviceName"] as? String == "Test iPhone")
        #expect(account.isConnected)
        #expect(account.credential == .deviceToken(token))
        #expect(account.method == .wallet)
    }

    private func connectError(nonce: WalletStubSite.Answer? = nil, token: WalletStubSite.Answer? = nil, backend: FakeBackend = FakeBackend()) async -> WalletProblem? {
        WalletStubSite.reset([
            "POST /api/app/siwe/nonce": nonce ?? .init(body: nonceBody),
            "POST /api/app/siwe/token": token ?? .init(body: tokenBody),
            "GET /api/app/me": .init(body: meBody),
        ])
        let w = await readyWallet(backend)
        let account = Account(api: WalletStubSite.client(), vault: MemoryVault(), defaults: defaults())
        do {
            try await w.connectAccount(using: account, api: WalletStubSite.client(), deviceName: "Test iPhone")
            return nil
        } catch {
            #expect(!account.isConnected)
            return error as? WalletProblem
        }
    }

    @Test func connectErrorsBecomePlainProblems() async {
        #expect(await connectError(nonce: .init(status: 429, body: #"{"error":"rate_limited"}"#))?.kind == .rateLimited)
        #expect(await connectError(nonce: .init(status: 400, body: #"{"error":"bad_request"}"#))?.kind == .connectRefused)
        #expect(await connectError(token: .init(status: 400, body: #"{"error":"invalid_or_expired"}"#))?.kind == .connectExpired)
        #expect(await connectError(token: .init(status: 400, body: #"{"error":"too_many_devices"}"#))?.kind == .tooManyDevices)
        #expect(await connectError(token: .init(status: 429, body: #"{"error":"rate_limited"}"#))?.kind == .rateLimited)
        #expect(await connectError(token: .init(status: 500, body: "{}"))?.kind == .server)
        let other = #"{"token":"\#(token)","address":"0x0000000000000000000000000000000000000001","deviceId":"d9"}"#
        #expect(await connectError(token: .init(body: other))?.kind == .addressMismatch)
        let mfa = FakeBackend()
        mfa.signError = .mfa(code: "listenerRequired", message: "")
        #expect(await connectError(backend: mfa)?.kind == .mfaNeeded)
    }

    @Test func connectNeedsAReadyWallet() async {
        let w = wallet(FakeBackend())
        let account = Account(api: WalletStubSite.client(), vault: MemoryVault(), defaults: defaults())
        await #expect(throws: WalletProblem(.signedOut)) {
            try await w.connectAccount(using: account, api: WalletStubSite.client(), deviceName: "x")
        }
    }
}
} // WalletNetworked


// MARK: - fix-ios #3: the OAuth callback is honoured only when this app asked

@MainActor @Suite struct OAuthCallbackTests {
    final class Clock { var now = Date(timeIntervalSince1970: 1_800_000_000) }

    private func callback(_ query: String = "flow_id=f1&code=c") -> URL {
        URL(string: "\(Bundle.main.bundleIdentifier!)://cdp-oauth-callback?\(query)")!
    }

    private func make(_ backend: FakeBackend, clock: Clock = Clock(), known: String? = nil) -> AppWallet {
        AppWallet(isOn: { true }, makeBackend: { backend }, now: { clock.now }, knownAddress: { known })
    }

    @Test func anUnsolicitedCallbackIsDroppedAndStartsNothing() async {
        let backend = FakeBackend()
        let wallet = make(backend)
        await wallet.handleOAuthCallback(callback())
        #expect(backend.starts == 0, "a callback must never start the SDK")
        await wallet.restore()
        await wallet.handleOAuthCallback(callback())
        #expect(backend.callbacks == 0)
        #expect(wallet.state == .signedOut)
        #expect(wallet.signer == nil)
    }

    @Test func aPendingSignInAcceptsItsCallbackOnce() async {
        let backend = FakeBackend()
        let wallet = make(backend)
        await wallet.signIn(.google)
        #expect(wallet.pendingOAuth != nil)
        await wallet.handleOAuthCallback(callback())
        #expect(backend.callbacks == 1)
        #expect(wallet.address != nil)
        #expect(wallet.pendingOAuth == nil)
        await wallet.handleOAuthCallback(callback())
        #expect(backend.callbacks == 1)
    }

    @Test func aStalePendingMarkerIsRefused() async {
        let backend = FakeBackend()
        let clock = Clock()
        let wallet = make(backend, clock: clock)
        await wallet.signIn(.apple)
        clock.now += AppWallet.oauthLifetime + 1
        await wallet.handleOAuthCallback(callback())
        #expect(backend.callbacks == 0)
        #expect(wallet.pendingOAuth == nil)
    }

    @Test func aCallbackWhileSignedInIsDropped() async {
        let backend = FakeBackend()
        backend.signedIn = true
        let wallet = make(backend)
        await wallet.restore()
        #expect(wallet.address != nil)
        await wallet.handleOAuthCallback(callback())
        #expect(backend.callbacks == 0)
    }

    @Test func aCallbackForAnotherFlowIsDropped() async {
        let backend = FakeBackend()
        backend.oauthFlow = "flow-mine"
        let wallet = make(backend)
        await wallet.signIn(.google)
        #expect(wallet.pendingOAuth?.flowId == "flow-mine")
        await wallet.handleOAuthCallback(callback("flow_id=flow-attacker&code=c"))
        #expect(backend.callbacks == 0)
        await wallet.handleOAuthCallback(callback("flow_id=flow-mine&code=c"))
        #expect(backend.callbacks == 1)
    }

    @Test func cancellingClearsThePendingMarker() async {
        let backend = FakeBackend()
        let wallet = make(backend)
        await wallet.signIn(.google)
        wallet.clearProblem()
        await wallet.handleOAuthCallback(callback())
        #expect(backend.callbacks == 0)
    }

    @Test func aSignInThatOpensADifferentWalletStops() async {
        let backend = FakeBackend()
        backend.oauthSignsIn = true
        let known = "0x1111111111111111111111111111111111111111"
        let wallet = make(backend, known: known)
        await wallet.signIn(.apple)
        #expect(wallet.signer == nil)
        #expect(backend.signOuts == 1)
        guard case .failed(let problem) = wallet.state else { Issue.record("not stopped: \(wallet.state)"); return }
        #expect(problem.kind == .differentWallet)
        #expect(problem.sentence == "That sign-in opens a different wallet from the one this iPhone is connected to. This iPhone: 0x1111…1111. That sign-in: 0x8f3a…2E4f.")
    }

    @Test func theSameWalletInAnotherCaseIsAdopted() async {
        let backend = FakeBackend()
        backend.oauthSignsIn = true
        let wallet = make(backend, known: "0x8f3a41c07d2be95a66f01c2d94e7b35a0c1d2e4f")
        await wallet.signIn(.google)
        #expect(wallet.address == "0x8f3a41C07d2bE95A66f01C2d94E7B35A0C1D2E4f")
        #expect(backend.signOuts == 0)
    }
}
