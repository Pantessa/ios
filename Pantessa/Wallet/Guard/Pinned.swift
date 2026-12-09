import Foundation

// Lane trade (squad app-transact, 2026-11-30): the addresses the app trusts on Base,
// compiled in. The server's `expect` object is checked AGAINST this list; the app
// never trusts an address because the server sent it.
//
// Sources (all three agree, lowercased):
//   GET /api/swap/allowlist (squad server.md, recorded 2026-11-30 17:40 WET)
//   website lib/uniswap-venue.ts:49   UNI_SWAP_ROUTER_02 = 0x2626664c…e481 (router AND v3 approval spender)
//   website lib/fees.ts:24            TREASURY_ADDRESS default 0x9Cc0B7A0…892A
//   website lib/chains.ts:137,140,141 USDC 0x833589fC…2913 (6), WETH/ETH 0x4200…0006 (18)

enum PinnedBase {
    static let chainId = 8453
    /// Uniswap SwapRouter02 on Base. On v3 the approval spender IS the router.
    static let router = "0x2626664c2603336e57b271c5c0b26f421741e481"
    static let spender = router
    /// Pantessa's fee treasury.
    static let treasury = "0x9cc0b7a0ddb091e17647d689206e730131e9892a"
    static let weth = "0x4200000000000000000000000000000000000006"
    static let usdc = "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913"
    /// Uniswap's ADDRESS_THIS sentinel: the swap's output lands on the router,
    /// then the payout call sends it on (website lib/uniswap-venue.ts:197).
    static let addressThis = "0x0000000000000000000000000000000000000002"

    struct Token: Equatable, Sendable {
        let symbol: String
        let address: String
        let decimals: Int
        /// Native ETH: the pool token is WETH, the wallet pays/receives ETH.
        let isNative: Bool
    }

    /// The tokens the app's trade sheet may sell or buy. Deliberately short.
    static let tokens: [String: Token] = [
        "ETH": Token(symbol: "ETH", address: weth, decimals: 18, isNative: true),
        "USDC": Token(symbol: "USDC", address: usdc, decimals: 6, isNative: false),
    ]

    static func token(_ symbol: String) -> Token? { tokens[symbol.uppercased()] }

    // Apps slice 2 (2026-12-08): the tokens the TRADE sheet may swap, a list of its own.
    // `tokens` above stays the SEND list (ETH and USDC): a token added here is never
    // sendable because of it. Every address and every count of decimals is compiled in
    // from the site's static list, read 2026-12-08:
    //   GET https://www.pantessa.com/api/swap/allowlist (chains.8453.tokens)
    //   website lib/chains.ts, Base `tokens`
    // The site lists cbETH as well. It is left out on purpose: the guard has no price of
    // its own for it (`/api/quotes` answers ETH and lists CBETH as missing), and the app
    // does not sign a swap whose price it cannot check itself.
    static let usdbc = "0xd9aaec86b65d86f6a7b5b1b0c42ffa531710b6ca"
    static let dai = "0x50c5725949a6f0c72e6c4a641f24049a917db0cb"

    /// The keys are the symbols as the server writes them in a quote: capitals.
    static let swapTokens: [String: Token] = [
        "ETH": Token(symbol: "ETH", address: weth, decimals: 18, isNative: true),
        "WETH": Token(symbol: "WETH", address: weth, decimals: 18, isNative: false),
        "USDC": Token(symbol: "USDC", address: usdc, decimals: 6, isNative: false),
        "USDBC": Token(symbol: "USDBC", address: usdbc, decimals: 6, isNative: false),
        "DAI": Token(symbol: "DAI", address: dai, decimals: 18, isNative: false),
    ]
    /// The order a picker lists them in.
    static let swapOrder = ["ETH", "USDC", "DAI", "USDBC", "WETH"]

    static func swapToken(_ symbol: String) -> Token? { swapTokens[symbol.uppercased()] }

    /// Tokens the guard counts as one dollar each. An assumption, said on the review
    /// screen: if one of them leaves its dollar by more than the guard's 2%, an honest
    /// price is refused too (the guard fails closed), never signed.
    static let dollarTokens: Set<String> = ["USDC", "USDBC", "DAI"]
    static func isDollar(_ token: Token) -> Bool { dollarTokens.contains(token.symbol) }

    /// A token as people write it: "USDbC", not the wire's "USDBC".
    static func label(_ symbol: String) -> String {
        let upper = symbol.uppercased()
        if upper == "CBBTC" { return "cbBTC" }
        return upper == "USDBC" ? "USDbC" : upper
    }

    // The asset page's trade, slice 2 (2026-12-08): bitcoin on Base. A chart's own sheet
    // may trade the token that IS that market on Base, against USDC and nothing else.
    // These tokens are in no picker and Ask does not read them (`swapTokens` is that list).
    //
    // cbBTC is Coinbase's wrapped bitcoin. The site has no static entry for it on Base (its
    // `lib/chains.ts` lists none; it resolves the symbol through Uniswap's token list), so
    // the address and the 8 decimals are compiled in from two public lists that agree,
    // read 2026-12-08:
    //   https://tokens.uniswap.org                      chainId 8453, "cbBTC", 8 decimals
    //   https://tokens.coingecko.com/base/all.json      "CBBTC", 8 decimals
    // and from the site's own builder, which answered this address for the symbol CBBTC
    // (`buildAppSwap`, main at d8a66bba, `expect.buyTokenAddress`). The app sends the
    // symbol "CBBTC", never "BTC": on Base's open token lists "BTC" is somebody else's token.
    static let cbbtc = "0xcbb7c0000ab88b473b1f5afd9ef808440eed33bf"

    static let marketTokens: [String: Token] = [
        "CBBTC": Token(symbol: "CBBTC", address: cbbtc, decimals: 8, isNative: false),
    ]

    /// Any token the trade sheet may hold: the swap list, then the market tokens.
    static func tradeToken(_ symbol: String) -> Token? {
        swapToken(symbol) ?? marketTokens[symbol.uppercased()]
    }

    static func isMarketToken(_ token: Token) -> Bool { marketTokens[token.symbol] == token }

    /// The token a chart's sheet trades for its market: ETH itself, cbBTC for BTC.
    static func chartToken(_ market: String) -> String? {
        switch market.uppercased() {
        case "ETH": return "ETH"
        case "BTC": return "CBBTC"
        default: return nil
        }
    }

    /// The market whose price the app checks a token against: ETH's for ETH and WETH, BTC's
    /// for cbBTC (one cbBTC counted as one bitcoin: if it leaves that by more than the
    /// guard's 2%, an honest price is refused too). Nil for a dollar token, which is a dollar.
    static func market(of token: Token) -> String? {
        if isDollar(token) { return nil }
        if token.address == weth { return "ETH" }
        if token.address == cbbtc { return "BTC" }
        return nil
    }

    /// True when the trade sheet may trade one for the other: two of the swap list
    /// (`swappable`), or a market token against USDC.
    static func tradable(_ a: String, _ b: String) -> Bool {
        if swappable(a, b) { return true }
        guard let a = tradeToken(a), let b = tradeToken(b) else { return false }
        return (isMarketToken(a) && b.symbol == "USDC") || (isMarketToken(b) && a.symbol == "USDC")
    }

    /// The most decimal places an amount of a token is written with on the sheet: all
    /// eight of cbBTC's (a dollar of it is two hundred-thousandths), six for the rest.
    static func places(_ token: Token) -> Int { isMarketToken(token) ? min(token.decimals, 8) : 6 }

    /// True when the app may swap one for the other: both listed, and not the same
    /// contract (ETH and WETH are one token to the pool; wrapping is not a swap).
    static func swappable(_ a: String, _ b: String) -> Bool {
        guard let a = swapToken(a), let b = swapToken(b) else { return false }
        return a.address != b.address
    }

    /// Uniswap v3 pool fee tiers the server scans (website lib/uniswap-venue.ts:52 `FEE_TIERS`).
    /// Any other `exactInputSingle` fee is refused (fix-ios #10).
    static let poolFees: Set<String> = ["100", "500", "3000", "10000"]

    /// Fee tiers the server may charge (website lib/fees.ts: 20 normal, 50 on a link).
    static let feeBps: Set<Int> = [20, 50]

    /// The only SwapRouter02 entry the server emits: multicall(uint256 deadline, bytes[] data).
    static let multicallSelector = "5ae401dc"
    /// Inner calls the server emits without a creator share (website lib/uniswap-venue.ts:245–246).
    static let exactInputSingle = "04e45aaf"
    static let sweepTokenWithFee = "e0e189a0"
    static let unwrapWETH9WithFee = "9b2c0a37"
    /// Inner calls that only appear with a creator share (pull, sweepToken). Refused this round.
    static let creatorSelectors: Set<String> = ["f2d5d56b", "df2ab5bb"]
    /// ERC-20 approve(address,uint256).
    static let approveSelector = "095ea7b3"
}

/// fix-ios #2: what the guard reads is what is signed. Every number and hex string
/// the guard parses must be plain ASCII, checked scalar by scalar here: no Unicode
/// digits, fullwidth forms, spaces, signs or separators. (`Character.isNumber`,
/// `isHexDigit`, `Int(_:)` and `Decimal(string:)` are not relied on for this.)
enum StrictASCII {
    static func isDigit(_ u: Unicode.Scalar) -> Bool { (48...57).contains(u.value) }
    static func isHex(_ u: Unicode.Scalar) -> Bool {
        isDigit(u) || (97...102).contains(u.value) || (65...70).contains(u.value)
    }

    /// ASCII `0x`/`0X` then ASCII hex → the hex digits lowercased, without the prefix.
    static func hexBody(_ text: String?) -> String? {
        guard let text else { return nil }
        let u = Array(text.unicodeScalars)
        guard u.count >= 2, u[0] == "0", u[1] == "x" || u[1] == "X" else { return nil }
        let body = u.dropFirst(2)
        guard body.allSatisfy(isHex) else { return nil }
        var out = String.UnicodeScalarView()
        for c in body { out.append((65...70).contains(c.value) ? Unicode.Scalar(c.value + 32)! : c) }
        return String(out)
    }

    /// A 20-byte address → canonical lowercase `0x…`.
    static func address(_ text: String?) -> String? {
        guard let body = hexBody(text), body.unicodeScalars.count == 40 else { return nil }
        return "0x" + body
    }

    /// ASCII decimal digits only, at least one → the same digits, rebuilt from the scalars.
    static func digits(_ text: String?) -> String? {
        guard let text, !text.isEmpty, text.unicodeScalars.allSatisfy(isDigit) else { return nil }
        return String(String.UnicodeScalarView(text.unicodeScalars))
    }

    /// A transaction `value`: absent = 0; canonical decimal (no leading zeros, "0" for zero);
    /// or `0x` + at least one hex digit. Returns the amount and its canonical decimal text.
    static func value(_ text: String?) -> (atoms: Decimal, canonical: String)? {
        guard let text else { return (0, "0") }
        let decimal: String
        if text.unicodeScalars.first == "0", text.unicodeScalars.count >= 2,
           let second = text.unicodeScalars.dropFirst().first, second == "x" || second == "X" {
            guard let body = hexBody(text), !body.isEmpty, let d = EvmRPC.decimal(body) else { return nil }
            decimal = d
        } else {
            guard let d = digits(text), d == "0" || d.unicodeScalars.first != "0" else { return nil }
            decimal = d
        }
        guard let atoms = Atoms.parse(decimal) else { return nil }
        return (atoms, decimal)
    }
}

/// Pure, cheap ABI reading over a hex string. Every read is bounds-checked; a
/// malformed payload reads as nil and the guard refuses it.
struct ABIReader {
    /// Lowercase hex without 0x.
    let hex: String

    init?(_ data: String?) {
        // ASCII `0x` then ASCII hex only (fix-ios #2), stored lowercase.
        guard let bare = StrictASCII.hexBody(data), bare.utf8.count % 2 == 0 else { return nil }
        self.hex = bare
    }

    private init(raw: String) { self.hex = raw }

    var byteCount: Int { hex.count / 2 }
    var selector: String? { hex.count >= 8 ? String(hex.prefix(8)) : nil }
    /// The arguments after the 4-byte selector.
    var args: ABIReader? { hex.count >= 8 ? ABIReader(raw: String(hex.dropFirst(8))) : nil }

    /// 32-byte word starting at byte `offset`.
    func word(at offset: Int) -> String? {
        guard offset >= 0, (offset + 32) * 2 <= hex.count else { return nil }
        let start = hex.index(hex.startIndex, offsetBy: offset * 2)
        return String(hex[start..<hex.index(start, offsetBy: 64)])
    }

    func word(_ index: Int) -> String? { word(at: index * 32) }

    /// An address word: 12 zero bytes then 20 bytes.
    func address(_ index: Int) -> String? {
        guard let w = word(index), w.hasPrefix(String(repeating: "0", count: 24)) else { return nil }
        return "0x" + w.suffix(40)
    }

    /// A uint word as base-10 digits.
    func uint(_ index: Int) -> String? { word(index).flatMap { EvmRPC.decimal($0) } }

    func smallInt(at offset: Int) -> Int? {
        guard let w = word(at: offset), w.prefix(48).allSatisfy({ $0 == "0" }) else { return nil }
        return Int(w.suffix(16), radix: 16)
    }

    /// Bytes [offset, offset+length).
    func slice(at offset: Int, length: Int) -> ABIReader? {
        guard offset >= 0, length >= 0, (offset + length) * 2 <= hex.count else { return nil }
        let start = hex.index(hex.startIndex, offsetBy: offset * 2)
        return ABIReader(raw: String(hex[start..<hex.index(start, offsetBy: length * 2)]))
    }

    /// multicall(uint256 deadline, bytes[] data) arguments → (deadline, inner calls).
    func multicall() -> (deadline: Int, calls: [ABIReader])? {
        // fix-ios #10: canonical ABI layout only (what viem's encoder writes): the array
        // right after the two head words, each call right after the previous one, padded
        // to 32 bytes, and not one byte after the last call.
        guard let deadline = smallInt(at: 0), let arrayOffset = smallInt(at: 32), arrayOffset == 64,
              let count = smallInt(at: arrayOffset), count <= 8 else { return nil }
        let base = arrayOffset + 32
        var calls: [ABIReader] = []
        var next = count * 32
        for i in 0..<count {
            guard let rel = smallInt(at: base + i * 32), rel == next,
                  let length = smallInt(at: base + rel), length <= byteCount,
                  let call = slice(at: base + rel + 32, length: length) else { return nil }
            calls.append(call)
            next = rel + 32 + (length + 31) / 32 * 32
        }
        guard base + next == byteCount else { return nil }
        return (deadline, calls)
    }
}

/// Whole-number token amounts (atoms) as exact decimals. `Decimal` holds 38
/// significant digits exactly; anything longer is refused as "not a real amount".
enum Atoms {
    static func parse(_ digits: String?) -> Decimal? {
        guard let ascii = StrictASCII.digits(digits), ascii.utf8.count <= 38 else { return nil }
        return Decimal(string: ascii, locale: Locale(identifier: "en_US_POSIX"))
    }

    /// "0.001" with 18 decimals → 1000000000000000. Nil when it is not exact in atoms.
    static func fromHuman(_ human: String, decimals: Int) -> Decimal? {
        guard !human.isEmpty, human.unicodeScalars.allSatisfy({ StrictASCII.isDigit($0) || $0 == "." }),
              human.filter({ $0 == "." }).count <= 1 else { return nil }
        let parts = human.split(separator: ".", omittingEmptySubsequences: false)
        let fraction = parts.count == 2 ? String(parts[1]) : ""
        guard fraction.count <= decimals else { return nil }
        let whole = parts[0].isEmpty ? "0" : String(parts[0])
        let digits = (whole + fraction + String(repeating: "0", count: decimals - fraction.count))
            .drop { $0 == "0" }
        return parse(digits.isEmpty ? "0" : String(digits))
    }

    static func floorDiv(_ x: Decimal, by d: Decimal) -> Decimal {
        var q = x / d
        var out = Decimal()
        NSDecimalRound(&out, &q, 0, .down)
        return out
    }

    /// Atoms → a human string, at most `places` decimals, rounded DOWN (never overstates).
    static func human(_ atoms: Decimal, decimals: Int, places: Int = 6) -> String {
        var value = atoms / pow(Decimal(10), decimals)
        var out = Decimal()
        NSDecimalRound(&out, &value, places, .down)
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = places
        f.usesGroupingSeparator = false
        return f.string(from: out as NSDecimalNumber) ?? "\(out)"
    }
}
