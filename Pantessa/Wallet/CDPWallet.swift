import AuthenticationServices
import CDPCore
import Foundation

// Lane wallet-core (2026-11-30): the ONLY file that talks to Coinbase's SDK.
// cdp-swift 0.1.1 (CDPCore). Every call below was checked against the shipped
// CDPCore.swiftinterface (quoted in squad-app-transact-2026-11-30/wallet-core.md).
// Created only by `AppWallet`'s lazy starter, and only while the wallet switch is on.

final class CDPWallet: WalletBackend, @unchecked Sendable {
    /// Same CDP project as the website (a public client identifier, shipped to browsers too).
    static let projectId = "172e3abb-3698-4922-a6dc-448721f129cd"

    /// The scheme the system sign-in sheet returns on: `<bundle id>://cdp-oauth-callback`.
    /// It must be allow-listed in the CDP Portal exactly so.
    static var callbackScheme: String { Bundle.main.bundleIdentifier ?? "com.pantessa.app" }

    private let client: WalletsClient
    private var listenerIds: [UUID] = []

    init() throws {
        do {
            // `createOnLogin: .eoa` mirrors the website's `createOnLogin: 'eoa'`.
            // No analytics switch exists in 0.1.1; `debugging: false` keeps SDK logs off.
            client = try WalletsClient(config: CDPCoreConfig(
                projectId: Self.projectId,
                debugging: false,
                ethereum: EthereumConfig(createOnLogin: .eoa),
                callbackURLScheme: Self.callbackScheme
            ))
        } catch {
            throw Self.translate(error)
        }
    }

    func start() async throws {
        // `start()` does not throw in 0.1.1: it restores the session and registers services.
        await client.start()
    }

    func isSignedIn() async -> Bool { await client.isSignedIn() }

    func setListener(_ listener: @escaping @Sendable (WalletEvent) -> Void) async {
        let auth = await client.onAuthStateChange { user in
            listener(user == nil ? .signedOut : .signedIn)
        }
        let oauth = await client.onOAuthStateChange { flow in
            guard let flow, flow.status == .error else { return }
            listener(.oauthFailed([flow.error, flow.errorDescription].compactMap { $0 }.joined(separator: ": ")))
        }
        listenerIds = [auth, oauth]
    }

    func sendEmailCode(_ email: String) async throws -> String {
        try await run { try await self.client.signInWithEmail(SignInWithEmailOptions(email: email)).flowId }
    }

    func verifyEmailCode(flowId: String, code: String) async throws -> Bool {
        try await run { try await self.client.verifyEmailOTP(VerifyEmailOTPOptions(flowId: flowId, otp: code)).isNewUser }
    }

    func signInWithOAuth(_ provider: WalletOAuthProvider) async throws {
        _ = try await signInWithOAuthFlow(provider)
    }

    /// `WalletsClient.signInWithOAuth(providerType:redirectUrl:) -> String` (CDPCore 0.1.1
    /// .swiftinterface). The interface does not name the String; AppWallet uses it as a
    /// flow id only when it looks like one.
    func signInWithOAuthFlow(_ provider: WalletOAuthProvider) async throws -> String? {
        try await run { try await self.client.signInWithOAuth(providerType: Self.oauth(provider)) }
    }

    func handleOAuthCallback(_ url: URL) async throws {
        try await run { try await self.client.handleOAuthCode(url: url) }
    }

    func currentUser() async throws -> WalletUser {
        let user = try await run { try await self.client.getAuthenticatedEndUser() }
        var methods: [AppWallet.Method] = []
        if user.authenticationMethods.apple != nil { methods.append(.apple) }
        if user.authenticationMethods.google != nil { methods.append(.google) }
        if user.authenticationMethods.email != nil { methods.append(.email) }
        return WalletUser(
            evmAddresses: user.evmAccountObjects?.map(\.address) ?? [],
            methods: methods,
            mfaEnrolled: getEnrolledMfaMethods(user: user).map(\.rawValue)
        )
    }

    func createEoa() async throws -> String {
        try await run { try await self.client.createEvmEoaAccount().address }
    }

    func signMessage(address: String, message: String) async throws -> String {
        try await run {
            try await self.client.signEvmMessage(SignEvmMessageOptions(evmAccount: address, message: message)).signature
        }
    }

    func sendTransaction(address: String, tx: EvmTx, nonce: Int?, idempotencyKey: String?) async throws -> String {
        // Belt and braces: `BackendSigner` already refused anything but Base.
        guard tx.chainId == WalletChain.base else { throw SendRefusal.wrongChain(tx.chainId) }
        let transaction = EvmTransaction(chainId: tx.chainId, nonce: nonce, to: tx.to, value: tx.value, data: tx.data)
        return try await run {
            try await self.client.sendEvmTransaction(SendEvmTransactionOptions(
                evmAccount: address, network: .base, transaction: transaction, idempotencyKey: idempotencyKey
            )).transactionHash
        }
    }

    func link(_ provider: WalletOAuthProvider) async throws {
        _ = try await run {
            switch provider {
            case .apple: return try await self.client.linkApple()
            case .google: return try await self.client.linkGoogle()
            }
        }
    }

    func signOut() async throws {
        try await run { try await self.client.signOut() }
    }

    func projectInfo() async throws -> WalletProjectInfo {
        let config = try await run { try await self.client.getProjectConfig() }
        return WalletProjectInfo(
            mfaEnabled: config.mfaEnabled,
            verificationWindowSeconds: config.verificationWindowSeconds,
            requireVerificationOnLogin: config.requireVerificationOnLogin,
            promptEnrollmentOnLogin: config.promptEnrollmentOnLogin
        )
    }

    // MARK: Errors

    private func run<T>(_ body: () async throws -> T) async throws -> T {
        do { return try await body() } catch { throw Self.translate(error) }
    }

    private static func oauth(_ provider: WalletOAuthProvider) -> OAuth2ProviderType {
        switch provider {
        case .apple: return .apple
        case .google: return .google
        }
    }

    /// Each `CDPCoreError` case to the `WalletSDKError` case of the same name.
    static func translate(_ error: Error) -> WalletSDKError {
        if let mine = error as? WalletSDKError { return mine }
        if let e = error as? CDPCoreError {
            switch e {
            case .notInitialized(let m): return .notInitialized(m)
            case .notSignedIn(let m): return .notSignedIn(m)
            case .accountNotFound(let m): return .accountNotFound(m)
            case .inputValidation(let m): return .inputValidation(m)
            case .validation(let m): return .validation(m)
            case .internal(let m): return .internalError(m)
            case .mfa(let code, let m): return .mfa(code: code.rawValue, message: m)
            case .swap(let code, let m): return .other("swap(\(code.rawValue)): \(m)")
            case .customAuth(let m): return .other("customAuth: \(m)")
            case let .api(status, type, message, correlationId):
                return .api(status: status, type: type, message: message, correlationId: correlationId)
            case .network(let m): return .network(m)
            case .alreadySignedIn(let m): return .alreadySignedIn(m)
            @unknown default: return .other("\(e)")
            }
        }
        if let web = error as? ASWebAuthenticationSessionError, web.code == .canceledLogin {
            return .cancelled("\(web.code)")
        }
        let ns = error as NSError
        return .other("\(ns.domain) \(ns.code): \(ns.localizedDescription)")
    }
}
