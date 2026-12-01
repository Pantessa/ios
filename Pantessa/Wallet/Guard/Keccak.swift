import Foundation

// Wallet tab (2026-12-01): Keccak-256, for ONE job: reading the checksum a
// mixed-case Ethereum address carries (EIP-55), so a mistyped address is refused
// before a send. It is never used to sign, to derive a key or to build calldata.
// CryptoKit has SHA-3 but not Keccak (the padding byte differs), so it is here.
// `KeccakTests` pins it against the published vectors.

enum Keccak256 {
    private static let roundConstants: [UInt64] = [
        0x0000_0000_0000_0001, 0x0000_0000_0000_8082, 0x8000_0000_0000_808a, 0x8000_0000_8000_8000,
        0x0000_0000_0000_808b, 0x0000_0000_8000_0001, 0x8000_0000_8000_8081, 0x8000_0000_0000_8009,
        0x0000_0000_0000_008a, 0x0000_0000_0000_0088, 0x0000_0000_8000_8009, 0x0000_0000_8000_000a,
        0x0000_0000_8000_808b, 0x8000_0000_0000_008b, 0x8000_0000_0000_8089, 0x8000_0000_0000_8003,
        0x8000_0000_0000_8002, 0x8000_0000_0000_0080, 0x0000_0000_0000_800a, 0x8000_0000_8000_000a,
        0x8000_0000_8000_8081, 0x8000_0000_0000_8080, 0x0000_0000_8000_0001, 0x8000_0000_8000_8008,
    ]
    private static let rotations = [1, 3, 6, 10, 15, 21, 28, 36, 45, 55, 2, 14, 27, 41, 56, 8, 25, 43, 62, 18, 39, 61, 20, 44]
    private static let lanes = [10, 7, 11, 17, 18, 3, 5, 16, 8, 21, 24, 4, 15, 23, 19, 13, 12, 2, 20, 14, 22, 9, 6, 1]
    /// 1088 bits: the rate of Keccak-256.
    private static let rate = 136

    /// The 32-byte digest.
    static func hash(_ input: [UInt8]) -> [UInt8] {
        var state = [UInt64](repeating: 0, count: 25)
        // Keccak's own padding (0x01 … 0x80), not SHA-3's (0x06 … 0x80).
        var message = input
        message.append(0x01)
        while message.count % rate != 0 { message.append(0) }
        message[message.count - 1] |= 0x80
        for block in stride(from: 0, to: message.count, by: rate) {
            for lane in 0..<(rate / 8) {
                var word: UInt64 = 0
                for byte in 0..<8 { word |= UInt64(message[block + lane * 8 + byte]) << UInt64(8 * byte) }
                state[lane] ^= word
            }
            permute(&state)
        }
        var out: [UInt8] = []
        out.reserveCapacity(32)
        for lane in 0..<4 {
            for byte in 0..<8 { out.append(UInt8(truncatingIfNeeded: state[lane] >> UInt64(8 * byte))) }
        }
        return out
    }

    /// Lowercase hex of the digest.
    static func hex(_ input: [UInt8]) -> String {
        hash(input).map { byte in
            let text = String(byte, radix: 16)
            return text.count == 1 ? "0" + text : text
        }.joined()
    }

    private static func rotl(_ x: UInt64, _ n: Int) -> UInt64 { (x << UInt64(n)) | (x >> UInt64(64 - n)) }

    private static func permute(_ a: inout [UInt64]) {
        var c = [UInt64](repeating: 0, count: 5)
        for round in 0..<24 {
            // Theta
            for i in 0..<5 { c[i] = a[i] ^ a[i + 5] ^ a[i + 10] ^ a[i + 15] ^ a[i + 20] }
            for i in 0..<5 {
                let t = c[(i + 4) % 5] ^ rotl(c[(i + 1) % 5], 1)
                for j in stride(from: 0, to: 25, by: 5) { a[j + i] ^= t }
            }
            // Rho and pi
            var t = a[1]
            for i in 0..<24 {
                let j = lanes[i]
                let kept = a[j]
                a[j] = rotl(t, rotations[i])
                t = kept
            }
            // Chi
            for j in stride(from: 0, to: 25, by: 5) {
                for i in 0..<5 { c[i] = a[j + i] }
                for i in 0..<5 { a[j + i] ^= ~c[(i + 1) % 5] & c[(i + 2) % 5] }
            }
            // Iota
            a[0] ^= roundConstants[round]
        }
    }
}

/// EIP-55: an address whose letters' case is its own checksum.
enum EIP55 {
    /// `0x` + 40 lowercase hex → the same address with checksum capitals. Nil for anything else.
    static func checksummed(_ lowercase: String) -> String? {
        guard let canonical = StrictASCII.address(lowercase) else { return nil }
        let body = Array(canonical.dropFirst(2).unicodeScalars)
        let digest = Array(Keccak256.hex(body.map { UInt8($0.value) }).unicodeScalars)
        var out = String.UnicodeScalarView()
        for (index, scalar) in body.enumerated() {
            // A letter is a capital when the digest's hex digit at the same place is 8 or more.
            let isLetter = (97...102).contains(scalar.value)
            let high = digest[index].value >= 56 || (97...102).contains(digest[index].value)
            out.append(isLetter && high ? Unicode.Scalar(scalar.value - 32)! : scalar)
        }
        return "0x" + String(out)
    }

    /// True when `text` is all one case (no checksum to read) or its capitals are right.
    static func accepts(_ text: String) -> Bool {
        guard let canonical = StrictASCII.address(text) else { return false }
        let body = String(text.unicodeScalars.dropFirst(2).map(Character.init))
        if body == body.lowercased() || body == body.uppercased() { return true }
        return checksummed(canonical).map { $0.dropFirst(2) == Substring(body) } ?? false
    }
}
