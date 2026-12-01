import Foundation
import Observation

// Lane join (squad app-transact, 2026-11-30): the wallet IS the account flow's
// in-app sign-in. `AppWallet` stays the one wallet object; this thin adapter
// gives the flow the `NativeSignIn` it draws, and gets the device token by
// wire B (nonce, SIWE message signed by the wallet, `POST /api/app/siwe/token`).
//
// It is created only while `Features.wallet` is on (see `RootView`). Creating it
// starts nothing: the CDP client is made on the first sign-in or restore.

@MainActor
@Observable
final class WalletSignIn: NativeSignIn {
    let wallet: AppWallet
    @ObservationIgnored private let api: APIClient
    /// A wire B failure (the wallet is ready, the site said no). Shown by the flow
    /// with "Try again", which asks for a new token.
    private(set) var connectProblem: WalletProblem?

    init(wallet: AppWallet, api: APIClient = .shared) {
        self.wallet = wallet
        self.api = api
    }

    var state: NativeSignInState {
        if let connectProblem { return .failed(Self.shown(connectProblem)) }
        return Self.state(of: wallet.state, awaitingCode: wallet.awaitingCode)
    }

    /// The pure mapping, tested on its own: a cancelled sheet is `.closed`, never an error.
    nonisolated static func state(of state: AppWallet.State, awaitingCode: Bool) -> NativeSignInState {
        switch state {
        case .signedOut: return awaitingCode ? .awaitingEmailCode : .signedOut
        case .working(let text): return .working(text)
        case .ready(let address): return .ready(address: address)
        case .failed(let problem):
            if problem.kind == .cancelled { return .closed }
            return .failed(shown(problem))
        }
    }

    nonisolated static func shown(_ problem: WalletProblem) -> NativeSignInProblem {
        NativeSignInProblem(sentence: problem.sentence, detail: problem.detail.isEmpty ? "\(problem.kind)" : problem.detail)
    }

    func signIn(_ method: SignInMethod, email: String?) async {
        connectProblem = nil
        wallet.clearProblem()
        let mapped: AppWallet.Method = switch method {
        case .apple: .apple
        case .google: .google
        case .email: .email
        }
        await wallet.signIn(mapped, email: email)
    }

    func verifyEmail(code: String) async {
        await wallet.verifyEmail(code: code)
    }

    func signOut() async {
        connectProblem = nil
        await wallet.signOut()
    }

    func restore() async {
        await wallet.restore()
    }

    func retry() async {
        if connectProblem != nil {
            // The wallet is still ready: clearing the problem brings `.ready` back,
            // and the flow asks for the token again.
            connectProblem = nil
            return
        }
        let method = wallet.lastMethod
        wallet.clearProblem()
        // An email sign-in goes back to its field (or its code); Apple and Google open again.
        if let method, method != .email {
            await wallet.signIn(method)
        }
    }

    func deviceToken(deviceName: String) async throws -> AppTokenResponse {
        connectProblem = nil
        do {
            return try await wallet.deviceToken(api: api, deviceName: deviceName)
        } catch let problem as WalletProblem {
            connectProblem = problem
            throw NativeSignInShown()
        } catch {
            connectProblem = AppWallet.problem(error, during: .sign)
            throw NativeSignInShown()
        }
    }
}
