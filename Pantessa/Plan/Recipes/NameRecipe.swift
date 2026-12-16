import Foundation

// A Base name (name.base.eth), registered in one transaction. Added 2026-12-16.
//
// The builder of record is Pantessa's Basenames MCP (free-mcps `services/basenames`,
// `lib/names.ts` `registerTx`): the website and outside agents use it. The phone does not
// sign what a server built, so this file is the phone's own encoder of the SAME bytes and
// its strict reader. `PlanNameTests` checks it byte for byte against the MCP's pinned
// fixture (`tests/fixtures/register.json`, copied into the test), so two independent
// encoders agree or the tests fail.
//
//   register((string name, address owner, uint256 duration, address resolver,
//             bytes[] data, bool reverseRecord, uint256[] coinTypes,
//             uint256 signatureExpiry, bytes signature))        payable
//
// sent to Base's UpgradeableRegistrarController, carrying exactly the price. No commit
// step, no approval. What the bytes may say is fixed, so the calldata is always 1,124
// bytes and has one spelling for a name, an owner, a number of years and a yes or no:
//
//   - the owner is the wallet that signs (the controller writes the wallet's own name
//     record for the sender, so nobody else can be named);
//   - the resolver is Base's own (`resolver`, compiled in);
//   - `data` is exactly three records, each for THIS name's node and THIS wallet: the
//     name's address, its address on Base, and its own name;
//   - no coin types, no signature, no expiry: the second "primary name" record, which
//     needs a second signature, is left out;
//   - the label is plain: a to z, 0 to 9, single hyphens between, 3 to 20 characters. Base
//     takes accents, emoji and other scripts too. The phone does not: a plain label has
//     one spelling, so the name on the card is the name in the bytes.
//
// The price is Base's (`registerPrice`, read from two nodes). The reader cannot know the
// price from the bytes, so it holds a ceiling per year by the label's length
// (`ceilingWei`), a little above what Base charged on 2026-12-16; the contract sends
// back anything over the price. If Base raises its prices past the ceiling the phone
// refuses until the app is updated.

struct NameRecipe: PlanRecipe {
    static let app = "basenames"
    /// UpgradeableRegistrarController (proxy). `BaseRegistrar.controllers()` answered true
    /// for it on 2026-12-16 and false for the first controller.
    static let controller = "0xa7d2607c6bd39ae9521e514026cbb078405ab322"
    static let controllerName = "Base's name registrar"
    /// UpgradeableL2Resolver (proxy): where a new name's records are written.
    static let resolver = "0x426fa03fb86e510d0dd9f70335cf102a98b10875"
    static let root = "base.eth"
    /// ENSIP-11 coin type of Base: 0x80000000 | 8453.
    static let baseCoinType: Decimal = 2_147_492_101
    static let yearSeconds: Decimal = 31_536_000
    static let mostYears = 10
    static let labelLengths = 3...20
    /// ETH left in the wallet for the network fee: the wrap's floor.
    static let feeReserveWei: Decimal = WrapRecipe.feeReserveWei
    /// selector + the offset word + a tuple of 1,088 bytes.
    static let byteCount = 1124

    static let registerSelector = selector("register((string,address,uint256,address,bytes[],bool,uint256[],uint256,bytes))")
    static let setAddrSelector = selector("setAddr(bytes32,address)")
    static let setCoinAddrSelector = selector("setAddr(bytes32,uint256,bytes)")
    static let setNameSelector = selector("setName(bytes32,string)")
    static let availableSelector = selector("available(string)")
    static let priceSelector = selector("registerPrice(string,uint256)")

    var offers: [PlanOffer] { [PlanOffer(verb: .register, app: Self.app, tokens: ["ETH"])] }

    // MARK: The wish

    /// The phone's own wish for a name. `market` is the label, `amount` the years.
    static func wish(label: String, years: Int = 1, words: String? = nil) -> PlanWish? {
        guard let label = Self.label(label), (1...mostYears).contains(years) else { return nil }
        return PlanWish(verb: .register, app: app, token: "ETH", amount: .exact(String(years)), market: label,
                        words: words ?? sentence(label: label, years: years))
    }

    /// "Register nate.base.eth" · "Register nate.base.eth for 2 years"
    static func sentence(label: String, years: Int) -> String {
        "Register \(label).\(root)" + (years == 1 ? "" : " for \(years) years")
    }

    /// A plain label, or nil. Exactly the MCP's rule (`readLabel`), with nothing folded:
    /// the caller lowercases typed words first.
    static func label(_ text: String?) -> String? {
        guard let text, labelLengths.contains(text.utf8.count) else { return nil }
        var lastWasHyphen = true
        for u in text.unicodeScalars {
            if u == "-" {
                guard !lastWasHyphen else { return nil }
                lastWasHyphen = true
            } else {
                guard (97...122).contains(u.value) || StrictASCII.isDigit(u) else { return nil }
                lastWasHyphen = false
            }
        }
        return lastWasHyphen ? nil : text
    }

    private static func years(_ wish: PlanWish) -> Int? {
        guard case .exact(let digits) = wish.amount, StrictASCII.digits(digits) == digits,
              let years = Int(digits), (1...mostYears).contains(years) else { return nil }
        return years
    }

    /// The most a name may cost a year, in wei, by its length: Base's four price steps
    /// (0.1, 0.01, 0.001 and 0.0001 ETH) read on 2026-12-16, each a hair under the round
    /// number. A ceiling, not the price.
    static func ceilingWei(label: String, years: Int) -> Decimal {
        let perYear: Decimal
        switch label.utf8.count {
        case ...3: perYear = 100_000_000_000_000_000
        case 4: perYear = 10_000_000_000_000_000
        case 5...9: perYear = 1_000_000_000_000_000
        default: perYear = 100_000_000_000_000
        }
        return perYear * Decimal(years)
    }

    // MARK: What the chain says

    static func priceKey(_ label: String) -> String { PlanFacts.positionKey(app: app, market: label, token: "PRICE") }
    static func freeKey(_ label: String) -> String { PlanFacts.positionKey(app: app, market: label, token: "FREE") }

    func facts(for wish: PlanWish, wallet: String, chain: PlanChainReading) async throws -> PlanFacts {
        guard takes(wish), let label = Self.label(wish.market), let years = Self.years(wish) else { throw PlanRefusal.noRecipe }
        guard let wallet = StrictASCII.address(wallet) else { throw PlanRefusal.noWallet }
        guard let askFree = Self.availableCall(label), let askPrice = Self.priceCall(label, years: years) else { throw Self.readBack }
        async let eth = chain.ethBalance(wallet)
        async let free = chain.call(to: Self.controller, data: askFree)
        async let price = chain.call(to: Self.controller, data: askPrice)
        let (wei, freeHex, priceHex) = try await (eth, free, price)
        // One word each, or the answer is unreadable: never read as "free" or as zero.
        guard let freeWord = ABIReader(freeHex), freeWord.byteCount == 32, let isFree = freeWord.smallInt(at: 0), isFree <= 1,
              let priceWord = ABIReader(priceHex), priceWord.byteCount == 32, let cost = Atoms.parse(priceWord.uint(0))
        else { throw PlanRefusal.offline }
        return PlanFacts(eth: wei, balances: ["ETH": wei], positions: [Self.priceKey(label): cost, Self.freeKey(label): Decimal(isFree)])
    }

    // MARK: Build, then read back

    func plan(for wish: PlanWish, wallet: String, facts: PlanFacts) throws -> Plan {
        guard takes(wish), let label = Self.label(wish.market), let years = Self.years(wish) else { throw PlanRefusal.noRecipe }
        guard let wallet = StrictASCII.address(wallet) else { throw PlanRefusal.noWallet }
        let name = "\(label).\(Self.root)"
        guard facts.positions[Self.freeKey(label)] == 1 else { throw Self.taken(name) }
        guard let price = facts.positions[Self.priceKey(label)], price > 0 else { throw PlanRefusal.offline }
        guard price <= Self.ceilingWei(label: label, years: years) else { throw Self.priceMoved(name) }
        guard facts.eth >= price + Self.feeReserveWei else { throw Self.cannotPay(name, price: price, eth: facts.eth) }

        guard let tx = Self.registerTx(label: label, owner: wallet, years: years, primary: true, priceWei: price),
              let reading = self.reading(of: tx, wallet: wallet), reading.kind == .register,
              let leaves = reading.leaves, let arrives = reading.arrives,
              leaves.atoms == PlanABI.digits(price), arrives.symbol == name
        else { throw Self.readBack }

        let line = PlanWords.sentence(.register, app: Self.app, token: leaves.symbol, amount: .exact(leaves.human), for: arrives.line)
        let step = PlanStep(id: 0, app: Self.app, title: line, tx: tx, reading: reading)
        return Plan(wish: wish, wallet: wallet, steps: [step], line: line, leaves: leaves, arrives: arrives)
    }

    // MARK: The reading the door runs before every send

    private struct Shape: Equatable {
        let label: String
        let owner: String
        let years: Int
        let primary: Bool
    }

    /// What the calldata says, read from its fixed places. Not yet trusted: the caller
    /// rebuilds the bytes from this and compares.
    private static func shape(_ reader: ABIReader) -> Shape? {
        guard reader.byteCount == byteCount, reader.selector == registerSelector, let args = reader.args,
              let owner = args.address(2),
              let duration = Atoms.parse(args.uint(3)), duration > 0,
              let primary = args.smallInt(at: 6 * 32), primary <= 1,
              let length = args.smallInt(at: 10 * 32), labelLengths.contains(length),
              let bytes = args.slice(at: 11 * 32, length: length), let label = ascii(bytes.hex), Self.label(label) == label
        else { return nil }
        let years = Atoms.floorDiv(duration, by: yearSeconds)
        guard years * yearSeconds == duration, years >= 1, years <= Decimal(mostYears) else { return nil }
        return Shape(label: label, owner: owner, years: NSDecimalNumber(decimal: years).intValue, primary: primary == 1)
    }

    /// Strict: the transaction is read, built again from what was read, and must be byte
    /// for byte the one handed in. So it is on Base, to exactly the pinned controller in
    /// lowercase, for a plain label, owned by THIS wallet, for whole years, with Base's
    /// resolver, the three records and nothing else, and its value is plain digits above
    /// zero and under the ceiling. One byte more or different: nil.
    func reading(of tx: EvmTx, wallet: String) -> PlanReading? {
        guard let wallet = StrictASCII.address(wallet), tx.chainId == WalletChain.base, tx.to == Self.controller,
              let reader = ABIReader(tx.data), let shape = Self.shape(reader), shape.owner == wallet,
              let value = StrictASCII.value(tx.value), value.atoms > 0,
              value.atoms <= Self.ceilingWei(label: shape.label, years: shape.years),
              Self.registerTx(label: shape.label, owner: wallet, years: shape.years, primary: shape.primary, priceWei: value.atoms) == tx,
              let human = WrapRecipe.human(value.atoms)
        else { return nil }
        let name = "\(shape.label).\(Self.root)"
        var checks = [
            "Goes to \(Self.controllerName)",
            "The name is \(name), spelled in plain letters",
            "This wallet owns it, and nobody else is named",
            "It points at this wallet and nowhere else",
        ]
        if shape.primary { checks.append("It becomes this wallet's name") }
        checks.append("Base sends back anything over its price")
        return PlanReading(
            kind: .register,
            leaves: PlanMoney(symbol: "ETH", human: human, atoms: value.canonical),
            arrives: PlanMoney(symbol: name, human: shape.years == 1 ? "1 year of" : "\(shape.years) years of", atoms: String(shape.years)),
            contract: Self.controller,
            contractName: Self.controllerName,
            checks: checks
        )
    }

    /// The MCP's (the site's) registration, read as what it asks for. Never signed: the
    /// phone builds its own from the wish. Looser than `reading` only in letter case and
    /// in the price, which the phone reads from Base itself.
    func wish(in tx: EvmTx, wallet: String) -> PlanWish? {
        guard let wallet = StrictASCII.address(wallet), tx.chainId == WalletChain.base,
              StrictASCII.address(tx.to) == Self.controller,
              let reader = ABIReader(tx.data), let shape = Self.shape(reader), shape.owner == wallet,
              let mine = Self.registerTx(label: shape.label, owner: wallet, years: shape.years, primary: shape.primary, priceWei: 1),
              mine.data == "0x" + reader.hex
        else { return nil }
        return Self.wish(label: shape.label, years: shape.years)
    }

    // MARK: The bytes

    /// `register(request)` carrying exactly `priceWei`. Nil for anything out of range.
    static func registerTx(label: String, owner: String, years: Int, primary: Bool, priceWei: Decimal) -> EvmTx? {
        guard let label = Self.label(label), let owner = StrictASCII.address(owner), (1...mostYears).contains(years),
              priceWei > 0, let value = PlanABI.digits(priceWei),
              let node = node(label), let ownerWord = PlanABI.word(address: owner),
              let duration = PlanABI.word(uint: Decimal(years) * yearSeconds),
              let resolverWord = PlanABI.word(address: resolver), let coin = PlanABI.word(uint: baseCoinType),
              let labelBytes = padded(Array(label.utf8)), let nameBytes = padded(Array("\(label).\(root)".utf8))
        else { return nil }
        func w(_ n: Int) -> String { PlanABI.word(int: n) ?? "" }
        let ownerBytes = String(owner.dropFirst(2)) + String(repeating: "0", count: 24)

        // The three records, each a `bytes` element: its length, then itself padded.
        let setAddr = setAddrSelector + node + ownerWord                                   // 68 bytes
        let setCoinAddr = setCoinAddrSelector + node + coin + w(96) + w(20) + ownerBytes   // 164 bytes
        let setName = setNameSelector + node + w(64) + w(label.utf8.count + 9) + nameBytes // 132 bytes
        let pad = { (hex: String) in hex + String(repeating: "0", count: (64 - hex.count % 64) % 64) }
        let records = w(3) + w(96) + w(224) + w(448)
            + w(68) + pad(setAddr) + w(164) + pad(setCoinAddr) + w(132) + pad(setName)

        let tuple = w(288) + ownerWord + duration + resolverWord + w(352) + w(primary ? 1 : 0) + w(1024) + w(0) + w(1056)
            + w(label.utf8.count) + labelBytes
            + records
            + w(0)  // coinTypes: none
            + w(0)  // signature: none
        let data = "0x" + registerSelector + w(32) + tuple
        guard data.utf8.count == 2 + byteCount * 2 else { return nil }
        return EvmTx(to: controller, data: data, value: value, chainId: WalletChain.base)
    }

    /// `available(label)`
    static func availableCall(_ label: String) -> String? {
        guard let label = Self.label(label), let bytes = padded(Array(label.utf8)),
              let offset = PlanABI.word(int: 32), let length = PlanABI.word(int: label.utf8.count) else { return nil }
        return "0x" + availableSelector + offset + length + bytes
    }

    /// `registerPrice(label, years of 365 days)`
    static func priceCall(_ label: String, years: Int) -> String? {
        guard let label = Self.label(label), (1...mostYears).contains(years), let bytes = padded(Array(label.utf8)),
              let offset = PlanABI.word(int: 64), let duration = PlanABI.word(uint: Decimal(years) * yearSeconds),
              let length = PlanABI.word(int: label.utf8.count) else { return nil }
        return "0x" + priceSelector + offset + duration + length + bytes
    }

    /// The ENS node of `label.base.eth`, as 64 hex.
    static func node(_ label: String) -> String? {
        guard Self.label(label) == label else { return nil }
        var node = [UInt8](repeating: 0, count: 32)
        for part in ["eth", "base", label] { node = Keccak256.hash(node + Keccak256.hash(Array(part.utf8))) }
        return hex(node)
    }

    private static func selector(_ signature: String) -> String { String(Keccak256.hex(Array(signature.utf8)).prefix(8)) }

    private static func hex(_ bytes: [UInt8]) -> String {
        bytes.map { byte in
            let text = String(byte, radix: 16)
            return text.count == 1 ? "0" + text : text
        }.joined()
    }

    /// Up to 32 bytes as one word, zeros on the right.
    private static func padded(_ bytes: [UInt8]) -> String? {
        guard !bytes.isEmpty, bytes.count <= 32 else { return nil }
        return hex(bytes) + String(repeating: "0", count: (32 - bytes.count) * 2)
    }

    /// Hex of printable ASCII back into text, or nil.
    private static func ascii(_ hex: String) -> String? {
        var out = String.UnicodeScalarView()
        var index = hex.startIndex
        while index < hex.endIndex {
            guard let next = hex.index(index, offsetBy: 2, limitedBy: hex.endIndex),
                  let byte = UInt8(hex[index..<next], radix: 16), (33...126).contains(byte) else { return nil }
            out.append(Unicode.Scalar(byte))
            index = next
        }
        return String(out)
    }

    // MARK: Refusals

    static func taken(_ name: String) -> PlanRefusal {
        PlanRefusal(code: "name-taken", sentence: "\(name) is taken. Try another name.")
    }
    static func priceMoved(_ name: String) -> PlanRefusal {
        PlanRefusal(code: "name-price", sentence: "Base asks more for \(name) than this version of the app will pay. Update the app, or register it on pantessa.com.")
    }
    static func cannotPay(_ name: String, price: Decimal, eth: Decimal) -> PlanRefusal {
        let cost = WrapRecipe.human(price) ?? "0", held = WrapRecipe.human(eth) ?? "0", keep = WrapRecipe.human(feeReserveWei) ?? "0"
        return PlanRefusal(code: "name-cannot-pay", sentence: "\(name) costs \(cost) ETH, and the app keeps \(keep) ETH for network fees. This wallet has \(held) ETH on Base. Add ETH, then try again.")
    }
    static let readBack = WrapRecipe.readBack
}
