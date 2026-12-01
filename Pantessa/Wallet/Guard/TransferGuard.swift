import Foundation

// Wallet tab (2026-12-01): the verifier for a plain send. Pure, no network.
//
// A swap's transaction comes from the site and the app re-reads it (`TradeGuard`).
// A send needs no server: the app BUILDS the transaction itself from three things
// the person chose (token, amount, recipient), then reads its own bytes back with
// the same reader the trade guard uses and refuses if they say anything else.
// Only ETH and USDC on Base, the two tokens `PinnedBase` lists.

/// What the person asked for, exactly as typed or scanned.
struct TransferIntent: Equatable, Sendable {
    /// "ETH" or "USDC".
    let token: String
    /// A plain decimal in the token's own units: "5", "0.004".
    let amountHuman: String
    /// The recipient: `0x` + 40 hex.
    let to: String
    /// The wallet that will sign.
    let from: String
}

/// What the wallet holds on Base right now, in the smallest units.
struct TransferBalances: Equatable, Sendable {
    /// Of the token being sent.
    let token: Decimal
    /// ETH, which pays the network fee. The same number as `token` when ETH is sent.
    let eth: Decimal
}

/// Why a send was refused before anything was signed. Each has its own plain sentence.
enum TransferRefusal: Error, Hashable, Sendable {
    case unsupportedToken
    case otherWallet
    case amountUnreadable
    case amountTooPrecise(symbol: String, decimals: Int)
    case amountZero
    case recipientUnreadable
    case recipientChecksum
    case recipientIsYou
    /// A contract or a burn address the app knows: money sent there is lost.
    case recipientNotAWallet(String)
    /// A scanned code for a chain other than Base.
    case otherNetwork
    /// A scanned code that asks for more than "pay this address".
    case codeUnreadable
    case moreThanBalance(symbol: String)
    /// Sending ETH: a little has to stay to pay the fee.
    case keepTheFee
    /// Sending a token with no ETH at all to pay the fee.
    case noFee
    /// The transaction the app built did not read back as what was asked.
    case selfCheck

    var sentence: String {
        switch self {
        case .unsupportedToken: return "The app can only send ETH and USDC on Base for now."
        case .otherWallet: return "This send was made for a different wallet than the one signing."
        case .amountUnreadable: return "Enter the amount as a plain number, like 5 or 0.25."
        case .amountTooPrecise(let symbol, let decimals): return "\(symbol) has \(decimals) decimal places. Use fewer."
        case .amountZero: return "The amount must be more than zero."
        case .recipientUnreadable: return "That is not a wallet address. It starts with 0x and has 40 more characters."
        case .recipientChecksum: return "A letter in that address is off. Copy it again from where it came from."
        case .recipientIsYou: return "That is your own wallet. There is nothing to send."
        case .recipientNotAWallet(let name): return "That address is \(name), not a wallet. Money sent there is lost."
        case .otherNetwork: return "That code is for another network. The app sends on Base only."
        case .codeUnreadable: return "That code asks for something the app cannot read. Paste the address instead."
        case .moreThanBalance(let symbol): return "That is more than the \(symbol) in your wallet."
        case .keepTheFee: return "Leave a little ETH in your wallet to pay the network fee."
        case .noFee: return "Your wallet has no ETH on Base to pay the network fee. Add a little ETH first."
        case .selfCheck: return "The app built a send that did not read back as what you asked, so it will not sign it."
        }
    }
}

/// What the app read back out of the transaction it built.
struct TransferReading: Equatable, Sendable {
    let tx: EvmTx
    let token: PinnedBase.Token
    let atoms: Decimal
    /// The amount as it will be sent: no leading zeros, no trailing zeros.
    let amountHuman: String
    /// The recipient with its checksum capitals.
    let recipient: String

    var amountLine: String { "\(amountHuman) \(token.symbol)" }
    /// "Send 5 USDC to 0x1a2b…9f0e"
    var line: String { "Send \(amountLine) to \(WalletAddress.short(recipient))" }
}

struct TransferGuard {
    /// ERC-20 `transfer(address,uint256)`.
    static let transferSelector = "a9059cbb"
    /// ETH held back on an ETH send so the fee can be paid: 0.00001 ETH. A plain send on
    /// Base costs far less; this is a floor, not an estimate. Tune it if Base fees change.
    static let feeReserveWei: Decimal = 10_000_000_000_000

    /// Addresses on Base that are never a person's wallet. Lowercase.
    static let notWallets: [String: String] = [
        "0x0000000000000000000000000000000000000000": "the zero address",
        "0x000000000000000000000000000000000000dead": "a burn address",
        PinnedBase.addressThis: "a placeholder address",
        PinnedBase.usdc: "the USDC token contract",
        PinnedBase.weth: "the WETH token contract",
        PinnedBase.router: "the Uniswap router",
    ]

    /// The signer's own address.
    let wallet: String

    // MARK: Verify

    /// Checks the intent, builds the one transaction it means, reads that transaction
    /// back, and returns what was read. Throws `TransferRefusal`.
    func verify(_ intent: TransferIntent, balances: TransferBalances) throws -> TransferReading {
        guard let token = PinnedBase.token(intent.token) else { throw TransferRefusal.unsupportedToken }
        guard let from = StrictASCII.address(intent.from), let mine = StrictASCII.address(wallet), from == mine else {
            throw TransferRefusal.otherWallet
        }
        let digits = try Self.atomDigits(intent.amountHuman, token: token)
        guard let atoms = Atoms.parse(digits), atoms > 0 else { throw TransferRefusal.amountZero }
        let recipient = try Self.recipient(intent.to)
        guard recipient != mine else { throw TransferRefusal.recipientIsYou }
        if let name = Self.notWallets[recipient] { throw TransferRefusal.recipientNotAWallet(name) }

        guard atoms <= balances.token else { throw TransferRefusal.moreThanBalance(symbol: token.symbol) }
        if token.isNative {
            guard atoms + Self.feeReserveWei <= balances.eth else { throw TransferRefusal.keepTheFee }
        } else {
            guard balances.eth > 0 else { throw TransferRefusal.noFee }
        }

        let tx: EvmTx
        if token.isNative {
            // Native ETH: straight to the recipient. `token.address` is WETH and is never used here.
            tx = EvmTx(to: recipient, data: nil, value: digits, chainId: PinnedBase.chainId)
        } else {
            guard let amountWord = Self.word(fromDecimal: digits) else { throw TransferRefusal.amountUnreadable }
            let data = "0x" + Self.transferSelector + String(repeating: "0", count: 24) + String(recipient.dropFirst(2)) + amountWord
            tx = EvmTx(to: token.address, data: data, value: "0", chainId: PinnedBase.chainId)
        }
        try Self.readBack(tx, token: token, recipient: recipient, atoms: atoms)

        guard let shown = EIP55.checksummed(recipient) else { throw TransferRefusal.recipientUnreadable }
        // The amount shown is written from the same digits that were encoded: never
        // through a formatter, which rounds past 15 significant digits.
        return TransferReading(tx: tx, token: token, atoms: atoms,
                               amountHuman: Self.human(fromAtomDigits: digits, decimals: token.decimals),
                               recipient: shown)
    }

    /// The independent read of what was just built: the address, the amount and nothing else.
    static func readBack(_ tx: EvmTx, token: PinnedBase.Token, recipient: String, atoms: Decimal) throws {
        guard tx.chainId == PinnedBase.chainId, let to = StrictASCII.address(tx.to),
              let value = StrictASCII.value(tx.value) else { throw TransferRefusal.selfCheck }
        if token.isNative {
            guard tx.data == nil, to == recipient, value.atoms == atoms else { throw TransferRefusal.selfCheck }
            return
        }
        guard to == token.address, value.atoms == 0,
              let data = ABIReader(tx.data), data.byteCount == 68, data.selector == transferSelector,
              let args = data.args, args.address(0) == recipient,
              let amount = Atoms.parse(args.uint(1)), amount == atoms else { throw TransferRefusal.selfCheck }
    }

    // MARK: Pure pieces (tested)

    /// A typed recipient → canonical lowercase `0x…`. Spaces around it are dropped; a
    /// mixed-case address must carry a correct checksum.
    static func recipient(_ text: String) throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let canonical = StrictASCII.address(trimmed) else { throw TransferRefusal.recipientUnreadable }
        guard EIP55.accepts(trimmed) else { throw TransferRefusal.recipientChecksum }
        return canonical
    }

    /// What a QR code or the clipboard holds → a plain address. Takes `0x…`, and the
    /// payment form wallets show, `ethereum:0x…` with an optional `@8453`. A code with a
    /// function in it (`/transfer?…`) names a token contract, not a person: refused.
    static func recipient(fromScan payload: String) throws -> String {
        var text = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.lowercased().hasPrefix("ethereum:") {
            text = String(text.dropFirst("ethereum:".count))
            if text.lowercased().hasPrefix("pay-") { text = String(text.dropFirst(4)) }
            guard !text.contains("/") else { throw TransferRefusal.codeUnreadable }
            if let query = text.firstIndex(of: "?") { text = String(text[..<query]) }
            if let at = text.firstIndex(of: "@") {
                let chain = String(text[text.index(after: at)...])
                guard StrictASCII.digits(chain) != nil else { throw TransferRefusal.codeUnreadable }
                guard chain == String(PinnedBase.chainId) else { throw TransferRefusal.otherNetwork }
                text = String(text[..<at])
            }
        }
        _ = try recipient(text)
        return text
    }

    #if DEBUG
    // Debug only, like the send form that shows it: a Release build carries no words of it.
    /// True for a payment code (`ethereum:0x…`) that names no network (security.md L12).
    /// Other wallets mean Ethereum mainnet by that; this app sends on Base, so the form
    /// says so once. A bare address names no network either, but it is not a code.
    static func scanNamesNoNetwork(_ payload: String) -> Bool {
        let text = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.lowercased().hasPrefix("ethereum:") else { return false }
        let rest = text.dropFirst("ethereum:".count)
        let head = rest.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        return !head.contains("@")
    }

    static let noNetworkNote = "This code names no network. The app sends on Base."
    #endif

    /// "0.25" of a 6-decimal token → "250000": ASCII digits, no leading zeros.
    static func atomDigits(_ human: String, token: PinnedBase.Token) throws -> String {
        let scalars = human.unicodeScalars
        guard !human.isEmpty, scalars.allSatisfy({ StrictASCII.isDigit($0) || $0 == "." }),
              scalars.filter({ $0 == "." }).count <= 1, scalars.contains(where: StrictASCII.isDigit) else {
            throw TransferRefusal.amountUnreadable
        }
        let parts = human.split(separator: ".", omittingEmptySubsequences: false)
        let fraction = parts.count == 2 ? String(parts[1]) : ""
        guard fraction.count <= token.decimals else {
            throw TransferRefusal.amountTooPrecise(symbol: token.symbol, decimals: token.decimals)
        }
        let all = String(parts[0]) + fraction + String(repeating: "0", count: token.decimals - fraction.count)
        let digits = String(all.drop { $0 == "0" })
        guard digits.count <= 38 else { throw TransferRefusal.amountUnreadable }
        return digits.isEmpty ? "0" : digits
    }

    /// "250000" of a 6-decimal token → "0.25". Exact for any length: the point is placed
    /// in the digits themselves and only trailing zeros are dropped.
    static func human(fromAtomDigits digits: String, decimals: Int) -> String {
        let padded = String(repeating: "0", count: max(0, decimals + 1 - digits.utf8.count)) + digits
        let whole = String(padded.dropLast(decimals))
        var fraction = String(padded.suffix(decimals))
        while fraction.hasSuffix("0") { fraction.removeLast() }
        return fraction.isEmpty ? whole : whole + "." + fraction
    }

    /// Base-10 digits → a 32-byte ABI word, lowercase hex. Nil when it does not fit.
    static func word(fromDecimal digits: String) -> String? {
        guard let ascii = StrictASCII.digits(digits) else { return nil }
        var nibbles: [UInt8] = [0] // little-endian base 16
        for scalar in ascii.unicodeScalars {
            var carry = Int(scalar.value) - 48
            for i in nibbles.indices {
                let x = Int(nibbles[i]) * 10 + carry
                nibbles[i] = UInt8(x % 16)
                carry = x / 16
            }
            while carry > 0 {
                nibbles.append(UInt8(carry % 16))
                carry /= 16
            }
        }
        guard nibbles.count <= 64 else { return nil }
        let hex = String(nibbles.reversed().map { Character(String($0, radix: 16)) })
        return String(repeating: "0", count: 64 - hex.count) + hex
    }
}
