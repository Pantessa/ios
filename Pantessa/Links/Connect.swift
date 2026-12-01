import CryptoKit
import Foundation

/// The pure parts of connecting this iPhone: no network, no screen, no Keychain.
/// Everything here is covered by `ConnectTests`.

extension Data {
    /// Base64 for URLs, without padding (RFC 4648 section 5).
    var base64URL: String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func random(_ count: Int) -> Data {
        var generator = SystemRandomNumberGenerator()
        return Data((0..<count).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
    }
}

/// Proof Key for Code Exchange (RFC 7636), method S256. The app keeps the
/// verifier, the sign-in page only ever sees the challenge.
enum PKCE {
    /// 32 random bytes as 43 URL-safe characters.
    static func verifier() -> String {
        Data.random(32).base64URL
    }

    static func challenge(for verifier: String) -> String {
        Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
    }
}

/// One press of "Sign in": the secret this app keeps and the state it expects back.
struct SignInAttempt: Equatable {
    let verifier: String
    let state: String

    init(verifier: String = PKCE.verifier(), state: String = Data.random(16).base64URL) {
        self.verifier = verifier
        self.state = state
    }

    /// `<base>/app/connect?challenge=<S256>&state=<random>&name=<device name>`
    /// plus `&start=apple|google|email` when a provider button was pressed: the
    /// page opens on that provider. A page that does not know `start` ignores it.
    func pageURL(base: URL, deviceName: String, start: SignInMethod? = nil) -> URL {
        var components = URLComponents(url: base.appending(path: "app/connect"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "challenge", value: PKCE.challenge(for: verifier)),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "name", value: DeviceName.clean(deviceName)),
        ]
        if let start {
            components.queryItems?.append(URLQueryItem(name: "start", value: start.rawValue))
        }
        return components.url!
    }
}

enum DeviceName {
    /// Trimmed, at most 40 characters, "iPhone" when empty: the server's rule.
    static func clean(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "iPhone" : String(trimmed.prefix(40))
    }
}

/// The 8-character code a signed-in computer shows at pantessa.com/app/pair.
enum PairCode {
    /// No 0 O 1 I L U, so a code read aloud or typed cannot be mistaken.
    static let alphabet = "ABCDEFGHJKMNPQRSTVWXYZ23456789"
    static let length = 8

    /// What the person typed or pasted, reduced to the code's own characters:
    /// upper case, no dash or spaces, at most 8. A pasted
    /// `pantessa://pair?code=…` link works too.
    static func clean(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.contains("://") {
            // A link: only its `code` counts, never the letters of the address.
            text = URLComponents(string: text)?.queryItems?.first(where: { $0.name == "code" })?.value ?? ""
        }
        return String(text.uppercased().filter { alphabet.contains($0) }.prefix(length))
    }

    /// The code in a scanned QR, or nil when the QR is something else. Stricter
    /// than typing: only the pair link, or a bare code, counts.
    static func fromScan(_ payload: String) -> String? {
        let text = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: text), case .pair(let code)? = ConnectLink(url: url) { return code }
        guard text.range(of: "^[A-Za-z0-9]{4}[- ]?[A-Za-z0-9]{4}$", options: .regularExpression) != nil,
              isComplete(text)
        else { return nil }
        return clean(text)
    }

    /// `ABCD-EFGH`, and the same grouping while the code is still being typed.
    static func display(_ raw: String) -> String {
        let code = clean(raw)
        guard code.count > 4 else { return code }
        return code.prefix(4) + "-" + code.dropFirst(4)
    }

    /// True only when the pair field's own text must be re-written: it holds a
    /// character a code never has, or more than 8. Lower case and a missing dash
    /// are left as typed (the cells and VoiceOver show `display`), because
    /// re-writing the field under a fast typist dropped the next keystroke.
    static func needsRewrite(_ raw: String) -> Bool {
        clean(raw) != raw.uppercased().filter { $0 != "-" }
    }

    static func isComplete(_ raw: String) -> Bool {
        clean(raw).count == length
    }

    /// True when the person typed a letter or digit a code never contains.
    static func hasStrayCharacters(_ raw: String) -> Bool {
        raw.uppercased().contains { ($0.isLetter || $0.isNumber) && !alphabet.contains($0) }
    }
}

/// A `pantessa://` link the app can act on.
enum ConnectLink: Equatable {
    /// The sign-in page coming back: `pantessa://connect?code=…&state=…`
    case signIn(code: String, state: String)
    /// The QR code on a computer: `pantessa://pair?code=…`
    case pair(code: String)

    static let scheme = "pantessa"

    init?(url: URL) {
        guard url.scheme?.lowercased() == Self.scheme,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return nil }
        func value(_ name: String) -> String? {
            components.queryItems?.first(where: { $0.name == name })?.value
        }
        switch components.host?.lowercased() {
        case "connect":
            guard let code = value("code"), let state = value("state"),
                  code.range(of: "^[0-9A-Za-z_-]{16,256}$", options: .regularExpression) != nil,
                  !state.isEmpty
            else { return nil }
            self = .signIn(code: code, state: state)
        case "pair":
            guard let raw = value("code"), PairCode.isComplete(raw) else { return nil }
            self = .pair(code: PairCode.clean(raw))
        default:
            return nil
        }
    }

    /// The sign-in code, only when `state` is the one this app made for this attempt.
    func signInCode(for attempt: SignInAttempt?) -> String? {
        guard case .signIn(let code, let state) = self, let attempt, attempt.state == state else { return nil }
        return code
    }
}

/// What this iPhone holds: a read-only device token, or (the older way) an access key.
enum Credential: Equatable {
    /// `yfa_` + 64 hex. Can read link stats and identity, nothing else.
    case deviceToken(String)
    /// `yf_` + 64 hex. A site agent key; the app only ever reads with it.
    case accessKey(String)

    init?(stored raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.range(of: "^yfa_[0-9a-f]{64}$", options: .regularExpression) != nil {
            self = .deviceToken(trimmed)
        } else if let key = AccessKey.normalized(trimmed) {
            self = .accessKey(key)
        } else {
            return nil
        }
    }

    var secret: String {
        switch self {
        case .deviceToken(let token): return token
        case .accessKey(let key): return key
        }
    }

    var isDeviceToken: Bool {
        if case .deviceToken = self { return true }
        return false
    }
}

enum AccessKey {
    /// Site keys are `yf_` followed by 64 hex characters.
    static func normalized(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.range(of: "^yf_[0-9a-fA-F]{64}$", options: .regularExpression) != nil else { return nil }
        return trimmed
    }

    /// "yf_1a2b3c4d…" for showing which key is connected without showing the key.
    static func preview(_ key: String) -> String {
        String(key.prefix(11)) + "…"
    }
}

/// How this iPhone got connected. Shown on the account screen.
enum ConnectMethod: String {
    case signedIn, paired, key
    // BEGIN lane wallet-core: connected by the wallet inside the app (wire B).
    case wallet
    // END lane wallet-core

    var sentence: String {
        switch self {
        case .signedIn: return "Signed in on this iPhone"
        case .paired: return "Paired with your computer"
        case .key: return "Connected with an access key"
        // BEGIN lane wallet-core
        case .wallet: return "Signed in with the wallet in this app"
        // END lane wallet-core
        }
    }
}

enum WalletAddress {
    /// "0x1a2b…9f0e"
    static func short(_ address: String) -> String {
        guard address.count > 12 else { return address }
        return address.prefix(6) + "…" + address.suffix(4)
    }
}
