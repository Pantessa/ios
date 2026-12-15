import Foundation
import Observation
import UIKit

// Lane wallet-core (squad app-transact, 2026-11-30): the app's one wallet object.
//
// On in every build. The one exception is a Debug build in a simulator launched without
// `-wallet YES` (`Features.realWalletClient` is false there): nothing here creates the
// Privy client, every entry point answers `.switchedOff` before the lazy starter runs,
// so no Privy code runs and no request goes to Privy.
// `WalletStarter.started` counts starts; `switchedOffTouchesNoBackend` pins it at zero.

/// What the wallet needs from the wallet provider's SDK. `PrivyWallet` is the real one
/// (Privy, since 2026-12-09; Coinbase's `CDPCore` before); tests use a fake.
/// Every error a backend throws is a `WalletSDKError`.
protocol WalletBackend: AnyObject, Sendable {
    func start() async throws
    func isSignedIn() async -> Bool
    func setListener(_ listener: @escaping @Sendable (WalletEvent) -> Void) async
    /// Returns the flow id the code belongs to.
    func sendEmailCode(_ email: String) async throws -> String
    /// Returns true for a user the provider had not seen before.
    func verifyEmailCode(flowId: String, code: String) async throws -> Bool
    func signInWithOAuth(_ provider: WalletOAuthProvider) async throws
    /// fix-ios #3: the same, returning the SDK's flow id when it gives one.
    func signInWithOAuthFlow(_ provider: WalletOAuthProvider) async throws -> String?
    func handleOAuthCallback(_ url: URL) async throws
    func currentUser() async throws -> WalletUser
    func createEoa() async throws -> String
    func signMessage(address: String, message: String) async throws -> String
    /// Base only; `nonce` nil lets the SDK choose (the app's signer never passes nil).
    /// `idempotencyKey`: for a provider that takes one, the same key twice is the same
    /// request, not a second send. Privy takes none; the caller's `nonce` does that job.
    func sendTransaction(address: String, tx: EvmTx, nonce: Int?, idempotencyKey: String?) async throws -> String
    func link(_ provider: WalletOAuthProvider) async throws
    func signOut() async throws
    func projectInfo() async throws -> WalletProjectInfo
}

extension WalletBackend {
    func signInWithOAuthFlow(_ provider: WalletOAuthProvider) async throws -> String? {
        try await signInWithOAuth(provider)
        return nil
    }
}

enum WalletOAuthProvider: String, Sendable { case apple, google, x }

/// fix-ios #8: one account, one wallet. The address the device token belongs to and the
/// wallet that signs must be the same; nil when they are, the sentence when they are not.
enum WalletMatch {
    static func mismatch(account: String?, wallet: String?) -> String? {
        guard let account, !account.isEmpty, let wallet, !wallet.isEmpty,
              account.lowercased() != wallet.lowercased() else { return nil }
        return "This iPhone is connected to Pantessa as \(WalletAddress.short(account)), but the wallet that would sign is \(WalletAddress.short(wallet)). Sign out, then log in again with one sign-in."
    }
}

enum WalletEvent: Equatable, Sendable {
    case signedIn
    case signedOut
    case oauthFailed(String)
}

struct WalletUser: Equatable, Sendable {
    var evmAddresses: [String]
    var methods: [AppWallet.Method]
    /// MFA methods this user has enrolled ("totp", "sms"). Empty: not enrolled.
    var mfaEnrolled: [String] = []
}

struct WalletProjectInfo: Equatable, Sendable {
    var mfaEnabled: Bool
    var verificationWindowSeconds: Int?
    var requireVerificationOnLogin: Bool
    var promptEnrollmentOnLogin: Bool
}

/// Counts how many times a wallet backend was created. Proof for decision 2.
enum WalletStarter {
    nonisolated(unsafe) static var started = 0
}

@MainActor
@Observable
final class AppWallet {
    enum Method: String, CaseIterable, Sendable { case apple, google, x, email }

    enum State: Equatable {
        case signedOut
        case working(String)
        case ready(String)
        case failed(WalletProblem)
    }

    /// The one wallet the app uses. Creating it starts nothing.
    static let shared = AppWallet()

    private(set) var state: State = .signedOut
    /// nil unless `state` is `.ready`.
    private(set) var signer: WalletSigner?
    /// True after a code was sent and before it was verified.
    private(set) var awaitingCode = false
    /// The sign-in methods on this wallet's account at the provider.
    private(set) var methods: [Method] = []
    private(set) var mfaEnrolled: [String] = []
    /// "new" or "existing" after a sign-in; nil after a restored session.
    private(set) var accountOrigin: String?
    private(set) var project: WalletProjectInfo?

    var address: String? {
        if case .ready(let address) = state { return address }
        return nil
    }

    var problem: WalletProblem? {
        if case .failed(let problem) = state { return problem }
        return nil
    }

    @ObservationIgnored private let isOn: () -> Bool
    @ObservationIgnored private let makeBackend: () throws -> WalletBackend
    @ObservationIgnored private let rpc: EvmRPC
    @ObservationIgnored private var backend: WalletBackend?
    @ObservationIgnored private var starting: Task<WalletBackend, Error>?
    @ObservationIgnored private var flowId: String?

    /// fix-ios #3: an Apple/Google sign-in THIS app started and has not finished.
    /// `<bundle id>://cdp-oauth-callback` is honoured only while this is set and fresh.
    /// (Coinbase's kit came back that way. Privy's sheets capture their own return, so with
    /// Privy no such link is ever expected and every one is dropped.)
    struct PendingOAuth: Equatable {
        let started: Date
        /// The SDK's flow id, when `signInWithOAuth` returned one before the callback came.
        var flowId: String?
    }
    /// How long an OAuth sign-in may stay open before its callback is no longer accepted.
    static let oauthLifetime: TimeInterval = 180
    @ObservationIgnored private(set) var pendingOAuth: PendingOAuth?
    @ObservationIgnored private let now: () -> Date
    /// The address the device token belongs to (`Account.address`), if this iPhone is connected.
    @ObservationIgnored private let knownAddress: () -> String?
    /// fix-ios #5/#7: Face ID or passcode for the dangerous actions that are not sends.
    @ObservationIgnored private let authenticator: DeviceAuthenticator
    /// True right after a deliberate sign-in in this launch (Apple, Google or an email
    /// code), until the device token it was for is asked for, and for `freshFor` at most
    /// (security.md L5: it used to last the whole launch, so a log-in that never asked for
    /// a token left it true for as long as the app stayed in memory). A session that was
    /// merely restored, or that outlived its device token, needs Face ID or the passcode first.
    var freshSignIn: Bool {
        guard let freshSince else { return false }
        let age = now().timeIntervalSince(freshSince)
        // A clock set back does not make an old sign-in fresh again.
        return age >= 0 && age < Self.freshFor
    }
    /// security.md L4: true while an email code this app sent is being checked and its account loaded.
    @ObservationIgnored private var emailSignInRunning = false
    /// When the deliberate sign-in happened; nil once its token was asked for.
    @ObservationIgnored private var freshSince: Date?
    /// How long a deliberate sign-in may connect with no further question.
    static let freshFor: TimeInterval = 300

    init(
        isOn: @escaping () -> Bool = { Features.realWalletClient },
        makeBackend: @escaping () throws -> WalletBackend = { try PrivyWallet() },
        rpc: EvmRPC = EvmRPC(),
        now: @escaping () -> Date = Date.init,
        knownAddress: @escaping () -> String? = { UserDefaults.standard.string(forKey: "account.address") },
        authenticator: DeviceAuthenticator = LocalDeviceAuthenticator()
    ) {
        self.authenticator = authenticator
        self.isOn = isOn
        self.makeBackend = makeBackend
        self.rpc = rpc
        self.now = now
        self.knownAddress = knownAddress
    }

    // MARK: Start (lazy) and restore

    /// First use after a launch: starts the SDK and, if the provider still has a session,
    /// loads the wallet with no screen. Safe to call more than once.
    func restore() async {
        do {
            _ = try await ensureBackend()
        } catch {
            fail(error, during: .start)
        }
    }

    private func ensureBackend() async throws -> WalletBackend {
        guard isOn() else { throw WalletProblem(.switchedOff) }
        if let backend { return backend }
        if let starting { return try await starting.value }
        weak let listener = self
        let task = Task { @MainActor () throws -> WalletBackend in
            let made: WalletBackend
            do { made = try makeBackend() } catch { throw Self.problem(error, during: .start) }
            WalletStarter.started += 1
            await made.setListener { event in
                Task { @MainActor in listener?.handle(event) }
            }
            do { try await made.start() } catch { throw Self.problem(error, during: .start) }
            self.backend = made
            if case .signedOut = self.state { self.state = .working("Opening your wallet") }
            if await made.isSignedIn() {
                self.accountOrigin = nil
                await self.loadAccount(made)
            } else if case .working = self.state {
                self.state = .signedOut
            }
            if let info = try? await made.projectInfo() { self.project = info }
            return made
        }
        starting = task
        defer { starting = nil }
        return try await task.value
    }

    // MARK: Sign in

    func signIn(_ method: Method, email: String? = nil) async {
        do {
            let backend = try await ensureBackend()
            if case .ready = state { return }
            lastMethod = method
            switch method {
            case .email:
                let typed = (email ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                // A local check first, so an obvious typo never leaves the phone.
                guard WalletText.looksLikeEmail(typed) else {
                    state = .failed(WalletProblem(.invalidEmail, detail: "local check: expected name@domain.tld"))
                    return
                }
                state = .working("Sending a code")
                do {
                    flowId = try await backend.sendEmailCode(typed)
                } catch {
                    return fail(error, during: .sendCode)
                }
                awaitingCode = true
                state = .signedOut
            case .apple, .google, .x:
                let provider: WalletOAuthProvider = switch method {
                case .apple: .apple
                case .google: .google
                default: .x
                }
                state = .working("Waiting for \(method.label)")
                pendingOAuth = PendingOAuth(started: now(), flowId: nil)
                do {
                    let flow = try await backend.signInWithOAuthFlow(provider)
                    // A flow id only: the SDK's String could be something else (an auth URL);
                    // then there is nothing to compare and only the pending marker applies.
                    if let flow, Self.looksLikeFlowId(flow), pendingOAuth != nil { pendingOAuth?.flowId = flow }
                } catch {
                    pendingOAuth = nil
                    return fail(error, during: .oauth)
                }
                // Some flows finish inside the call, others when the callback arrives.
                if await backend.isSignedIn() {
                    pendingOAuth = nil
                    accountOrigin = nil
                    await loadAccount(backend, afterSignIn: true)
                }
            }
        } catch {
            fail(error, during: .start)
        }
    }

    func verifyEmail(code raw: String) async {
        let code = raw.filter(\.isNumber)
        guard code.count == 6 else {
            state = .failed(WalletProblem(.badCode, detail: "local check: got \(code.count) digits"))
            return
        }
        guard let backend, let flowId else {
            state = .failed(WalletProblem(.badCode, detail: "no code was sent in this session"))
            return
        }
        state = .working("Checking the code")
        // security.md L4: from here until the account is loaded, this function owns the
        // sign-in. The kit's own "signed in" event must not start a second, unchecked load.
        emailSignInRunning = true
        defer { emailSignInRunning = false }
        do {
            let isNew = try await backend.verifyEmailCode(flowId: flowId, code: code)
            accountOrigin = isNew ? "new" : "existing"
            awaitingCode = false
            self.flowId = nil
            await loadAccount(backend, afterSignIn: true)
        } catch {
            fail(error, during: .verifyCode)
        }
    }

    /// The method of the last sign-in started in this session, for "Try again".
    private(set) var lastMethod: Method?

    /// Puts a failed wallet back to where the person can try again; an emailed
    /// code that is still waiting stays waiting.
    func clearProblem() {
        pendingOAuth = nil
        if case .failed = state { state = .signedOut }
    }

    /// Back from "enter the code" to "enter your email".
    func cancelCode() {
        flowId = nil
        awaitingCode = false
        if case .failed = state { state = .signedOut }
    }

    /// `<bundle id>://cdp-oauth-callback…` and nothing else.
    nonisolated static func isOAuthCallback(_ url: URL, bundleId: String? = Bundle.main.bundleIdentifier) -> Bool {
        guard let bundleId, let scheme = url.scheme else { return false }
        return scheme.lowercased() == bundleId.lowercased() && url.host?.lowercased() == "cdp-oauth-callback"
    }

    nonisolated static func looksLikeFlowId(_ text: String) -> Bool {
        !text.isEmpty && text.count <= 128 && !text.contains("/") && !text.contains(":")
    }

    /// fix-ios #3: true only for a callback this app asked for: an Apple/Google sign-in
    /// started here, less than `oauthLifetime` ago, the SDK already running, no wallet
    /// session yet, and (when both sides carry one) the same flow id.
    func acceptsOAuthCallback(_ url: URL) -> Bool {
        guard Self.isOAuthCallback(url), let pending = pendingOAuth, backend != nil, signer == nil else { return false }
        if case .ready = state { return false }
        guard now().timeIntervalSince(pending.started) < Self.oauthLifetime else {
            pendingOAuth = nil
            return false
        }
        // fix2 (verify 3b): with a flow id in hand, the callback must carry exactly one
        // `flow_id` (exact, case-sensitive name) equal to it. Missing, repeated,
        // differently spelled or different: dropped. No id in hand: the marker rule above.
        if let expected = pending.flowId {
            let ids = (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [])
                .filter { $0.name == "flow_id" }
            guard ids.count == 1, ids[0].value == expected else { return false }
        }
        return true
    }

    /// The system sheet came back through the app instead of capturing the URL itself.
    /// Anything this app did not ask for is dropped silently: it never reaches the SDK
    /// and never starts it.
    func handleOAuthCallback(_ url: URL) async {
        guard acceptsOAuthCallback(url), let backend else { return }
        pendingOAuth = nil
        do {
            try await backend.handleOAuthCallback(url)
            if await backend.isSignedIn() { await loadAccount(backend, afterSignIn: true) }
        } catch {
            fail(error, during: .oauth)
        }
    }

    // MARK: Account

    private func loadAccount(_ backend: WalletBackend, afterSignIn: Bool = false) async {
        state = .working("Opening your wallet")
        do {
            let user = try await backend.currentUser()
            let address: String
            if let first = user.evmAddresses.first {
                address = first
            } else {
                // Privy makes no wallet at sign-in from a phone, so a new user gets theirs here, once.
                address = try await backend.createEoa()
                accountOrigin = "created here, by this app"
            }
            // fix-ios #3 / #8: a fresh sign-in that opens a different wallet from the one
            // this iPhone's device token belongs to is not adopted. Sign that session out.
            if afterSignIn, let known = knownAddress(), !known.isEmpty, known.lowercased() != address.lowercased() {
                try? await backend.signOut()
                clear()
                state = .failed(WalletProblem(.differentWallet,
                    detail: "This iPhone: \(WalletAddress.short(known)). That sign-in: \(WalletAddress.short(address))."))
                return
            }
            methods = user.methods
            mfaEnrolled = user.mfaEnrolled
            freshSince = afterSignIn ? now() : nil
            signer = BackendSigner(address: address, backend: backend, rpc: rpc)
            state = .ready(address)
        } catch {
            signer = nil
            fail(error, during: .loadAccount)
        }
    }

    private func handle(_ event: WalletEvent) {
        switch event {
        case .signedIn:
            if case .ready = state { return }
            // security.md L4: an email code is being checked right now. `verifyEmail` loads
            // the account itself, once, with the different-wallet stop. A second load
            // started here would run without the stop and could interleave with it.
            if emailSignInRunning { return }
            // The stop just signed a session out: a late event about that session is not a sign-in.
            if case .failed(let problem) = state, problem.kind == .differentWallet { return }
            // A sign-in this app started finishing through the listener is still a sign-in:
            // the different-wallet stop applies (fix-ios #3).
            let started = pendingOAuth != nil
            pendingOAuth = nil
            if let backend { Task { await loadAccount(backend, afterSignIn: started) } }
        case .signedOut:
            clear()
        case .oauthFailed(let text):
            let lowered = text.lowercased()
            pendingOAuth = nil
            if lowered.contains("cancel") {
                state = .signedOut
            } else {
                state = .failed(WalletProblem.from(.other(text), during: .oauth))
            }
        }
    }

    func signOut() async {
        guard let backend else {
            clear()
            return
        }
        do {
            try await backend.signOut()
            clear()
        } catch {
            clear()
            fail(error, during: .signOut)
        }
    }

    private func clear() {
        signer = nil
        methods = []
        mfaEnrolled = []
        accountOrigin = nil
        awaitingCode = false
        flowId = nil
        pendingOAuth = nil
        freshSince = nil
        state = .signedOut
    }

    /// fix-ios #5/#7: asks for Face ID or the passcode; a phone with no passcode (or a
    /// simulator) refuses. Returns the problem to show, nil when confirmed.
    func confirmItIsYou(_ reason: String) async -> WalletProblem? {
        do {
            try await authenticator.authenticate(reason: reason)
            return nil
        } catch DeviceAuthProblem.cancelled {
            return WalletProblem(.cancelled, detail: "device authentication closed")
        } catch let problem as DeviceAuthProblem {
            return WalletProblem(.notConfirmed, detail: problem.sentence)
        } catch {
            return WalletProblem(.notConfirmed, detail: "\(error)")
        }
    }

    static let linkReason = "Add a sign-in to your Pantessa wallet"
    static let reconnectReason = "Log in again: connect this iPhone to your Pantessa account"


    // MARK: Linking (thin, no UI)

    func linkApple() async -> WalletProblem? { await link(.apple) }
    func linkGoogle() async -> WalletProblem? { await link(.google) }
    func linkX() async -> WalletProblem? { await link(.x) }

    private func link(_ provider: WalletOAuthProvider) async -> WalletProblem? {
        guard let backend, case .ready = state else { return WalletProblem(.signedOut) }
        // fix-ios #5: a linked sign-in is as good as the key. Confirm it is the owner first.
        if let problem = await confirmItIsYou(Self.linkReason) { return problem }
        do {
            try await backend.link(provider)
            if let user = try? await backend.currentUser() { methods = user.methods }
            return nil
        } catch {
            return Self.problem(error, during: .link)
        }
    }

    // MARK: Diagnostics

    /// Signs `WalletText.testMessage` and nothing else.
    func signTestMessage() async -> Result<String, WalletProblem> {
        guard let signer else { return .failure(WalletProblem(.signedOut)) }
        do {
            return .success(try await signer.signMessage(WalletText.testMessage))
        } catch {
            return .failure(Self.problem(error, during: .sign))
        }
    }

    // MARK: Problems

    private func fail(_ error: Error, during step: WalletStep) {
        state = .failed(Self.problem(error, during: step))
    }

    nonisolated static func problem(_ error: Error, during step: WalletStep) -> WalletProblem {
        if let problem = error as? WalletProblem { return problem }
        if let sdk = error as? WalletSDKError { return WalletProblem.from(sdk, during: step) }
        if error is EvmRPCError { return WalletProblem(.offline, detail: "\(error)") }
        let ns = error as NSError
        return WalletProblem(step == .start ? .sdkStart : .sdk, detail: "\(ns.domain) \(ns.code): \(ns.localizedDescription)")
    }
}

// MARK: - The signer backed by the SDK

/// `signMessage` through the SDK; `send` through the SDK on Base only, after the
/// floor (`SendFloor`) and with the chain's pending nonce read first.
final class BackendSigner: WalletSigner {
    let address: String?
    private let backend: WalletBackend
    private let rpc: EvmRPC

    init(address: String, backend: WalletBackend, rpc: EvmRPC) {
        self.address = address
        self.backend = backend
        self.rpc = rpc
    }

    func signMessage(_ text: String) async throws -> String {
        guard let address else { throw WalletProblem(.signedOut) }
        do {
            return try await backend.signMessage(address: address, message: text)
        } catch {
            throw AppWallet.problem(error, during: .sign)
        }
    }

    func send(_ tx: EvmTx, permit: SendPermit?, nonce: Int?) async throws -> String {
        try SendFloor.check(tx, permit: permit)
        guard let address else { throw SendRefusal.noAccount }
        // security.md M2 (2026-12-01): ONE number. The executor read the chain's count
        // from two nodes, wrote it in its hold marker and hands it here; the transaction
        // carries exactly that. This signer no longer reads a count of its own, and it
        // never lets the SDK choose: without a number it refuses before anything leaves
        // the phone. (CDP's own nonce was found stale on the website, 13 minutes.)
        guard let nonce, nonce >= 0 else { throw SendRefusal.noNonce }
        do {
            // The permit's id is single use, so a retry of this same request inside the
            // SDK or on the wire cannot become a second transaction.
            return try await backend.sendTransaction(address: address, tx: tx, nonce: nonce,
                                                     idempotencyKey: permit?.id.uuidString.lowercased())
        } catch {
            throw AppWallet.problem(error, during: .sign)
        }
    }
}

// MARK: - Wire B: connect the Pantessa account with a signed message

extension AppWallet {
    /// Gets a nonce, signs the EIP-4361 message (`SIWEMessage`), swaps it for the
    /// read-only `yfa_` device token, and hands that to `Account`. Throws `WalletProblem`.
    func connectAccount(
        using account: Account,
        api: APIClient,
        deviceName: String? = nil,
        now: Date = Date()
    ) async throws {
        let response = try await deviceToken(api: api, deviceName: deviceName, now: now)
        guard await account.adoptWalletToken(response) else {
            throw WalletProblem(.server, detail: account.problem?.message ?? "the token was not saved")
        }
    }

    /// Wire B without adopting: nonce, the EIP-4361 message signed by this wallet,
    /// `POST /api/app/siwe/token`. Returns the server's answer, after checking it
    /// names this wallet's address. Throws `WalletProblem`.
    func deviceToken(api: APIClient, deviceName: String? = nil, now: Date = Date()) async throws -> AppTokenResponse {
        guard case .ready(let address) = state, let signer else { throw WalletProblem(.signedOut) }
        // fix-ios #7: only a sign-in made just now connects with no further question. A
        // restored session, or one that outlived this iPhone's removal on the site, must be
        // confirmed with Face ID or the passcode before it mints a new device token.
        if !freshSignIn, let problem = await confirmItIsYou(Self.reconnectReason) {
            throw problem
        }
        let deviceName = DeviceName.clean(deviceName ?? UIDevice.current.name)
        let nonce: String
        do {
            nonce = try await api.siweNonce(address: address).nonce
        } catch {
            throw Self.connectProblem(error)
        }
        // fix-ios #10: the nonce goes into the signed message; letters and digits only.
        guard SIWEMessage.isValidNonce(nonce) else {
            throw WalletProblem(.connectRefused, detail: "the site sent a nonce that is not 8+ letters and digits")
        }
        let message = SIWEMessage.build(address: address, nonce: nonce, base: api.siweBase, issuedAt: now)
        let signature: String
        do {
            signature = try await signer.signMessage(message)
        } catch {
            throw Self.problem(error, during: .sign)
        }
        let response: AppTokenResponse
        do {
            response = try await api.siweToken(message: message, signature: signature, deviceName: deviceName)
        } catch {
            throw Self.connectProblem(error)
        }
        guard response.address.lowercased() == address.lowercased() else {
            throw WalletProblem(.addressMismatch, detail: "site: \(response.address) wallet: \(address)")
        }
        // The sign-in has done its one job; the next token needs Face ID or the passcode.
        freshSince = nil
        return response
    }

    nonisolated static func connectProblem(_ error: Error) -> WalletProblem {
        guard let api = error as? APIError else { return problem(error, during: .sign) }
        switch api {
        case .invalidCode: return WalletProblem(.connectExpired, detail: "400 invalid_or_expired")
        case .tooManyDevices: return WalletProblem(.tooManyDevices, detail: "400 too_many_devices")
        case .rateLimited: return WalletProblem(.rateLimited, detail: "429 rate_limited")
        case .offline: return WalletProblem(.offline, detail: "offline")
        case .unauthorized: return WalletProblem(.connectRefused, detail: "401")
        case .http(let status) where status < 500: return WalletProblem(.connectRefused, detail: "\(status)")
        case .http(let status): return WalletProblem(.server, detail: "\(status)")
        case .badResponse: return WalletProblem(.server, detail: "unreadable response")
        }
    }
}
