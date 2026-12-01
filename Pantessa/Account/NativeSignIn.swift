import SwiftUI

/// The three providers, in the order the account flow shows them. The raw
/// value is the `start=` query of the sign-in page.
enum SignInMethod: String, CaseIterable, Equatable {
    case apple, google, email
}

/// Where a sign-in inside the app stands. The account flow draws only this.
enum NativeSignInState: Equatable {
    case signedOut
    /// Busy; the sentence is shown beside the loader ("Opening Apple").
    case working(String)
    /// A code was emailed: the flow shows the code field and calls `verifyEmail`.
    case awaitingEmailCode
    /// Signed in, with this wallet address. The flow then asks for the device token.
    case ready(address: String)
    /// The person closed the provider's sheet. Not an error: said quietly.
    case closed
    /// One plain sentence and the raw text under "Details". The flow offers "Try again".
    case failed(NativeSignInProblem)
}

/// A sign-in problem as the flow shows it: one sentence, the raw words under "Details".
struct NativeSignInProblem: Equatable {
    let sentence: String
    let detail: String
}

/// Thrown by `deviceToken` when the problem is already on screen through `state`,
/// so `Account` does not show a second one.
struct NativeSignInShown: Error {}

/// What `AccountFlow` needs from a sign-in that happens INSIDE the app (lane
/// `wallet-core`'s `AppWallet`, through a small adapter). It is used only when
/// `Features.wallet` is on AND one was injected with `.nativeSignIn(_:)`;
/// otherwise the buttons open the web sign-in sheet.
///
/// The conforming class must be `@Observable` (or publish `state` some other
/// way SwiftUI tracks), so the flow redraws when `state` changes.
@MainActor
protocol NativeSignIn: AnyObject {
    var state: NativeSignInState { get }
    /// Starts a provider. `email` is given only for `.email`.
    func signIn(_ method: SignInMethod, email: String?) async
    func verifyEmail(code: String) async
    /// Forget the wallet session on this iPhone. Called by `Account.signOut()`
    /// and when the site removed this iPhone.
    func signOut() async
    /// After a launch: bring back a sign-in that is still alive, with no screen.
    func restore() async
    /// The "Try again" under a problem: the same step again.
    func retry() async
    /// Called once `state` is `.ready`: get the read-only device token for this
    /// wallet with no web page (README wire B: nonce, sign the SIWE message,
    /// `POST /api/app/siwe/token`). Throw an `APIError`, or `NativeSignInShown`
    /// when the problem is already in `state`.
    func deviceToken(deviceName: String) async throws -> AppTokenResponse
}

private struct NativeSignInKey: EnvironmentKey {
    nonisolated(unsafe) static let defaultValue: (any NativeSignIn)? = nil
}

extension EnvironmentValues {
    /// The in-app sign-in, when one was injected. Nil in every build that ships today.
    var nativeSignIn: (any NativeSignIn)? {
        get { self[NativeSignInKey.self] }
        set { self[NativeSignInKey.self] = newValue }
    }
}

extension View {
    /// Joins an in-app sign-in to the one account flow: put it once, at the app's
    /// root, INSIDE `.environment(account)`. The flow uses it while `Features.wallet`
    /// is on, and `Account.signOut()` resets it.
    func nativeSignIn(_ native: (any NativeSignIn)?) -> some View {
        modifier(NativeSignInJoin(native: native))
    }
}

private struct NativeSignInJoin: ViewModifier {
    let native: (any NativeSignIn)?
    @Environment(Account.self) private var account

    func body(content: Content) -> some View {
        content
            .environment(\.nativeSignIn, native)
            .onAppear { account.native = native }
    }
}

#if DEBUG
/// `-accountFlowNative email|code|working|failed` (with `-wallet YES`): a stand-in that
/// never talks to anything, to SEE the in-app states of the flow. Not a wallet.
@MainActor
@Observable
final class PreviewNativeSignIn: NativeSignIn {
    private(set) var state: NativeSignInState

    init(_ name: String) {
        switch name {
        case "code": state = .awaitingEmailCode
        case "working": state = .working("Opening Apple")
        case "failed", "notallowed": state = .failed(Self.sample(.notAllowed, "api 403 forbidden: origin not allowed for this project [correlation 7f1c…]"))
        case "attestation": state = .failed(Self.sample(.attestation, "api 401 unauthorized: app attestation failed"))
        case "mfa": state = .failed(Self.sample(.mfaNeeded, "mfa(listenerRequired): MFA verification required"))
        case "offline": state = .failed(Self.sample(.offline, "network: The Internet connection appears to be offline."))
        case "closed", "cancelled": state = .closed
        case "differentwallet": state = .failed(NativeSignInProblem(
            sentence: WalletProblem(.differentWallet, detail: "This iPhone: 0x1111…1111. That sign-in: 0x8f3a…2E4f.").sentence,
            detail: "differentWallet"))
        case "ready": state = .ready(address: "0x8f3a41c07d2be95a66f01c2d94e7b35a0c1d2e4f")
        default: state = .signedOut
        }
    }

    func signIn(_ method: SignInMethod, email: String?) async {
        state = method == .email ? .awaitingEmailCode : .working("Opening \(method.rawValue.capitalized)")
    }
    private static func sample(_ kind: WalletProblem.Kind, _ raw: String) -> NativeSignInProblem {
        NativeSignInProblem(sentence: WalletProblem(kind).sentence, detail: raw)
    }

    func verifyEmail(code: String) async {
        state = .failed(NativeSignInProblem(sentence: "This is a preview. Nothing was sent.", detail: "preview stand-in"))
    }
    func signOut() async { state = .signedOut }
    func restore() async {}
    func retry() async { state = .signedOut }
    /// The preview never reaches a site: it stays "Connecting this iPhone".
    func deviceToken(deviceName: String) async throws -> AppTokenResponse {
        try await Task.sleep(for: .seconds(3600))
        throw APIError.offline
    }
}
#endif
