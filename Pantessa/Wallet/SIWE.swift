import Foundation

// Lane wallet-core (2026-11-30): the EIP-4361 message for wire B
// (`POST /api/app/siwe/token`). Pure; the exact text is pinned by `SIWEMessageTests`.

enum SIWEMessage {
    /// Exactly the statement wire B names. The server rejects any other.
    static let statement = "Connect this iPhone to Pantessa. This lets the app read your account. It cannot trade or move money on its own."

    /// `domain` is the API base's host (with a non-default port), `uri` its origin.
    static func build(address: String, nonce: String, base: URL, issuedAt: Date, chainId: Int = WalletChain.base) -> String {
        let domain = Self.domain(of: base)
        let uri = Self.origin(of: base)
        return """
        \(domain) wants you to sign in with your Ethereum account:
        \(address)

        \(statement)

        URI: \(uri)
        Version: 1
        Chain ID: \(chainId)
        Nonce: \(nonce)
        Issued At: \(iso8601(issuedAt))
        """
    }

    /// fix-ios #10: EIP-4361 nonces are at least 8 alphanumeric characters. ASCII only, so
    /// nothing the site sends can add a line to the signed message.
    static func isValidNonce(_ nonce: String) -> Bool {
        nonce.unicodeScalars.count >= 8 && nonce.unicodeScalars.count <= 128 && nonce.unicodeScalars.allSatisfy {
            StrictASCII.isDigit($0) || (65...90).contains($0.value) || (97...122).contains($0.value)
        }
    }

    static func domain(of base: URL) -> String {
        let host = base.host ?? ""
        if let port = base.port { return "\(host):\(port)" }
        return host
    }

    static func origin(of base: URL) -> String {
        "\(base.scheme ?? "https")://\(domain(of: base))"
    }

    /// `2026-11-30T17:30:00.000Z`, the shape JavaScript's `toISOString()` gives.
    static func iso8601(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        f.timeZone = TimeZone(identifier: "UTC")
        return f.string(from: date)
    }
}
