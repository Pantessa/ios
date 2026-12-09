import Foundation

// Lane wallet-core (squad app-transact, 2026-11-30). The wallet's shapes, with no
// wallet-provider code in them: everything here compiles and runs without Privy's SDK, so the
// tests and the rest of the app can use it with the wallet switched off.

/// One EVM transaction as the site builds it (`steps[].tx` of `POST /api/swap/build`).
/// `value` is passed through exactly as the site sent it.
struct EvmTx: Codable, Equatable, Sendable {
    let to: String
    let data: String?
    let value: String?
    let chainId: Int
}

/// The only chain the app may send on this round: Base mainnet.
enum WalletChain {
    static let base = 8453
}

/// What can sign. It NEVER decides what is safe to sign: lane `trade` puts the
/// verifier and device authentication in front of it. `send` has one floor of its
/// own: Base only, and only with a `SendPermit` (see `Guard/SendGuard.swift`).
protocol WalletSigner: AnyObject {
    var address: String? { get }
    /// personal_sign over the UTF-8 text. Returns the hex signature.
    func signMessage(_ text: String) async throws -> String
    /// Signs and broadcasts. Returns the transaction hash. Throws `SendRefusal`
    /// for a chain other than Base or without a permit for exactly this `tx`.
    /// `nonce` is the transaction number the caller read from Base and wrote in its
    /// hold marker (security.md M2, 2026-12-01): the transaction carries exactly that
    /// number, so the marker and the transaction can never disagree.
    func send(_ tx: EvmTx, permit: SendPermit?, nonce: Int?) async throws -> String
}

extension WalletSigner {
    /// Without a number. The real signer refuses this (`SendRefusal.noNonce`).
    func send(_ tx: EvmTx, permit: SendPermit?) async throws -> String {
        try await send(tx, permit: permit, nonce: nil)
    }

    /// The contract's spelling. Without a permit it always refuses.
    func send(_ tx: EvmTx) async throws -> String {
        try await send(tx, permit: nil, nonce: nil)
    }
}

/// Why `send` refused before anything left the phone.
enum SendRefusal: Error, Equatable {
    /// Only Base (8453) this round.
    case wrongChain(Int)
    /// No permit, or a permit issued for a different transaction.
    case noPermit
    /// Not signed in.
    case noAccount
    /// fix-ios #6: this permit was already used by a send.
    case permitUsed
    /// fix-ios #6: this permit is older than `SendPermit.lifetime`.
    case permitExpired
    /// security.md M2: the caller named no transaction number. The signer never picks one.
    case noNonce
}

/// The floor every signer applies before it signs anything for a send.
enum SendFloor {
    static func check(_ tx: EvmTx, permit: SendPermit?,
                      uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) throws {
        guard tx.chainId == WalletChain.base else { throw SendRefusal.wrongChain(tx.chainId) }
        guard let permit, permit.tx == tx else { throw SendRefusal.noPermit }
        let age = uptime - permit.issuedUptime
        guard age >= 0, age <= SendPermit.lifetime else { throw SendRefusal.permitExpired }
        // Consumed here, before anything is signed: a send that then fails used it up too.
        guard PermitLedger.consume(permit.id) else { throw SendRefusal.permitUsed }
    }
}

/// For tests and screenshots only. Signs nothing real: the "signature" is a
/// fixed-shape hex string derived from the text, and `send` applies the same floor
/// as the real signer and then records the transaction instead of sending it.
final class MockSigner: WalletSigner {
    var address: String?
    private(set) var signedMessages: [String] = []
    private(set) var sent: [EvmTx] = []
    /// The number each sent transaction was told to carry, in order.
    private(set) var sentNonces: [Int?] = []
    /// Set to make `signMessage` throw, for error paths.
    var signError: Error?

    init(address: String? = "0x8f3a41c07d2be95a66f01c2d94e7b35a0c1d2e4f") {
        self.address = address
    }

    func signMessage(_ text: String) async throws -> String {
        if let signError { throw signError }
        signedMessages.append(text)
        return MockSigner.signature(for: text)
    }

    func send(_ tx: EvmTx, permit: SendPermit?, nonce: Int?) async throws -> String {
        try SendFloor.check(tx, permit: permit)
        guard address != nil else { throw SendRefusal.noAccount }
        sent.append(tx)
        sentNonces.append(nonce)
        return "0x" + String(repeating: "ab", count: 32)
    }

    /// 65 bytes of hex, the same for the same text.
    static func signature(for text: String) -> String {
        let seed = text.utf8.reduce(UInt8(7)) { $0 &+ $1 }
        return "0x" + String(repeating: String(format: "%02x", seed), count: 65)
    }
}

// MARK: - Problems

/// Every wallet failure, as one plain sentence for a person plus the raw SDK text
/// for a details disclosure. The allow-list, attestation and MFA cases each have
/// their own kind, so a screenshot tells them apart.
struct WalletProblem: Error, Equatable {
    enum Kind: String, Equatable {
        /// The wallet switch is off (decision 2).
        case switchedOff
        /// The SDK did not start.
        case sdkStart
        /// Privy does not list this app (bundle ID / URL scheme) for the app client.
        case notAllowed
        /// App Attest / attestation refused.
        case attestation
        /// The project asks for a second factor and SDK 0.1.1 has no public way to give it.
        case mfaNeeded
        case invalidEmail
        case badCode
        case cancelled
        case offline
        case rateLimited
        /// The wallet session ended.
        case signedOut
        /// Linking: the method is already on this wallet.
        case alreadyLinked
        /// Linking: that sign-in already owns another wallet.
        case accountExists
        /// Connecting to Pantessa (wire B).
        case connectExpired
        case tooManyDevices
        case connectRefused
        case addressMismatch
        /// fix-ios #3: a sign-in opened a different wallet from this iPhone's connected one.
        case differentWallet
        /// fix-ios #5/#7: Face ID or the passcode did not confirm (or the phone has none).
        case notConfirmed
        case server
        /// Anything else the SDK said.
        case sdk
    }

    let kind: Kind
    /// The SDK's or the site's own words. Shown small, under "Details".
    let detail: String

    init(_ kind: Kind, detail: String = "") {
        self.kind = kind
        self.detail = detail
    }

    var sentence: String {
        switch kind {
        case .switchedOff: return "The wallet is switched off in this version of the app."
        case .sdkStart: return "The wallet could not start. Try again later."
        case .notAllowed: return "This version of the app has not been allowed to use the wallet yet."
        case .attestation: return "The wallet could not confirm this is the real Pantessa app, so it did not start."
        case .mfaNeeded: return "Signing needs a second step this version of the app cannot do yet."
        case .invalidEmail: return "That does not look like an email address."
        case .badCode: return "That code did not work. Codes last a few minutes. Ask for a new one."
        case .cancelled: return "Sign-in was closed before it finished."
        case .offline: return "No connection. Check your internet, then try again."
        case .rateLimited: return "Too many tries. Wait a few minutes, then try again."
        case .signedOut: return "Your wallet sign-in ended. Sign in again."
        case .alreadyLinked: return "That sign-in is already on this wallet."
        case .accountExists: return "That account already has its own Pantessa wallet. Sign in with it to use that one."
        case .connectExpired: return "The connection request ran out before it finished. Try again."
        case .tooManyDevices: return "This account already has 10 phones. Remove one at pantessa.com/app/pair."
        case .connectRefused: return "Pantessa did not accept this wallet's signature. Try again."
        case .addressMismatch: return "Pantessa connected a different address than this wallet's. Nothing was saved."
        case .notConfirmed: return "This iPhone could not confirm it is you, so nothing was changed."
        case .differentWallet:
            return "That sign-in opens a different wallet from the one this iPhone is connected to." + (detail.isEmpty ? "" : " " + detail)
        case .server: return "Pantessa is not answering right now. Try again in a moment."
        case .sdk: return "Something went wrong with the wallet. The details are below."
        }
    }
}

/// The SDK's errors in our own words, so the mapping is testable without the SDK.
/// `PrivyWallet.swift` turns each of Privy's errors into one of these (`translate`).
enum WalletSDKError: Error, Equatable {
    case notInitialized(String)
    case notSignedIn(String)
    case accountNotFound(String)
    case inputValidation(String)
    case validation(String)
    case internalError(String)
    /// `mfa(MfaErrorCode, String)`: code is `listenerRequired`, `cancelled` or `superseded`.
    case mfa(code: String, message: String)
    case api(status: Int, type: String, message: String, correlationId: String?)
    case network(String)
    case alreadySignedIn(String)
    case cancelled(String)
    case other(String)

    /// Every field, so an allow-list or attestation refusal can be read on the phone.
    var raw: String {
        switch self {
        case .notInitialized(let m): return "notInitialized: \(m)"
        case .notSignedIn(let m): return "notSignedIn: \(m)"
        case .accountNotFound(let m): return "accountNotFound: \(m)"
        case .inputValidation(let m): return "inputValidation: \(m)"
        case .validation(let m): return "validation: \(m)"
        case .internalError(let m): return "internal: \(m)"
        case .mfa(let code, let m): return "mfa(\(code)): \(m)"
        case let .api(status, type, message, correlation):
            return "api \(status) \(type): \(message)" + (correlation.map { " [correlation \($0)]" } ?? "")
        case .network(let m): return "network: \(m)"
        case .alreadySignedIn(let m): return "alreadySignedIn: \(m)"
        case .cancelled(let m): return "cancelled: \(m)"
        case .other(let m): return m
        }
    }
}

/// What the app was doing when an SDK call failed; it decides the generic sentence.
enum WalletStep {
    case start, sendCode, verifyCode, oauth, loadAccount, sign, link, signOut
}

extension WalletProblem {
    /// One SDK error to one problem. Pure; covered by `WalletProblemMappingTests`.
    static func from(_ error: WalletSDKError, during step: WalletStep) -> WalletProblem {
        let raw = error.raw
        let text = raw.lowercased()
        // Checked first, whatever the case: these three must never look alike.
        if case .mfa = error { return WalletProblem(.mfaNeeded, detail: raw) }
        if text.contains("listenerrequired") || text.contains("mfa") {
            return WalletProblem(.mfaNeeded, detail: raw)
        }
        if text.contains("attest") { return WalletProblem(.attestation, detail: raw) }
        if case .api(let status, _, _, _) = error {
            let allowWords = ["origin", "domain", "allowed", "allowlist", "allow list", "mobile client", "bundle", "redirect", "callback"]
            if (status == 401 || status == 403 || status == 400), allowWords.contains(where: text.contains) {
                return WalletProblem(.notAllowed, detail: raw)
            }
            if status == 429 { return WalletProblem(.rateLimited, detail: raw) }
            if text.contains("method_already_linked") || text.contains("already linked") {
                return WalletProblem(.alreadyLinked, detail: raw)
            }
            if text.contains("account_exists") || text.contains("account exists") || text.contains("already exists") {
                return WalletProblem(.accountExists, detail: raw)
            }
            if step == .verifyCode, (400..<500).contains(status) { return WalletProblem(.badCode, detail: raw) }
            if status >= 500 { return WalletProblem(.server, detail: raw) }
        }
        switch error {
        case .network: return WalletProblem(.offline, detail: raw)
        case .notSignedIn: return WalletProblem(.signedOut, detail: raw)
        case .cancelled: return WalletProblem(.cancelled, detail: raw)
        case .inputValidation where step == .sendCode: return WalletProblem(.invalidEmail, detail: raw)
        case .inputValidation where step == .verifyCode, .validation where step == .verifyCode:
            return WalletProblem(.badCode, detail: raw)
        case .notInitialized where step == .start: return WalletProblem(.sdkStart, detail: raw)
        default: break
        }
        return WalletProblem(step == .start ? .sdkStart : .sdk, detail: raw)
    }
}

// MARK: - Small pure helpers

/// An amount of wei as the hex quantity a transaction carries. The site and the send
/// screen write it in decimal digits ("1000000000000000") or in hex ("0x38d7ea4c68000");
/// either can be larger than an `Int` holds.
enum WalletQuantity {
    static func hex(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("0x") || trimmed.hasPrefix("0X") {
            let digits = trimmed.dropFirst(2)
            guard !digits.isEmpty, digits.count <= 64, digits.allSatisfy(\.isHexDigit) else { return nil }
            let significant = digits.drop { $0 == "0" }
            return "0x" + (significant.isEmpty ? "0" : significant.lowercased())
        }
        // 78 digits is the longest a 256-bit number gets.
        guard !trimmed.isEmpty, trimmed.count <= 78, trimmed.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        var number = trimmed.compactMap(\.wholeNumberValue)
        var out: [Character] = []
        let symbols = Array("0123456789abcdef")
        // Long division of the decimal digits by 16; each remainder is the next hex digit.
        while !(number.count == 1 && number[0] == 0) {
            var remainder = 0
            var quotient: [Int] = []
            for digit in number {
                let current = remainder * 10 + digit
                let q = current / 16
                remainder = current % 16
                if !quotient.isEmpty || q != 0 { quotient.append(q) }
            }
            out.append(symbols[remainder])
            number = quotient.isEmpty ? [0] : quotient
        }
        return "0x" + (out.isEmpty ? "0" : String(out.reversed()))
    }
}

enum WalletText {
    /// The only text the diagnostics screen ever signs.
    static let testMessage = "Pantessa wallet check: this signature moves nothing."

    static func looksLikeEmail(_ s: String) -> Bool {
        let parts = s.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !s.contains(" ") else { return false }
        let domain = parts[1]
        return domain.contains(".") && !domain.hasPrefix(".") && !domain.hasSuffix(".")
    }

    /// "0x1234…abcd  (65 bytes)": never the whole signature on screen.
    static func ends(of signature: String) -> String {
        let hex = signature.hasPrefix("0x") ? String(signature.dropFirst(2)) : signature
        guard hex.count > 12 else { return "(short: \(hex.count) hex chars)" }
        return "0x\(hex.prefix(6))…\(hex.suffix(6))  (\(hex.count / 2) bytes)"
    }
}
