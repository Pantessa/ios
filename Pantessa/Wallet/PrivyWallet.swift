import AuthenticationServices
import Foundation
import PrivySDK

// The ONLY file that talks to Privy's SDK (privy-ios 2.19.1, module `PrivySDK`). It took
// the place of `CDPWallet.swift` (Coinbase's `CDPCore` 0.1.1) on 2026-12-09. Every call
// below was checked against the shipped `PrivySDK.swiftinterface`.
// Created only by `AppWallet`'s lazy starter, and only where a real client may start
// (`Features.realWalletClient`).

final class PrivyWallet: WalletBackend, @unchecked Sendable {
    /// Public client identifiers from the Privy dashboard (shipped in every build, like a
    /// web app's): App settings > Basics for the app ID, App settings > Clients for the
    /// client ID. With either one empty the wallet answers "could not start" and nothing
    /// from Privy is made. The app SECRET shown beside them is for servers only: never here.
    static let appId = "cmxg0h87y01cj0gk0niltld5y"
    static let appClientId = "client-WY6gcjwePUdb1WiYgFcMffsDQ1L6nDZabfMfUdzexY3sm"

    /// The scheme Privy's Google sheet returns on. It must be an allowed URL scheme of the
    /// app client in the Privy dashboard, exactly so. Apple uses the system's own sheet and
    /// needs no scheme. Named explicitly: left out, Privy takes the first scheme in
    /// Info.plist, which is `pantessa` (the connect links).
    static var callbackScheme: String { Bundle.main.bundleIdentifier ?? "com.pantessa.app" }

    static var isConfigured: Bool { !appId.isEmpty && !appClientId.isEmpty }

    /// `PrivySdk.initialize` may run once per process (a second call is a fatal error), and
    /// `AppWallet` makes a new backend after a failed start. So: one client, made on first use.
    private static let client: any Privy = PrivySdk.initialize(
        // No logging config: the kit's default level is none.
        config: PrivyConfig(appId: appId, appClientId: appClientId)
    )

    private let privy: any Privy
    private let seen = AuthSeen()
    private var watching: Task<Void, Never>?

    init() throws {
        guard Self.isConfigured else {
            throw WalletSDKError.notInitialized("the Privy app ID and client ID are not set (PrivyWallet.swift)")
        }
        privy = Self.client
    }

    deinit { watching?.cancel() }

    func start() async throws {
        // `getAuthState()` waits until the kit is ready and has restored any session.
        seen.set(Self.isAuthenticated(await privy.getAuthState()))
    }

    func isSignedIn() async -> Bool { await privy.getUser() != nil }

    /// Every sign-in this app starts finishes INSIDE its own call (`loginWithCode`,
    /// `oAuth.login`), and `AppWallet` loads the account there, once, with the
    /// different-wallet stop. So the stream reports only what no call here caused: a session
    /// that ended, or one that came back (the phone was offline at launch).
    func setListener(_ listener: @escaping @Sendable (WalletEvent) -> Void) async {
        watching?.cancel()
        let stream = privy.authStateStream
        let seen = seen
        watching = Task {
            for await state in stream {
                // `.notReady` says nothing yet; an unverified session (offline) is not a change.
                guard let now = Self.settled(state) else { continue }
                guard seen.changed(to: now) else { continue }
                if now {
                    if !seen.signingIn { listener(.signedIn) }
                } else {
                    listener(.signedOut)
                }
            }
        }
    }

    /// Privy keys an emailed code by the address it went to, so the address is the flow id.
    func sendEmailCode(_ email: String) async throws -> String {
        try await run { try await self.privy.email.sendCode(to: email) }
        return email
    }

    func verifyEmailCode(flowId: String, code: String) async throws -> Bool {
        try await signingIn {
            let user = try await self.privy.email.loginWithCode(code, sentTo: flowId)
            return Self.isNew(user.createdAt)
        }
    }

    /// Apple: the system's own Sign in with Apple sheet (`ASAuthorizationController`), made
    /// by the kit. Google and X: the system web sign-in sheet, which captures its own return.
    /// Both finish inside this call.
    func signInWithOAuth(_ provider: WalletOAuthProvider) async throws {
        try await signingIn {
            _ = try await self.privy.oAuth.login(with: Self.oauth(provider), appUrlScheme: Self.callbackScheme)
        }
    }

    /// Nothing to hand over: Privy's sheets never come back through the app's URL handler.
    func handleOAuthCallback(_ url: URL) async throws {}

    func currentUser() async throws -> WalletUser {
        let user = try await signedInUser()
        var methods: [AppWallet.Method] = []
        var hasApple = false, hasGoogle = false, hasX = false, hasEmail = false
        for account in user.linkedAccounts {
            switch account {
            case .apple: hasApple = true
            case .google: hasGoogle = true
            case .twitter: hasX = true
            case .email: hasEmail = true
            default: break
            }
        }
        if hasApple { methods.append(.apple) }
        if hasGoogle { methods.append(.google) }
        if hasX { methods.append(.x) }
        if hasEmail { methods.append(.email) }
        return WalletUser(
            // The first wallet made for the user comes first, as on the website.
            evmAddresses: user.embeddedEthereumWallets
                .sorted { $0.hdWalletIndex < $1.hdWalletIndex }
                .map(\.address),
            methods: methods,
            mfaEnrolled: user.mfaMethods.map(Self.name)
        )
    }

    /// Privy makes no wallet at sign-in from a phone; `AppWallet.loadAccount` asks for one,
    /// once, when the user has none.
    func createEoa() async throws -> String {
        let user = try await signedInUser()
        return try await run { try await user.createEthereumWallet().address }
    }

    func signMessage(address: String, message: String) async throws -> String {
        let wallet = try await wallet(address)
        return try await run {
            try await wallet.provider.request(.personalSign(message: message, address: wallet.address))
        }
    }

    func sendTransaction(address: String, tx: EvmTx, nonce: Int?, idempotencyKey: String?) async throws -> String {
        // Belt and braces: `BackendSigner` already refused anything but Base.
        guard tx.chainId == WalletChain.base else { throw SendRefusal.wrongChain(tx.chainId) }
        let wallet = try await wallet(address)
        let value: EthereumRpcRequest.UnsignedEthTransaction.Quantity?
        if let text = tx.value {
            guard let hex = WalletQuantity.hex(text) else {
                throw WalletSDKError.inputValidation("the amount of ETH is not a number: \(text)")
            }
            value = .hexadecimalNumber(hex)
        } else {
            value = nil
        }
        // The chain is named in the transaction itself; the provider is never switched.
        // The number is the caller's (`BackendSigner` refuses without one), so a repeat of
        // this request can only be the same transaction again, never a second one. Privy
        // takes no idempotency key; the gas limit and fees are filled in by the kit.
        let transaction = EthereumRpcRequest.UnsignedEthTransaction(
            from: wallet.address,
            to: tx.to,
            nonce: nonce.map { .int($0) },
            data: tx.data,
            value: value,
            chainId: .int(tx.chainId)
        )
        return try await run {
            try await wallet.provider.request(.ethSendTransaction(transaction: transaction))
        }
    }

    func link(_ provider: WalletOAuthProvider) async throws {
        try await run {
            _ = try await self.privy.oAuth.link(with: Self.oauth(provider), appUrlScheme: Self.callbackScheme)
        }
    }

    func signOut() async throws {
        guard let user = await privy.getUser() else { return }
        await user.logout()
        seen.set(false)
    }

    /// Privy's kit does not report the app's dashboard settings. `AppWallet` keeps `project`
    /// nil and the diagnostics screen says "unknown".
    func projectInfo() async throws -> WalletProjectInfo {
        throw WalletSDKError.other("Privy's kit does not report project settings")
    }

    // MARK: Pieces

    private func signedInUser() async throws -> any PrivyUser {
        guard let user = await privy.getUser() else { throw WalletSDKError.notSignedIn("no Privy session") }
        return user
    }

    private func wallet(_ address: String) async throws -> any EmbeddedEthereumWallet {
        let user = try await signedInUser()
        guard let wallet = user.embeddedEthereumWallets.first(where: { $0.address.lowercased() == address.lowercased() }) else {
            throw WalletSDKError.accountNotFound("this sign-in has no wallet \(address)")
        }
        return wallet
    }

    private func run<T>(_ body: () async throws -> T) async throws -> T {
        do { return try await body() } catch { throw Self.translate(error) }
    }

    /// A sign-in started here: the stream stays quiet about it, and it counts as seen.
    private func signingIn<T>(_ body: () async throws -> T) async throws -> T {
        seen.signingIn = true
        defer { seen.signingIn = false }
        let result = try await run(body)
        seen.set(true)
        return result
    }

    private static func oauth(_ provider: WalletOAuthProvider) -> OAuthProvider {
        switch provider {
        case .apple: return .apple
        case .google: return .google
        case .x: return .twitter
        }
    }

    private static func isAuthenticated(_ state: AuthState) -> Bool {
        if case .authenticated = state { return true }
        return false
    }

    /// true signed in, false signed out, nil when the kit has not decided.
    private static func settled(_ state: AuthState) -> Bool? {
        switch state {
        case .authenticated: return true
        case .unauthenticated: return false
        case .notReady, .authenticatedUnverified: return nil
        @unknown default: return nil
        }
    }

    private static func name(_ method: MfaMethod) -> String {
        switch method {
        case .sms: return "sms"
        case .totp: return "totp"
        case .passkey: return "passkey"
        @unknown default: return "other"
        }
    }

    /// Privy does not say "new user" at sign-in; an account made in the last two minutes is one.
    static func isNew(_ createdAt: Date?, now: Date = Date()) -> Bool {
        guard let createdAt else { return false }
        let age = now.timeIntervalSince(createdAt)
        return age >= 0 && age < 120
    }

    // MARK: Errors

    /// Privy's errors in the app's own words (`WalletSDKError`), so `WalletProblem.from`
    /// keeps choosing the sentence.
    static func translate(_ error: Error) -> WalletSDKError {
        if let mine = error as? WalletSDKError { return mine }
        if let privy = error as? PrivyError { return translate(privy) }
        if let api = error as? ApiError { return translate(api) }
        if let web = error as? ASWebAuthenticationSessionError, web.code == .canceledLogin {
            return .cancelled("\(web.code)")
        }
        if let apple = error as? ASAuthorizationError, apple.code == .canceled {
            return .cancelled("\(apple.code)")
        }
        let ns = error as NSError
        let text = "\(ns.domain) \(ns.code): \(ns.localizedDescription)"
        return text.lowercased().contains("cancel") ? .cancelled(text) : .other(text)
    }

    private static func translate(_ error: PrivyError) -> WalletSDKError {
        let said = error.errorDescription ?? "\(error.errorCode)"
        switch error.errorCode {
        case .initializationFailed:
            return .notInitialized(said)
        case .authenticationFailure(let reason):
            switch reason {
            case .notLoggedIn, .sessionExpired:
                return .notSignedIn(said)
            case .incorrectCredentials:
                return .validation(said)
            case .emailNotFound:
                return .inputValidation(said)
            case .failureDuringAuthentication(let inner):
                return translate(inner)
            case .accountTransferRequired:
                // That sign-in already belongs to another Privy user.
                return .api(status: 409, type: "account_exists", message: said, correlationId: nil)
            default:
                return said.lowercased().contains("cancel") ? .cancelled(said) : .other("authentication: \(reason)")
            }
        case .embeddedWalletFailure(let reason):
            switch reason {
            case .missingOrInvalidMfa: return .mfa(code: "missingOrInvalid", message: said)
            case .timeoutOnMfa: return .mfa(code: "timeout", message: said)
            case .mfaChallengeExpired: return .mfa(code: "challengeExpired", message: said)
            case .mfaVerificationMaxAttemptsReached: return .mfa(code: "maxAttempts", message: said)
            case .noWalletAvailable: return .accountNotFound(said)
            case .invalidRpcParams(let method, let description):
                return .inputValidation("\(method): \(description)")
            default: return .other("wallet: \(reason)")
            }
        @unknown default:
            return .other(said)
        }
    }

    private static func translate(_ error: ApiError) -> WalletSDKError {
        switch error {
        case let .apiError(httpCode, errorCode, description):
            return .api(status: httpCode, type: errorCode, message: description, correlationId: nil)
        case let .networkError(responseCode, description):
            return .network("\(responseCode) \(description ?? "")")
        default:
            return .other(error.errorDescription ?? "\(error)")
        }
    }
}

/// What the auth stream last said, shared between the stream's task and the calls.
private final class AuthSeen: @unchecked Sendable {
    private let lock = NSLock()
    private var authenticated: Bool?
    private var inFlight = false

    var signingIn: Bool {
        get { lock.withLock { inFlight } }
        set { lock.withLock { inFlight = newValue } }
    }

    func set(_ value: Bool) { lock.withLock { authenticated = value } }

    /// True when `value` differs from what was last seen. The first report is never a change.
    func changed(to value: Bool) -> Bool {
        lock.withLock {
            defer { authenticated = value }
            guard let authenticated else { return false }
            return authenticated != value
        }
    }
}
