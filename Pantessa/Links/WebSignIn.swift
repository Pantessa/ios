import AuthenticationServices
import UIKit

/// The system sign-in sheet (`ASWebAuthenticationSession`). It is Safari, not
/// an embedded web view, so wallets and Google sign-in work, and it is not
/// ephemeral, so a person already signed in to pantessa.com in Safari is
/// signed in here too.
@MainActor
final class WebSignIn: NSObject, ASWebAuthenticationPresentationContextProviding {
    enum Outcome: Equatable {
        case callback(URL)
        /// The person closed the sheet. Not an error.
        case cancelled
        case failed
    }

    private var session: ASWebAuthenticationSession?

    func start(url: URL, callbackScheme: String) async -> Outcome {
        await withCheckedContinuation { (continuation: CheckedContinuation<Outcome, Never>) in
            var resumed = false
            func finish(_ outcome: Outcome) {
                guard !resumed else { return }
                resumed = true
                continuation.resume(returning: outcome)
            }

            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme) { callback, error in
                DispatchQueue.main.async {
                    if let callback {
                        finish(.callback(callback))
                    } else if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                        finish(.cancelled)
                    } else {
                        finish(.failed)
                    }
                }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.session = session
            if !session.start() {
                self.session = nil
                finish(.failed)
            }
        }
    }

    func cancel() {
        session?.cancel()
        session = nil
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
            return scene?.keyWindow ?? scene?.windows.first ?? ASPresentationAnchor()
        }
    }
}
