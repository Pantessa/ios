import Foundation

// Squad ios-plan (2026-12-15), lane lend. Morpho's share arithmetic, exact.
//
// A position in Morpho is a count of SHARES. What it is worth is
//   shares * (totalSupplyAssets + 1) / (totalSupplyShares + 1e6), rounded down
// (Morpho's `SharesMathLib.toAssetsDown`: virtual shares 1e6, virtual assets 1). The product
// runs past what `Decimal` holds exactly (38 digits), so it is done here on whole numbers
// of any size. Pure.

/// A whole number of any size, zero or more. Only what the share arithmetic needs.
struct MorphoWide: Equatable, Sendable {
    /// Little-endian 32-bit limbs, no leading zero limb. Empty is zero.
    private(set) var limbs: [UInt32]

    static let zero = MorphoWide(limbs: [])

    private init(limbs: [UInt32]) {
        var limbs = limbs
        while limbs.last == 0 { limbs.removeLast() }
        self.limbs = limbs
    }

    init(_ small: UInt64) {
        self.init(limbs: [UInt32(truncatingIfNeeded: small), UInt32(truncatingIfNeeded: small >> 32)])
    }

    /// Plain ASCII hex, no prefix, any length up to 128 digits. Nil for anything else.
    init?(hex: String) {
        let scalars = Array(hex.unicodeScalars)
        guard !scalars.isEmpty, scalars.count <= 128, scalars.allSatisfy(StrictASCII.isHex) else { return nil }
        var limbs: [UInt32] = []
        var end = scalars.count
        while end > 0 {
            let start = max(0, end - 8)
            var limb: UInt32 = 0
            for scalar in scalars[start..<end] { limb = limb << 4 | Self.nibble(scalar) }
            limbs.append(limb)
            end = start
        }
        self.init(limbs: limbs)
    }

    /// A whole amount of atoms. Nil for a fraction or a negative number.
    init?(atoms: Decimal) {
        guard let digits = PlanABI.digits(atoms), let hex = WalletQuantity.hex(digits) else { return nil }
        self.init(hex: String(hex.dropFirst(2)))
    }

    private static func nibble(_ u: Unicode.Scalar) -> UInt32 {
        switch u.value {
        case 48...57: return u.value - 48
        case 97...102: return u.value - 87
        default: return u.value - 55
        }
    }

    var isZero: Bool { limbs.isEmpty }

    /// Lowercase hex, no prefix, no leading zeros ("0" for zero).
    var hex: String {
        guard let top = limbs.last else { return "0" }
        var out = String(top, radix: 16)
        for limb in limbs.dropLast().reversed() {
            let text = String(limb, radix: 16)
            out += String(repeating: "0", count: 8 - text.count) + text
        }
        return out
    }

    /// As atoms, when it fits what the app treats as a real amount (38 digits).
    var atoms: Decimal? { Atoms.parse(EvmRPC.decimal(hex)) }

    /// One 32-byte calldata word. Nil when it does not fit in 256 bits.
    var word: String? {
        let hex = self.hex
        return hex.count <= 64 ? String(repeating: "0", count: 64 - hex.count) + hex : nil
    }

    static func + (a: MorphoWide, b: MorphoWide) -> MorphoWide {
        var out: [UInt32] = []
        var carry: UInt64 = 0
        for i in 0..<max(a.limbs.count, b.limbs.count) {
            let sum = UInt64(i < a.limbs.count ? a.limbs[i] : 0) + UInt64(i < b.limbs.count ? b.limbs[i] : 0) + carry
            out.append(UInt32(truncatingIfNeeded: sum))
            carry = sum >> 32
        }
        if carry > 0 { out.append(UInt32(carry)) }
        return MorphoWide(limbs: out)
    }

    static func * (a: MorphoWide, b: MorphoWide) -> MorphoWide {
        guard !a.isZero, !b.isZero else { return .zero }
        var out = [UInt32](repeating: 0, count: a.limbs.count + b.limbs.count)
        for i in a.limbs.indices {
            var carry: UInt64 = 0
            for j in b.limbs.indices {
                let t = UInt64(a.limbs[i]) * UInt64(b.limbs[j]) + UInt64(out[i + j]) + carry
                out[i + j] = UInt32(truncatingIfNeeded: t)
                carry = t >> 32
            }
            out[i + b.limbs.count] = UInt32(carry)
        }
        return MorphoWide(limbs: out)
    }

    static func < (a: MorphoWide, b: MorphoWide) -> Bool {
        if a.limbs.count != b.limbs.count { return a.limbs.count < b.limbs.count }
        for i in a.limbs.indices.reversed() where a.limbs[i] != b.limbs[i] { return a.limbs[i] < b.limbs[i] }
        return false
    }

    /// `a - b`, or nil when `b` is the larger.
    func minus(_ b: MorphoWide) -> MorphoWide? {
        guard !(self < b) else { return nil }
        var out: [UInt32] = []
        var borrow: Int64 = 0
        for i in limbs.indices {
            var d = Int64(limbs[i]) - Int64(i < b.limbs.count ? b.limbs[i] : 0) - borrow
            borrow = d < 0 ? 1 : 0
            if d < 0 { d += 1 << 32 }
            out.append(UInt32(d))
        }
        return MorphoWide(limbs: out)
    }

    private var bitWidth: Int {
        guard let top = limbs.last else { return 0 }
        return (limbs.count - 1) * 32 + (32 - top.leadingZeroBitCount)
    }

    private func bit(_ index: Int) -> Bool { limbs[index / 32] >> UInt32(index % 32) & 1 == 1 }

    /// Whole-number division, rounded down, with what is left over. Nil when dividing by zero.
    func divided(by d: MorphoWide) -> (quotient: MorphoWide, remainder: MorphoWide)? {
        guard !d.isZero else { return nil }
        var quotient = [UInt32](repeating: 0, count: limbs.count)
        var remainder = MorphoWide.zero
        // Long division, one bit at a time: these numbers are at most a few hundred bits.
        for index in stride(from: bitWidth - 1, through: 0, by: -1) {
            remainder = remainder + remainder
            if bit(index) { remainder = remainder + MorphoWide(1) }
            if let left = remainder.minus(d) {
                remainder = left
                quotient[index / 32] |= 1 << UInt32(index % 32)
            }
        }
        return (MorphoWide(limbs: quotient), remainder)
    }

    /// Hex of any even length into bytes, for hashing. Nil for anything that is not hex.
    static func bytes(hex: String) -> [UInt8]? {
        let scalars = Array(hex.unicodeScalars)
        guard scalars.count % 2 == 0, scalars.allSatisfy(StrictASCII.isHex) else { return nil }
        return stride(from: 0, to: scalars.count, by: 2).map { UInt8(nibble(scalars[$0]) << 4 | nibble(scalars[$0 + 1])) }
    }
}

/// Morpho's `SharesMathLib`, word for word.
enum MorphoShares {
    static let virtualShares = MorphoWide(1_000_000)
    static let virtualAssets = MorphoWide(1)

    /// What `shares` are worth, rounded down: what a withdraw of them pays out.
    static func toAssetsDown(_ shares: MorphoWide, totalAssets: MorphoWide, totalShares: MorphoWide) -> MorphoWide {
        (shares * (totalAssets + virtualAssets)).divided(by: totalShares + virtualShares)?.quotient ?? .zero
    }

    /// The shares it takes to cover `assets`, rounded up: what a withdraw of assets burns.
    static func toSharesUp(_ assets: MorphoWide, totalAssets: MorphoWide, totalShares: MorphoWide) -> MorphoWide {
        guard let split = (assets * (totalShares + virtualShares)).divided(by: totalAssets + virtualAssets) else { return .zero }
        return split.remainder.isZero ? split.quotient : split.quotient + MorphoWide(1)
    }
}

/// What the chain says about one wallet in one market, as the singleton answers it.
struct MorphoState: Equatable, Sendable {
    /// `position(id, wallet).supplyShares`
    var supplyShares: MorphoWide
    /// `market(id)`: the six words, in order.
    var totalSupplyAssets: MorphoWide
    var totalSupplyShares: MorphoWide
    var totalBorrowAssets: MorphoWide
    var totalBorrowShares: MorphoWide
    var lastUpdate: MorphoWide
    var fee: MorphoWide

    /// What the position is worth now, rounded down. Interest since the market's last
    /// update is not counted, so this never overstates.
    var supplied: MorphoWide {
        MorphoShares.toAssetsDown(supplyShares, totalAssets: totalSupplyAssets, totalShares: totalSupplyShares)
    }

    /// What the market can pay out now: what is supplied minus what is lent out.
    var liquidity: MorphoWide { totalSupplyAssets.minus(totalBorrowAssets) ?? .zero }

    /// `position(bytes32,address)` answers three words; `market(bytes32)` answers six,
    /// each a uint128. Anything else is not read.
    init?(position: String, market: String) {
        guard let position = ABIReader(position), position.byteCount == 96,
              let market = ABIReader(market), market.byteCount == 192,
              let shares = position.word(0).flatMap({ MorphoWide(hex: $0) })
        else { return nil }
        var totals: [MorphoWide] = []
        for index in 0..<6 {
            guard let word = market.word(index), word.hasPrefix(String(repeating: "0", count: 32)),
                  let value = MorphoWide(hex: word) else { return nil }
            totals.append(value)
        }
        self.init(supplyShares: shares, totals: totals)
    }

    init(supplyShares: MorphoWide, totals: [MorphoWide]) {
        precondition(totals.count == 6)
        self.supplyShares = supplyShares
        totalSupplyAssets = totals[0]
        totalSupplyShares = totals[1]
        totalBorrowAssets = totals[2]
        totalBorrowShares = totals[3]
        lastUpdate = totals[4]
        fee = totals[5]
    }

    /// The six market words as the rate model takes them.
    var marketWords: [String?] {
        [totalSupplyAssets, totalSupplyShares, totalBorrowAssets, totalBorrowShares, lastUpdate, fee].map(\.word)
    }
}
