import Foundation

// Squad ios-plan (2026-12-15), foundation. FROZEN: only the coordinator edits this file.
//
// Writing calldata, for recipes. Reading it back is `ABIReader` (`Wallet/Guard/Pinned.swift`),
// the same reader the trade guard uses. Pure.

enum PlanABI {
    /// A whole, non-negative amount as plain ASCII digits. Nil for a fraction, a negative
    /// number or anything longer than `Atoms` reads back.
    static func digits(_ atoms: Decimal) -> String? {
        guard atoms >= 0 else { return nil }
        var value = atoms
        var whole = Decimal()
        NSDecimalRound(&whole, &value, 0, .down)
        guard whole == atoms else { return nil }
        var copy = atoms
        let text = NSDecimalString(&copy, Locale(identifier: "en_US_POSIX"))
        guard let digits = StrictASCII.digits(text), Atoms.parse(digits) == atoms else { return nil }
        return digits
    }

    /// An address as one 32-byte word (64 hex, no prefix).
    static func word(address: String) -> String? {
        guard let clean = StrictASCII.address(address) else { return nil }
        return String(repeating: "0", count: 24) + clean.dropFirst(2)
    }

    /// An amount as one 32-byte word.
    static func word(uint atoms: Decimal) -> String? {
        guard let digits = digits(atoms), let hex = WalletQuantity.hex(digits) else { return nil }
        let body = hex.dropFirst(2)
        guard body.count <= 64 else { return nil }
        return String(repeating: "0", count: 64 - body.count) + body
    }

    /// A small number (an offset, a length, zero) as one word.
    static func word(int value: Int) -> String? { value >= 0 ? word(uint: Decimal(value)) : nil }

    /// `0x` + the 4-byte selector + the words. Nil when any piece is missing or misshapen.
    static func calldata(_ selector: String, _ words: [String?]) -> String? {
        guard selector.utf8.count == 8, selector.unicodeScalars.allSatisfy(StrictASCII.isHex) else { return nil }
        var out = "0x" + selector.lowercased()
        for word in words {
            guard let word, word.utf8.count == 64, word.unicodeScalars.allSatisfy(StrictASCII.isHex) else { return nil }
            out += word.lowercased()
        }
        return out
    }
}

/// An exact ERC-20 approval: `approve(spender, amount)`, sent to the token, with no ETH.
/// A recipe builds its approval with `build` and reads any approval with `read`; which
/// token and which spender are allowed is the recipe's own check, against its own pins.
enum PlanApprove {
    static let selector = "095ea7b3"
    /// 2^256 - 1 and anything near it is "unlimited": never built, never read as exact.
    static let most: Decimal = Decimal(sign: .plus, exponent: 30, significand: 1)

    static func build(token: String, spender: String, atoms: Decimal, chainId: Int = WalletChain.base) -> EvmTx? {
        guard let token = StrictASCII.address(token), atoms > 0, atoms < most,
              let data = PlanABI.calldata(selector, [PlanABI.word(address: spender), PlanABI.word(uint: atoms)])
        else { return nil }
        return EvmTx(to: token, data: data, value: "0", chainId: chainId)
    }

    /// The token, the spender and the amount of an approval, or nil when the transaction is
    /// anything else: other bytes after the two words, any ETH attached, an amount too
    /// large to be a real one.
    static func read(_ tx: EvmTx) -> (token: String, spender: String, atoms: Decimal)? {
        guard let token = StrictASCII.address(tx.to), let value = StrictASCII.value(tx.value), value.atoms == 0,
              let reader = ABIReader(tx.data), reader.selector == selector, let args = reader.args,
              args.byteCount == 64, let spender = args.address(0),
              let atoms = Atoms.parse(args.uint(1)), atoms > 0, atoms < most
        else { return nil }
        return (token, spender, atoms)
    }
}
