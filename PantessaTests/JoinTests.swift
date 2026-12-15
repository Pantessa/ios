import CoreImage
import Foundation
import Testing
import UIKit
@testable import Pantessa

// Lane join (squad app-transact, 2026-11-30): the wallet as the account flow's
// in-app sign-in, end to end, against a fake backend and a stubbed site.
// Nothing here talks to Coinbase, signs with a real key, or sends.

final class JoinBackend: WalletBackend, @unchecked Sendable {
    var signedIn = false
    var user = WalletUser(evmAddresses: ["0x8f3a41C07d2bE95A66f01C2d94E7B35A0C1D2E4f"], methods: [.email])
    var oauthError: WalletSDKError?
    var startError: WalletSDKError?
    var signError: WalletSDKError?
    var verifyError: WalletSDKError?
    var linkError: WalletSDKError?
    private(set) var oauthStarts: [WalletOAuthProvider] = []
    private(set) var emails: [String] = []
    private(set) var signed: [String] = []
    private(set) var signOuts = 0
    private(set) var links: [WalletOAuthProvider] = []

    func start() async throws { if let startError { throw startError } }
    func isSignedIn() async -> Bool { signedIn }
    /// security.md L4: the kit also announces a sign-in through its listener.
    var announcesSignIn = false
    private var listener: (@Sendable (WalletEvent) -> Void)?
    private(set) var userReads = 0
    func setListener(_ listener: @escaping @Sendable (WalletEvent) -> Void) async { self.listener = listener }
    func sendEmailCode(_ email: String) async throws -> String {
        emails.append(email)
        return "flow-1"
    }
    func verifyEmailCode(flowId: String, code: String) async throws -> Bool {
        if let verifyError { throw verifyError }
        signedIn = true
        if announcesSignIn { listener?(.signedIn) }
        return false
    }
    func signInWithOAuth(_ provider: WalletOAuthProvider) async throws {
        oauthStarts.append(provider)
        if let oauthError { throw oauthError }
        signedIn = true
    }
    func handleOAuthCallback(_ url: URL) async throws { signedIn = true }
    func currentUser() async throws -> WalletUser {
        userReads += 1
        await Task.yield()
        return user
    }
    func createEoa() async throws -> String { user.evmAddresses.first ?? "0x0" }
    func signMessage(address: String, message: String) async throws -> String {
        if let signError { throw signError }
        signed.append(message)
        return MockSigner.signature(for: message)
    }
    func sendTransaction(address: String, tx: EvmTx, nonce: Int?, idempotencyKey: String?) async throws -> String {
        Issue.record("nothing in the join may send")
        return "0x"
    }
    func link(_ provider: WalletOAuthProvider) async throws {
        if let linkError { throw linkError }
        links.append(provider)
        user.methods.append(AppWallet.Method(rawValue: provider.rawValue)!)
    }
    func signOut() async throws {
        signOuts += 1
        signedIn = false
    }
    func projectInfo() async throws -> WalletProjectInfo {
        WalletProjectInfo(mfaEnabled: true, verificationWindowSeconds: 300, requireVerificationOnLogin: false, promptEnrollmentOnLogin: false)
    }
}

// MARK: - Pure pieces

@Suite struct JoinPureTests {
    @Test func walletStatesMapToTheFlow() {
        #expect(WalletSignIn.state(of: .signedOut, awaitingCode: false) == .signedOut)
        #expect(WalletSignIn.state(of: .signedOut, awaitingCode: true) == .awaitingEmailCode)
        #expect(WalletSignIn.state(of: .working("Waiting for Apple"), awaitingCode: false) == .working("Waiting for Apple"))
        #expect(WalletSignIn.state(of: .ready("0xabc"), awaitingCode: false) == .ready(address: "0xabc"))
    }

    @Test func aCancelledSheetIsNotAnError() {
        #expect(WalletSignIn.state(of: .failed(WalletProblem(.cancelled, detail: "cancelled: user")), awaitingCode: false) == .closed)
    }

    @Test func everyWalletProblemIsOneSentenceWithItsRawDetail() {
        let cases: [(WalletProblem.Kind, String)] = [
            (.notAllowed, "api 403 forbidden: origin not allowed"),
            (.attestation, "api 401: attestation failed"),
            (.mfaNeeded, "mfa(listenerRequired): needed"),
            (.offline, "network: offline"),
        ]
        for (kind, raw) in cases {
            let shown = WalletSignIn.state(of: .failed(WalletProblem(kind, detail: raw)), awaitingCode: false)
            #expect(shown == .failed(NativeSignInProblem(sentence: WalletProblem(kind).sentence, detail: raw)))
        }
        // Empty raw text still gives something under "Details".
        #expect(WalletSignIn.shown(WalletProblem(.offline)).detail == "offline")
    }

    @Test func signingStanding() {
        #expect(WalletStanding.of(.ready("0xa"), mfaEnrolled: []) == .readyToSign(address: "0xa"))
        #expect(WalletStanding.of(.ready("0xa"), mfaEnrolled: ["totp"]) == .needsSecondStep(address: "0xa"))
        #expect(WalletStanding.of(.signedOut, mfaEnrolled: []) == .logInToSign)
        #expect(WalletStanding.of(.failed(WalletProblem(.signedOut)), mfaEnrolled: []) == .logInToSign)
        #expect(WalletStanding.readySentence == "Ready to sign")
        #expect(WalletStanding.secondStepSentence == "Signing needs a second step this version of the app cannot do yet.")
        #expect(WalletStanding.logInSentence == "Log in again to sign")
    }

    @Test func amountsAreShortAndNeverRoundUp() {
        #expect(WalletAmount.format(hex: "0xef7b380705000", decimals: 18, shown: 6) == "0.004213")
        #expect(WalletAmount.format(hex: "0xbebc20", decimals: 6, shown: 2) == "12.50")
        #expect(WalletAmount.format(hex: "0x0", decimals: 18, shown: 6) == "0.00")
        #expect(WalletAmount.format(hex: "0xde0b6b3a7640000", decimals: 18, shown: 6) == "1.00")
        #expect(WalletAmount.format(hex: "0xf423f", decimals: 6, shown: 2) == "0.99") // 0.999999
    }

    /// Was `thePromiseFollowsTheSwitch`: one app, so one promise. The read-only line is
    /// never shown by the flow any more (the app has a wallet in every build).
    @Test func thePromiseIsTheWalletPromise() {
        #expect(AccountFlow.promise == AccountFlow.walletPromise)
        #expect(AccountFlow.walletPromise == "Your wallet is yours alone. Pantessa never holds your money, and every trade asks you first.")
    }

    @Test func manageSignInMethodsOpensTheBlock() {
        #expect(Site.signInMethods.absoluteString == "https://www.pantessa.com/dashboard#sign-in-methods")
    }

    @Test func receiveQRDecodesToExactlyTheAddress() throws {
        let address = "0x8f3a41C07d2bE95A66f01C2d94E7B35A0C1D2E4f"
        let image = try #require(WalletQR.image(for: address))
        let cg = try #require(image.cgImage)
        // Black on white, with a quiet zone: the corner pixel is white.
        let detector = try #require(CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]))
        let found = detector.features(in: CIImage(cgImage: cg)).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
        #expect(found == [address])
        let data = try #require(cg.dataProvider?.data as Data?)
        #expect(data.first == 255)
    }

    @Test func linkingErrorsAreThePlainSentences() {
        let exists = WalletProblem.from(.api(status: 409, type: "ACCOUNT_EXISTS", message: "x", correlationId: nil), during: .link)
        #expect(exists.sentence == "That account already has its own Pantessa wallet. Sign in with it to use that one.")
        let linked = WalletProblem.from(.api(status: 409, type: "METHOD_ALREADY_LINKED", message: "x", correlationId: nil), during: .link)
        #expect(linked.sentence == "That sign-in is already on this wallet.")
    }
}

// MARK: - The flow end to end (serialized with the other suites on WalletStubSite)

extension WalletNetworked { @MainActor @Suite struct JoinFlowTests {
    private let token = "yfa_" + String(repeating: "a7", count: 32)
    private let address = "0x8f3a41C07d2bE95A66f01C2d94E7B35A0C1D2E4f"

    private func defaults() -> UserDefaults {
        let name = "JoinTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private func site(token tokenAnswer: WalletStubSite.Answer? = nil, me: WalletStubSite.Answer? = nil) {
        WalletStubSite.reset([
            "POST /api/app/siwe/nonce": .init(body: #"{"nonce":"abc123abc123","expiresAt":"2026-11-30T18:00:00.000Z"}"#),
            "POST /api/app/siwe/token": tokenAnswer ?? .init(body: #"{"token":"\#(token)","address":"\#(address.lowercased())","deviceId":"d1"}"#),
            "GET /api/app/me": me ?? .init(body: #"{"address":"\#(address.lowercased())","handle":null,"device":{"id":"d1","name":"Test iPhone","createdAt":"2026-11-30T18:00:00.000Z"}}"#),
            "DELETE /api/app/me": .init(body: #"{"ok":true}"#),
        ])
    }

    /// The app's parts as the root joins them: one AppWallet, its adapter, one Account.
    private func joined(_ backend: JoinBackend, on: Bool = true,
                        auth: CountingAuthenticator = CountingAuthenticator(),
                        now: @escaping () -> Date = Date.init) -> (WalletSignIn, Account) {
        let api = WalletStubSite.client()
        let wallet = AppWallet(isOn: { on }, makeBackend: { backend },
                               rpc: EvmRPC(endpoint: URL(string: "https://rpc.stub.test/")!, session: WalletStubSite.session()),
                               now: now, knownAddress: { nil }, authenticator: auth)
        let native = WalletSignIn(wallet: wallet, api: api)
        let account = Account(api: api, vault: MemoryVault(), defaults: defaults())
        account.native = native
        return (native, account)
    }

    /// What the flow does on `.ready`: `account.finishNative()`.
    private func finishIfReady(_ native: WalletSignIn, _ account: Account) async {
        if case .ready = native.state { await account.finishNative() }
    }

    @Test(arguments: [SignInMethod.apple, .google, .x])
    func providerSignInEndsConnectedWithTheServersToken(_ method: SignInMethod) async {
        site()
        let backend = JoinBackend()
        let (native, account) = joined(backend)
        await native.signIn(method, email: nil)
        #expect(backend.oauthStarts == [WalletOAuthProvider(rawValue: method.rawValue)!])
        #expect(native.state == .ready(address: address))
        await finishIfReady(native, account)
        #expect(account.isConnected)
        #expect(account.credential == .deviceToken(token))
        #expect(account.method == .wallet)
        #expect(backend.signed.count == 1)
        #expect(backend.signed.first?.contains("Nonce: abc123abc123") == true)
    }

    @Test func emailAsksForTheCodeThenConnects() async {
        site()
        let backend = JoinBackend()
        let (native, account) = joined(backend)
        await native.signIn(.email, email: "nate@example.com")
        #expect(native.state == .awaitingEmailCode)
        #expect(backend.emails == ["nate@example.com"])
        await native.verifyEmail(code: "123456")
        #expect(native.state == .ready(address: address))
        await finishIfReady(native, account)
        #expect(account.credential == .deviceToken(token))
    }

    @Test func aBadCodeSaysSoAndTryAgainGoesBackToTheCode() async {
        let backend = JoinBackend()
        backend.verifyError = .api(status: 400, type: "invalid_code", message: "bad", correlationId: nil)
        let (native, _) = joined(backend)
        await native.signIn(.email, email: "nate@example.com")
        await native.verifyEmail(code: "000000")
        guard case .failed(let problem) = native.state else { Issue.record("expected a problem"); return }
        #expect(problem.sentence == WalletProblem(.badCode).sentence)
        await native.retry()
        #expect(native.state == .awaitingEmailCode)
    }

    @Test func aCancelledSheetIsClosedNotFailed() async {
        let backend = JoinBackend()
        backend.oauthError = .cancelled("The user canceled the login")
        let (native, account) = joined(backend)
        await native.signIn(.apple, email: nil)
        #expect(native.state == .closed)
        #expect(!account.isConnected)
        #expect(account.problem == nil)
    }

    @Test func eachWalletProblemShowsWithDetailsAndRetries() async {
        let cases: [(WalletSDKError, WalletProblem.Kind)] = [
            (.api(status: 403, type: "forbidden", message: "origin not allowed for this project", correlationId: "c1"), .notAllowed),
            (.api(status: 401, type: "unauthorized", message: "app attestation failed", correlationId: nil), .attestation),
            (.mfa(code: "listenerRequired", message: "verification required"), .mfaNeeded),
            (.network("The Internet connection appears to be offline."), .offline),
        ]
        for (error, kind) in cases {
            let backend = JoinBackend()
            backend.oauthError = error
            let (native, _) = joined(backend)
            await native.signIn(.google, email: nil)
            #expect(native.state == .failed(NativeSignInProblem(sentence: WalletProblem(kind).sentence, detail: error.raw)))
            backend.oauthError = nil
            await native.retry()
            #expect(backend.oauthStarts == [.google, .google])
            #expect(native.state == .ready(address: address))
        }
    }

    @Test func aRefusedTokenShowsInTheFlowNotAsASecondProblem() async {
        site(token: .init(status: 400, body: #"{"error":"invalid_or_expired"}"#))
        let backend = JoinBackend()
        let (native, account) = joined(backend)
        await native.signIn(.apple, email: nil)
        await finishIfReady(native, account)
        #expect(!account.isConnected)
        #expect(account.problem == nil)
        #expect(native.state == .failed(WalletSignIn.shown(WalletProblem(.connectExpired, detail: "400 invalid_or_expired"))))
        // Try again: a new nonce and a new signature, then connected.
        site()
        await native.retry()
        #expect(native.state == .ready(address: address))
        await finishIfReady(native, account)
        #expect(account.credential == .deviceToken(token))
        #expect(backend.signed.count == 2)
    }

    @Test func aTokenForAnotherAddressIsRefused() async {
        site(token: .init(body: #"{"token":"\#(token)","address":"0x0000000000000000000000000000000000000001","deviceId":"d1"}"#))
        let backend = JoinBackend()
        let (native, account) = joined(backend)
        await native.signIn(.apple, email: nil)
        await finishIfReady(native, account)
        #expect(!account.isConnected)
        guard case .failed(let problem) = native.state else { Issue.record("expected a problem"); return }
        #expect(problem.sentence == WalletProblem(.addressMismatch).sentence)
    }

    // MARK: One sign-out

    @Test func signOutEndsTheWalletSessionToo() async {
        site()
        let backend = JoinBackend()
        let (native, account) = joined(backend)
        var cleared = 0
        account.onSignedOut = { cleared += 1 }
        await native.signIn(.apple, email: nil)
        await finishIfReady(native, account)
        #expect(account.isConnected)
        await account.signOut()
        #expect(!account.isConnected)
        #expect(backend.signOuts == 1)
        #expect(native.state == .signedOut)
        #expect(native.wallet.signer == nil)
        #expect(cleared == 1)
    }

    @Test func aRemovedPhoneLogsInAgainInOneStep() async {
        site()
        let backend = JoinBackend()
        let auth = CountingAuthenticator()
        let (native, account) = joined(backend, auth: auth)
        await native.signIn(.apple, email: nil)
        await finishIfReady(native, account)
        // A deliberate sign-in connects with no Face ID of its own.
        #expect(auth.asks.isEmpty)
        // The site removed this iPhone: the next read is a 401.
        site(me: .init(status: 401, body: #"{"error":"unauthorized"}"#))
        await account.refreshIdentity()
        #expect(!account.isConnected)
        #expect(account.notice == Account.removedNotice)
        // The wallet session is still alive: no sign-out, no provider sheet needed.
        #expect(backend.signOuts == 0)
        #expect(native.state == .ready(address: address))
        // "Log in again" opens the flow, which finishes at once (its `.task`).
        site()
        await finishIfReady(native, account)
        #expect(account.isConnected)
        #expect(account.notice == nil)
        #expect(backend.oauthStarts == [.apple])
        #expect(backend.signed.count == 2)
        // fix-ios #7: logging in again after the site removed this iPhone asked for Face ID.
        #expect(auth.asks == [AppWallet.reconnectReason])
    }

    /// fix-ios #7: removing the phone on the site stops it: without Face ID or the
    /// passcode the surviving wallet session cannot mint a new device token.
    @Test func aRemovedPhoneCannotLogInAgainWithoutTheOwner() async {
        site()
        let backend = JoinBackend()
        let auth = CountingAuthenticator()
        let (native, account) = joined(backend, auth: auth)
        await native.signIn(.apple, email: nil)
        await finishIfReady(native, account)
        site(me: .init(status: 401, body: #"{"error":"unauthorized"}"#))
        await account.refreshIdentity()
        #expect(!account.isConnected)
        site()
        for refusal in [DeviceAuthProblem.unavailable, .failed, .cancelled] {
            auth.result = refusal
            await native.retry() // "Try again" after the last refusal
            await finishIfReady(native, account)
            #expect(!account.isConnected)
        }
        #expect(backend.signed.count == 1, "no connect message was signed without the owner")
        #expect(auth.asks.count == 3)
    }

    /// security.md L4 (2026-12-01): the kit's own "signed in" event arriving while an email
    /// code is being checked must not load the account a second time, without the
    /// different-wallet stop. One load, and the stop holds.
    @Test func anEmailSignInLoadsTheAccountOnceAndKeepsTheStop() async {
        let backend = JoinBackend()
        backend.announcesSignIn = true
        // This iPhone is connected to another wallet than the one the email opens.
        let connected = "0x00000000000000000000000000000000000000A1"
        let wallet = AppWallet(isOn: { true }, makeBackend: { backend },
                               rpc: EvmRPC(endpoint: URL(string: "https://rpc.stub.test/")!, session: WalletStubSite.session()),
                               knownAddress: { connected }, authenticator: CountingAuthenticator())
        await wallet.signIn(.email, email: "nate@example.com")
        await wallet.verifyEmail(code: "123456")
        // Let the listener's task, if it started one, run to its end.
        for _ in 0..<50 { await Task.yield() }
        #expect(backend.userReads == 1)
        guard case .failed(let problem) = wallet.state else { Issue.record("state \(wallet.state)"); return }
        #expect(problem.kind == .differentWallet)
        #expect(wallet.signer == nil)
        #expect(backend.signOuts == 1)
    }

    /// And with no other wallet connected the same sign-in is simply ready, loaded once.
    @Test func anAnnouncedEmailSignInIsReadyOnce() async {
        let backend = JoinBackend()
        backend.announcesSignIn = true
        let wallet = AppWallet(isOn: { true }, makeBackend: { backend },
                               rpc: EvmRPC(endpoint: URL(string: "https://rpc.stub.test/")!, session: WalletStubSite.session()),
                               knownAddress: { nil }, authenticator: CountingAuthenticator())
        await wallet.signIn(.email, email: "nate@example.com")
        await wallet.verifyEmail(code: "123456")
        for _ in 0..<50 { await Task.yield() }
        #expect(backend.userReads == 1)
        #expect(wallet.state == .ready(address))
        #expect(wallet.signer?.address == address)
    }

    /// security.md L5 (2026-12-01): a sign-in is "fresh" for five minutes, not for the whole
    /// launch. A log-in that never asked for a token (the account was already connected)
    /// must not let a token be minted with no Face ID an hour later.
    @Test func aSignInStopsBeingFreshAfterFiveMinutes() async throws {
        site()
        final class Clock: @unchecked Sendable { var now = Date(timeIntervalSince1970: 1_800_000_000) }
        let clock = Clock()
        let backend = JoinBackend()
        let auth = CountingAuthenticator()
        let (native, _) = joined(backend, auth: auth, now: { clock.now })
        await native.signIn(.apple, email: nil)
        #expect(native.state == .ready(address: address))
        // Nothing asked for a token. Four minutes on, the sign-in still stands for one.
        clock.now += 240
        _ = try await native.wallet.deviceToken(api: WalletStubSite.client(), deviceName: "Test iPhone")
        #expect(auth.asks.isEmpty)

        // A second sign-in that asks for nothing, then an hour: the owner is asked.
        let other = JoinBackend()
        let (later, _) = joined(other, auth: auth, now: { clock.now })
        await later.signIn(.apple, email: nil)
        clock.now += 3600
        _ = try await later.wallet.deviceToken(api: WalletStubSite.client(), deviceName: "Test iPhone")
        #expect(auth.asks == [AppWallet.reconnectReason])

        // A clock set back does not make an old sign-in fresh again.
        let third = JoinBackend()
        let (back, _) = joined(third, auth: auth, now: { clock.now })
        await back.signIn(.apple, email: nil)
        clock.now -= 7200
        _ = try await back.wallet.deviceToken(api: WalletStubSite.client(), deviceName: "Test iPhone")
        #expect(auth.asks.count == 2)
    }

    /// fix-ios #5: adding a sign-in method needs Face ID or the passcode first.
    @Test func linkingNeedsTheOwner() async {
        let backend = JoinBackend()
        backend.signedIn = true
        let auth = CountingAuthenticator()
        auth.result = .unavailable
        let (native, _) = joined(backend, auth: auth)
        await native.restore()
        #expect(await native.wallet.linkApple()?.kind == .notConfirmed)
        #expect(!native.wallet.methods.contains(.apple))
        auth.result = .cancelled
        #expect(await native.wallet.linkGoogle()?.kind == .cancelled)
        #expect(auth.asks == [AppWallet.linkReason, AppWallet.linkReason])
        #expect(backend.links.isEmpty)
    }

    // MARK: Session restore

    @Test func aRelaunchRestoresTheWalletWithNoScreen() async {
        let backend = JoinBackend()
        backend.signedIn = true
        let (native, _) = joined(backend)
        await native.restore()
        #expect(native.state == .ready(address: address))
        #expect(backend.oauthStarts.isEmpty)
        #expect(WalletStanding.of(native.wallet.state, mfaEnrolled: native.wallet.mfaEnrolled) == .readyToSign(address: address))
    }

    @Test func anExpiredWalletSessionKeepsTheAccountReadOnly() async {
        site()
        let api = WalletStubSite.client()
        let vault = MemoryVault()
        let store = defaults()
        // Connected before the relaunch: the token is saved.
        let first = Account(api: api, vault: vault, defaults: store)
        let backend = JoinBackend()
        // The address this iPhone knows comes from THIS test's own store, never the shared
        // defaults another test may be writing while tests run in parallel.
        let known: () -> String? = { store.string(forKey: "account.address") }
        let wallet1 = AppWallet(isOn: { true }, makeBackend: { backend }, knownAddress: known)
        let native1 = WalletSignIn(wallet: wallet1, api: api)
        first.native = native1
        await native1.signIn(.apple, email: nil)
        await first.finishNative()
        #expect(first.isConnected)
        // Relaunch: Coinbase's session has expired, the device token is alive.
        backend.signedIn = false
        let account = Account(api: api, vault: vault, defaults: store)
        let wallet = AppWallet(isOn: { true }, makeBackend: { backend }, knownAddress: known)
        let native = WalletSignIn(wallet: wallet, api: api)
        account.native = native
        await native.restore()
        await account.refreshIdentity()
        #expect(account.isConnected)
        #expect(native.state == .signedOut)
        #expect(WalletStanding.of(wallet.state, mfaEnrolled: wallet.mfaEnrolled) == .logInToSign)
        #expect(backend.signOuts == 0)
    }

    @Test func mfaEnrolledSaysSigningNeedsASecondStep() async {
        let backend = JoinBackend()
        backend.signedIn = true
        backend.user.mfaEnrolled = ["totp"]
        let (native, _) = joined(backend)
        await native.restore()
        let standing = WalletStanding.of(native.wallet.state, mfaEnrolled: native.wallet.mfaEnrolled)
        #expect(standing.signingSentence == "Signing needs a second step this version of the app cannot do yet.")
    }

    @Test func linkingAddsAMethodOrSaysWhyNot() async {
        let backend = JoinBackend()
        backend.signedIn = true
        let (native, _) = joined(backend)
        await native.restore()
        #expect(await native.wallet.linkApple() == nil)
        #expect(native.wallet.methods.contains(.apple))
        backend.linkError = .api(status: 409, type: "ACCOUNT_EXISTS", message: "exists", correlationId: nil)
        #expect(await native.wallet.linkGoogle()?.kind == .accountExists)
    }

    // MARK: Switch off

    @Test func switchedOffTheJoinTouchesNothing() async {
        let before = WalletStarter.started
        WalletStubSite.reset([:])
        let backend = JoinBackend()
        let (native, account) = joined(backend, on: false)
        await native.restore()
        await native.signIn(.apple, email: nil)
        await account.finishNative()
        #expect(backend.oauthStarts.isEmpty)
        #expect(WalletStarter.started == before)
        #expect(WalletStubSite.count == 0)
        #expect(!account.isConnected)
    }
} }


/// Counts what device authentication was asked for; refuses with `result` when set.
final class CountingAuthenticator: DeviceAuthenticator, @unchecked Sendable {
    var result: DeviceAuthProblem?
    private(set) var asks: [String] = []
    func authenticate(reason: String) async throws {
        asks.append(reason)
        if let result { throw result }
    }
}
