import Foundation

// Squad ios-plan (2026-12-15), lane guard.
//
// The live reads of Base a recipe asks for. `PlanChain.live` is what the card passes.
//
// Nothing here signs or sends: four reads (`eth_getBalance`, and `eth_call` for a token
// balance, an allowance and a recipe's own view call), each a plain fact about the chain.
//
// The rules of this file:
// - EVERY read is asked of TWO independent public Base nodes, the same two the nonce and
//   the receipt reads use (`EvmRPC.baseMainnet`, `TwoSourceReceipts.secondEndpoint`), and
//   both must give the same answer. A node that cannot be reached, an answer that is not
//   plain hex, two answers that differ: `PlanRefusal.offline`. No plan is built from one
//   node's word. Two honest nodes can be a block apart, so answers that differ at
//   "latest" are asked again of BOTH nodes at one block number both have, and must agree there.
// - What is asked is checked before it leaves: an address is 20 bytes of ASCII hex,
//   calldata is whole bytes of ASCII hex. What comes back is checked the same way.
// - A test process never reaches the network (`PlanChain.underTest`).
// - A stand-in wallet (Debug builds: `Features.walletStandIn`) has a made-up address, so
//   `PlanChain.live` answers it from a fixed sample (`PlanChainDemo`) and touches nothing.
//
// The reads protect the plan's NUMBERS (how much "all" is, whether an approval is
// needed), never its ADDRESSES: those are the recipes' own pins.

struct PlanChain: PlanChainReading {
    static let live = PlanChain()

    /// The largest amount `Atoms` holds exactly: 38 nines. A node's answer above it (an
    /// unlimited allowance is 2^256 - 1) reads as this: "at least this much".
    static let most: Decimal = Atoms.parse(String(repeating: "9", count: 38)) ?? 0

    /// What was asked of the chain was not a readable address or calldata. A bug in the
    /// caller, said as plainly as a failed read.
    static let badAsk = PlanRefusal(code: "bad-read", sentence: "The app could not read your wallet on Base just now. Try again.")

    /// A test process never reaches a node, whatever it builds by mistake.
    static var underTest: Bool {
        NSClassFromString("XCTestCase") != nil || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    private let source: any PlanChainReading

    /// The live reads: the stand-in sample for a stand-in wallet, else two nodes.
    init() {
        #if DEBUG
        if Features.walletStandIn != nil {
            source = PlanChainDemo.launch
            return
        }
        #endif
        source = PlanTwoNodes()
    }

    /// Reads through something else (tests: `PlanTwoNodes` over two fake nodes).
    init(source: any PlanChainReading) { self.source = source }

    func ethBalance(_ owner: String) async throws -> Decimal { try await source.ethBalance(owner) }
    func balance(token: String, owner: String) async throws -> Decimal { try await source.balance(token: token, owner: owner) }
    func allowance(token: String, owner: String, spender: String) async throws -> Decimal {
        try await source.allowance(token: token, owner: owner, spender: spender)
    }
    func call(to: String, data: String) async throws -> String { try await source.call(to: to, data: data) }
}

// MARK: - What is asked

/// One question for a node. Built only from checked pieces (`PlanAsk.balance` and the
/// others below), so what leaves the phone is always canonical lowercase hex.
struct PlanAsk: Equatable, Hashable, Sendable {
    /// `eth_getBalance`, `eth_call` or `eth_blockNumber`.
    let method: String
    /// The address asked about (`eth_getBalance`) or called (`eth_call`): lowercase.
    let to: String
    /// Calldata for `eth_call`: lowercase `0x` hex. Nil otherwise.
    let data: String?
    /// The block the answer is for: "latest", or a block number as a hex quantity.
    var block = "latest"

    /// ERC-20 `balanceOf(address)`.
    static let balanceOfSelector = "70a08231"
    /// ERC-20 `allowance(address,address)`.
    static let allowanceSelector = "dd62ed3e"

    /// How high the node's chain is.
    static let blockNumber = PlanAsk(method: "eth_blockNumber", to: "", data: nil)

    static func ethBalance(_ owner: String) -> PlanAsk? {
        guard let owner = StrictASCII.address(owner) else { return nil }
        return PlanAsk(method: "eth_getBalance", to: owner, data: nil)
    }

    static func balance(token: String, owner: String) -> PlanAsk? {
        guard let token = StrictASCII.address(token),
              let data = PlanABI.calldata(balanceOfSelector, [PlanABI.word(address: owner)])
        else { return nil }
        return PlanAsk(method: "eth_call", to: token, data: data)
    }

    static func allowance(token: String, owner: String, spender: String) -> PlanAsk? {
        guard let token = StrictASCII.address(token),
              let data = PlanABI.calldata(allowanceSelector, [PlanABI.word(address: owner), PlanABI.word(address: spender)])
        else { return nil }
        return PlanAsk(method: "eth_call", to: token, data: data)
    }

    /// Any view call: at least a selector, whole bytes, no more than `mostCalldata`.
    static func call(to: String, data: String) -> PlanAsk? {
        guard let to = StrictASCII.address(to), let body = StrictASCII.hexBody(data),
              body.utf8.count % 2 == 0, body.utf8.count >= 8, body.utf8.count <= mostCalldata * 2
        else { return nil }
        return PlanAsk(method: "eth_call", to: to, data: "0x" + body)
    }

    /// Bytes of calldata a read may carry. A recipe's view call is a few words.
    static let mostCalldata = 4_096

    /// The same question about one block, by number.
    func at(block height: Int) -> PlanAsk? {
        guard height > 0, method != "eth_blockNumber" else { return nil }
        var pinned = self
        pinned.block = "0x" + String(height, radix: 16)
        return pinned
    }

    /// The JSON-RPC `params`. No `from`: the answer must not depend on who asks.
    var params: [Any] {
        if method == "eth_blockNumber" { return [] }
        if let data { return [["to": to, "data": data], block] }
        return [to, block]
    }
}

/// One node: answers a question with the `result` string of its reply, untouched.
protocol PlanNodeAsking: Sendable {
    func answer(_ ask: PlanAsk) async throws -> String
}

// MARK: - One node

/// A small JSON-RPC client for one public Base node. Reads only. An ephemeral session
/// with no cookies and no cache, as `EvmRPC` makes; no key, no account, nothing about the
/// person but the address being asked about.
struct PlanNode: PlanNodeAsking {
    let endpoint: URL

    /// Bytes of a reply the phone will read. A balance is 66 characters; a view call's
    /// answer is a few words. Anything longer is not an answer to these questions.
    static let mostReply = 65_536

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 20
        return URLSession(configuration: config)
    }()

    private struct Envelope: Decodable {
        struct Failure: Decodable { let code: Int? }
        let result: String?
        let error: Failure?
    }

    func answer(_ ask: PlanAsk) async throws -> String {
        guard !PlanChain.underTest else { throw PlanRefusal.offline }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.httpBody = try Self.body(ask)
        let (data, response) = try await Self.session.data(for: request)
        return try Self.result(in: data, status: (response as? HTTPURLResponse)?.statusCode)
    }

    /// The request's bytes. Pure (tested).
    static func body(_ ask: PlanAsk) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": 1, "method": ask.method, "params": ask.params] as [String: Any])
    }

    /// The `result` of a reply, or a throw: not 2xx, too long, not JSON, an `error`, no
    /// `result`. Pure (tested). The node's own error text is never read or shown.
    static func result(in data: Data, status: Int?) throws -> String {
        guard let status, (200..<300).contains(status), data.count <= mostReply,
              let envelope = try? JSONDecoder().decode(Envelope.self, from: data),
              envelope.error == nil, let result = envelope.result
        else { throw PlanRefusal.offline }
        return result
    }
}

// MARK: - Two nodes that must agree

/// Every read, asked of two nodes at once. Both must answer, and with the same thing.
///
/// Two honest nodes can be a block apart, and a number that moved in that block reads
/// differently on each at "latest". So when the two answers differ, both nodes are asked
/// how high their chain is, and the question is asked again of BOTH at the lower of the
/// two heights: one block, the same on each. They must agree there. A node that did not
/// answer the first ask at all is refused at once.
struct PlanTwoNodes: PlanChainReading {
    var first: any PlanNodeAsking = PlanNode(endpoint: EvmRPC.baseMainnet)
    var second: any PlanNodeAsking = PlanNode(endpoint: TwoSourceReceipts.secondEndpoint)
    /// How many times answers that differ are asked again at one block.
    var retries = 2
    var pause: @Sendable () async -> Void = { try? await Task.sleep(for: .milliseconds(800)) }
    /// Blocks the two nodes may be apart (a minute on Base). Further, and one of them is
    /// not following the chain: nothing is read from either.
    static let mostApart = 30

    func ethBalance(_ owner: String) async throws -> Decimal {
        guard let ask = PlanAsk.ethBalance(owner) else { throw PlanChain.badAsk }
        return try await agreed(ask, read: Self.quantity)
    }

    func balance(token: String, owner: String) async throws -> Decimal {
        guard let ask = PlanAsk.balance(token: token, owner: owner) else { throw PlanChain.badAsk }
        return try await agreed(ask, read: Self.word)
    }

    func allowance(token: String, owner: String, spender: String) async throws -> Decimal {
        guard let ask = PlanAsk.allowance(token: token, owner: owner, spender: spender) else { throw PlanChain.badAsk }
        return try await agreed(ask, read: Self.word)
    }

    func call(to: String, data: String) async throws -> String {
        guard let ask = PlanAsk.call(to: to, data: data) else { throw PlanChain.badAsk }
        return try await agreed(ask, read: Self.bytes)
    }

    /// Ask both, read both the same strict way, and return the answer they share.
    private func agreed<T: Equatable & Sendable>(_ ask: PlanAsk, read: (String) -> T?) async throws -> T {
        // A node that did not answer, or answered with something unreadable: refused.
        guard let latest = await both(ask, read: read) else { throw PlanRefusal.offline }
        if latest.0 == latest.1 { return latest.0 }
        // They differ. Ask both again at one block both have.
        for attempt in 0..<retries {
            if attempt > 0 { await pause() }
            guard !Task.isCancelled, let heights = await both(.blockNumber, read: Self.height),
                  abs(heights.0 - heights.1) <= Self.mostApart,
                  let pinned = ask.at(block: min(heights.0, heights.1))
            else { throw PlanRefusal.offline }
            // A node that does not have that block yet is asked again; two that differ
            // at the same block are not the same chain.
            if let answers = await both(pinned, read: read), answers.0 == answers.1 { return answers.0 }
        }
        throw PlanRefusal.offline
    }

    /// One question to both nodes at once. Nil unless both answered readably.
    private func both<T: Sendable>(_ ask: PlanAsk, read: (String) -> T?) async -> (T, T)? {
        async let a = Self.one(first, ask)
        async let b = Self.one(second, ask)
        let (rawA, rawB) = await (a, b)
        guard let rawA, let rawB, let one = read(rawA), let other = read(rawB) else { return nil }
        return (one, other)
    }

    private static func one(_ node: any PlanNodeAsking, _ ask: PlanAsk) async -> String? {
        try? await node.answer(ask)
    }

    // MARK: Strict readers of a node's `result` (pure, tested)

    /// A quantity (`eth_getBalance`): `0x` and 1 to 64 hex digits.
    static func quantity(_ result: String) -> Decimal? {
        guard let body = StrictASCII.hexBody(result), (1...64).contains(body.utf8.count) else { return nil }
        return amount(body)
    }

    /// A block number (`eth_blockNumber`): `0x` and 1 to 12 hex digits, above zero.
    static func height(_ result: String) -> Int? {
        guard let body = StrictASCII.hexBody(result), (1...12).contains(body.utf8.count),
              let height = Int(body, radix: 16), height > 0
        else { return nil }
        return height
    }

    /// One 32-byte word (`balanceOf`, `allowance`): exactly 64 hex digits. An empty answer
    /// (`0x`: there is no contract at that address) is NOT zero. It is unreadable.
    static func word(_ result: String) -> Decimal? {
        guard let body = StrictASCII.hexBody(result), body.utf8.count == 64 else { return nil }
        return amount(body)
    }

    /// Returned bytes (`eth_call`): whole bytes of hex, lowercase, with the prefix.
    static func bytes(_ result: String) -> String? {
        guard let body = StrictASCII.hexBody(result), body.utf8.count % 2 == 0 else { return nil }
        return "0x" + body
    }

    /// Hex digits as an exact amount; above what `Atoms` holds, `PlanChain.most`.
    private static func amount(_ hexBody: String) -> Decimal? {
        guard let digits = EvmRPC.decimal(hexBody) else { return nil }
        if digits.utf8.count > 38 { return PlanChain.most }
        return Atoms.parse(digits)
    }
}

// MARK: - The stand-in (Debug builds only)

#if DEBUG
/// A chain that is a fixed sample and talks to nothing. `PlanChain.live` answers a
/// stand-in wallet from it, and any test can make one with its own numbers.
///
/// - `eth`: wei in the wallet.
/// - `balances`: atoms by TOKEN ADDRESS (lowercase).
/// - `allowances`: atoms by `"<token>|<spender>"` (lowercase addresses). Missing: zero.
/// - `calls`: the returned bytes by `"<to>|<data>"` (lowercase). Missing: 32 zero bytes.
/// - `offline`: every read throws `PlanRefusal.offline`.
///
/// It has one wallet: the owner asked about is not looked at.
struct PlanChainDemo: PlanChainReading {
    var eth: Decimal = 0
    var balances: [String: Decimal] = [:]
    var allowances: [String: Decimal] = [:]
    var calls: [String: String] = [:]
    var offline = false

    static let zeroWord = "0x" + String(repeating: "0", count: 64)

    /// 0.05 ETH, 120 USDC and 0.02 WETH. Every allowance zero.
    static let sample = PlanChainDemo(
        eth: 50_000_000_000_000_000,
        balances: [PinnedBase.usdc: 120_000_000, PinnedBase.weth: 20_000_000_000_000_000]
    )
    /// A wallet with nothing in it.
    static let empty = PlanChainDemo()
    /// 0.05 ETH and no token: a lend here is paid for with ETH (`FundRecipe`).
    static let ethOnly = PlanChainDemo(eth: 50_000_000_000_000_000)
    /// A phone that cannot reach Base.
    static let unreachable = PlanChainDemo(offline: true)

    /// `-planFacts sample|empty|ethonly|offline` (default sample): which one a stand-in launch reads.
    static var launch: PlanChainDemo { named(UserDefaults.standard.string(forKey: "planFacts")) }

    static func named(_ name: String?) -> PlanChainDemo {
        switch name?.lowercased() {
        case "empty": return .empty
        case "ethonly": return .ethOnly
        case "offline": return .unreachable
        default: return .sample
        }
    }

    static func allowanceKey(token: String, spender: String) -> String { "\(token.lowercased())|\(spender.lowercased())" }
    static func callKey(to: String, data: String) -> String { "\(to.lowercased())|\(data.lowercased())" }

    func ethBalance(_ owner: String) async throws -> Decimal {
        guard !offline else { throw PlanRefusal.offline }
        return eth
    }

    func balance(token: String, owner: String) async throws -> Decimal {
        guard !offline else { throw PlanRefusal.offline }
        return balances[token.lowercased()] ?? 0
    }

    func allowance(token: String, owner: String, spender: String) async throws -> Decimal {
        guard !offline else { throw PlanRefusal.offline }
        return allowances[Self.allowanceKey(token: token, spender: spender)] ?? 0
    }

    func call(to: String, data: String) async throws -> String {
        guard !offline else { throw PlanRefusal.offline }
        return calls[Self.callKey(to: to, data: data)] ?? Self.zeroWord
    }
}
#endif
