import Foundation
import Testing
@testable import Pantessa

// Squad ios-plan (2026-12-15), lane guard: the reads of Base. No network: two fake nodes.

private let me = "0x7eca937acc3e65a7f12bf50dba2015e551ab261c"
private let meWord = "0000000000000000000000007eca937acc3e65a7f12bf50dba2015e551ab261c"
private let morpho = "0xbbbbbbbbbb9cc5e90e3b3af64bdaf62c37eeffcb"
private let morphoWord = "000000000000000000000000bbbbbbbbbb9cc5e90e3b3af64bdaf62c37eeffcb"

private func word(_ hex: String) -> String { "0x" + String(repeating: "0", count: 64 - hex.count) + hex }

/// A node that answers from a script: one answer per read, the last one for ever after.
/// "How high is your chain?" is answered apart, from `heights`, the same way.
private final class FakeNode: PlanNodeAsking, @unchecked Sendable {
    private let lock = NSLock()
    private var script: [String?]
    private var heights: [String?]
    private var seen: [PlanAsk] = []

    init(_ script: String?..., heights: [String?] = ["0x64"]) {
        self.script = script
        self.heights = heights
    }

    /// Every read, in order, without the asks for the height.
    var asked: [PlanAsk] { lock.lock(); defer { lock.unlock() }; return seen.filter { $0 != .blockNumber } }
    var heightAsks: Int { lock.lock(); defer { lock.unlock() }; return seen.filter { $0 == .blockNumber }.count }

    private func next(_ ask: PlanAsk) -> String? {
        lock.lock(); defer { lock.unlock() }
        seen.append(ask)
        if ask == .blockNumber { return heights.count > 1 ? heights.removeFirst() : heights.first ?? nil }
        return script.count > 1 ? script.removeFirst() : script.first ?? nil
    }

    func answer(_ ask: PlanAsk) async throws -> String {
        guard let next = next(ask) else { throw PlanRefusal.offline }
        return next
    }
}

private func chain(_ a: FakeNode, _ b: FakeNode, retries: Int = 2) -> PlanChain {
    PlanChain(source: PlanTwoNodes(first: a, second: b, retries: retries, pause: {}))
}

private func refused<T>(_ body: () async throws -> T) async -> String? {
    do { _ = try await body(); return nil } catch let r as PlanRefusal { return r.code } catch { return "other" }
}

@Suite struct PlanChainTests {
    // MARK: What is asked

    @Test func theReadSelectorsAreTheHashesOfTheirSignatures() {
        func selector(_ signature: String) -> String { String(Keccak256.hex(Array(signature.utf8)).prefix(8)) }
        #expect(selector("balanceOf(address)") == PlanAsk.balanceOfSelector)
        #expect(selector("allowance(address,address)") == PlanAsk.allowanceSelector)
    }

    @Test func everyAskIsCanonicalLowercaseHex() throws {
        let mixed = "0x7eCA937acC3E65a7f12bF50dBA2015E551Ab261c"
        #expect(PlanAsk.ethBalance(mixed) == PlanAsk(method: "eth_getBalance", to: me, data: nil))
        #expect(PlanAsk.balance(token: PinnedBase.usdc, owner: mixed) == PlanAsk(method: "eth_call", to: PinnedBase.usdc, data: "0x70a08231" + meWord))
        #expect(PlanAsk.allowance(token: PinnedBase.usdc, owner: mixed, spender: morpho)
            == PlanAsk(method: "eth_call", to: PinnedBase.usdc, data: "0xdd62ed3e" + meWord + morphoWord))
        #expect(PlanAsk.call(to: morpho.uppercased().replacingOccurrences(of: "0X", with: "0x"), data: "0xABCDEF01") == PlanAsk(method: "eth_call", to: morpho, data: "0xabcdef01"))
    }

    @Test func anAskThatIsNotAnAddressOrWholeBytesIsNeverMade() {
        #expect(PlanAsk.ethBalance("") == nil)
        #expect(PlanAsk.ethBalance("nate.eth") == nil)
        #expect(PlanAsk.ethBalance(me + "00") == nil)
        #expect(PlanAsk.ethBalance(String(me.dropFirst(2))) == nil)
        #expect(PlanAsk.balance(token: "USDC", owner: me) == nil)
        #expect(PlanAsk.balance(token: PinnedBase.usdc, owner: "me") == nil)
        #expect(PlanAsk.allowance(token: PinnedBase.usdc, owner: me, spender: "morpho") == nil)
        #expect(PlanAsk.call(to: morpho, data: "0x") == nil)
        #expect(PlanAsk.call(to: morpho, data: "0xabc") == nil)
        #expect(PlanAsk.call(to: morpho, data: "0xabcdef") == nil)       // shorter than a selector
        #expect(PlanAsk.call(to: morpho, data: "abcdef01") == nil)
        #expect(PlanAsk.call(to: morpho, data: "0xabcdef0g") == nil)
        #expect(PlanAsk.call(to: morpho, data: "0x" + String(repeating: "ab", count: PlanAsk.mostCalldata + 1)) == nil)
        #expect(PlanAsk.call(to: "morpho", data: "0xabcdef01") == nil)
    }

    @Test func theRequestIsPlainJSONRPCWithNoFromAndTheLatestBlock() throws {
        let call = try #require(PlanAsk.balance(token: PinnedBase.usdc, owner: me))
        let body = try #require(try JSONSerialization.jsonObject(with: PlanNode.body(call)) as? [String: Any])
        #expect(body["jsonrpc"] as? String == "2.0")
        #expect(body["method"] as? String == "eth_call")
        let params = try #require(body["params"] as? [Any])
        #expect(params.count == 2)
        #expect(params[0] as? [String: String] == ["to": PinnedBase.usdc, "data": "0x70a08231" + meWord])
        #expect(params[1] as? String == "latest")

        let balance = try #require(PlanAsk.ethBalance(me))
        let other = try #require(try JSONSerialization.jsonObject(with: PlanNode.body(balance)) as? [String: Any])
        #expect(other["method"] as? String == "eth_getBalance")
        #expect(other["params"] as? [String] == [me, "latest"])
    }

    // MARK: What comes back from one node

    @Test func aReplyIsItsResultOrNothing() throws {
        func reply(_ json: String, status: Int? = 200) -> String? { try? PlanNode.result(in: Data(json.utf8), status: status) }
        #expect(reply(#"{"jsonrpc":"2.0","id":1,"result":"0x1"}"#) == "0x1")
        #expect(reply(#"{"jsonrpc":"2.0","id":1,"result":"0x1"}"#, status: 500) == nil)
        #expect(reply(#"{"jsonrpc":"2.0","id":1,"result":"0x1"}"#, status: 302) == nil)
        #expect(reply(#"{"jsonrpc":"2.0","id":1,"result":"0x1"}"#, status: nil) == nil)
        #expect(reply(#"{"jsonrpc":"2.0","id":1,"error":{"code":-32000,"message":"execution reverted"}}"#) == nil)
        #expect(reply(#"{"jsonrpc":"2.0","id":1,"result":"0x1","error":{"code":-32000,"message":"both"}}"#) == nil)
        #expect(reply(#"{"jsonrpc":"2.0","id":1,"result":null}"#) == nil)
        #expect(reply(#"{"jsonrpc":"2.0","id":1,"result":1}"#) == nil)
        #expect(reply(#"{"jsonrpc":"2.0","id":1}"#) == nil)
        #expect(reply("<html>rate limited</html>") == nil)
        #expect(reply("") == nil)
        let long = #"{"result":"0x"# + String(repeating: "0", count: PlanNode.mostReply) + #""}"#
        #expect(reply(long) == nil)
    }

    /// What the two public nodes sent back on 2026-12-15, asked by hand with the same
    /// request bodies (`PlanNode.body`): `balanceOf` on WETH, `eth_getBalance`, a view
    /// call returning a string, and `eth_blockNumber`. Both nodes answer in these shapes.
    @Test func theRepliesTheNodesReallySendAreRead() throws {
        func result(_ json: String) throws -> String { try PlanNode.result(in: Data(json.utf8), status: 200) }
        let word = try result(#"{"jsonrpc":"2.0","id":1,"result":"0x00000000000000000000000000000000000000000000133124a9ab8df123d063"}"#)
        #expect(PlanTwoNodes.word(word) == Atoms.parse("90631495465417580990563"))
        let quantity = try result(#"{"jsonrpc":"2.0","id":1,"result":"0x3d706b4706d9f8616bb1"}"#)
        #expect(PlanTwoNodes.quantity(quantity) == Atoms.parse("290138120946122477366193"))
        let symbol = try result(#"{"jsonrpc":"2.0","id":1,"result":"0x000000000000000000000000000000000000000000000000000000000000002000000000000000000000000000000000000000000000000000000000000000045745544800000000000000000000000000000000000000000000000000000000"}"#)
        #expect(PlanTwoNodes.bytes(symbol)?.utf8.count == 2 + 192)
        #expect(PlanTwoNodes.word(symbol) == nil) // three words are not a balance
        let height = try result(#"{"jsonrpc":"2.0","id":1,"result":"0x4394ba9"}"#)
        #expect(PlanTwoNodes.height(height) == 70_863_785)
    }

    @Test func theStrictReadersOfAResult() {
        #expect(PlanTwoNodes.quantity("0x0") == 0)
        #expect(PlanTwoNodes.quantity("0xb1a2bc2ec50000") == 50_000_000_000_000_000)
        #expect(PlanTwoNodes.quantity("0x00B1A2BC2EC50000") == 50_000_000_000_000_000)
        #expect(PlanTwoNodes.quantity("0x") == nil)
        #expect(PlanTwoNodes.quantity("b1a2bc2ec50000") == nil)
        #expect(PlanTwoNodes.quantity("0x-1") == nil)
        #expect(PlanTwoNodes.quantity("50000000000000000") == nil)
        #expect(PlanTwoNodes.quantity("0x" + String(repeating: "1", count: 65)) == nil)

        #expect(PlanTwoNodes.word(word("7270e00")) == 120_000_000)
        #expect(PlanTwoNodes.word("0x7270e00") == nil)          // not a whole word
        #expect(PlanTwoNodes.word("0x") == nil)                 // no contract there: not zero
        #expect(PlanTwoNodes.word(word("7270e00") + "00") == nil)
        // An unlimited allowance: at least the most the phone can count.
        #expect(PlanTwoNodes.word("0x" + String(repeating: "f", count: 64)) == PlanChain.most)
        #expect(PlanChain.most == Atoms.parse(String(repeating: "9", count: 38)))

        #expect(PlanTwoNodes.bytes("0x") == "0x")
        #expect(PlanTwoNodes.bytes("0xABCD") == "0xabcd")
        #expect(PlanTwoNodes.bytes("0xabc") == nil)
        #expect(PlanTwoNodes.bytes("abcd") == nil)
        #expect(PlanTwoNodes.bytes("0xzz") == nil)
    }

    // MARK: Two nodes must agree

    @Test func twoNodesThatAgreeAnswerEveryRead() async throws {
        let a = FakeNode("0xb1a2bc2ec50000"), b = FakeNode("0x00b1a2bc2ec50000")
        #expect(try await chain(a, b).ethBalance(me) == 50_000_000_000_000_000)
        #expect(a.asked == [PlanAsk.ethBalance(me)!])
        #expect(b.asked == a.asked)

        let c = FakeNode(word("7270e00")), d = FakeNode(word("7270E00"))
        #expect(try await chain(c, d).balance(token: PinnedBase.usdc, owner: me) == 120_000_000)
        #expect(c.asked == [PlanAsk.balance(token: PinnedBase.usdc, owner: me)!])
        #expect(try await chain(c, d).allowance(token: PinnedBase.usdc, owner: me, spender: morpho) == 120_000_000)
        #expect(d.asked.last == PlanAsk.allowance(token: PinnedBase.usdc, owner: me, spender: morpho)!)

        let e = FakeNode("0xAB" + String(repeating: "0", count: 62)), f = FakeNode("0xab" + String(repeating: "0", count: 62))
        #expect(try await chain(e, f).call(to: morpho, data: "0x5c60e39a" + meWord) == "0xab" + String(repeating: "0", count: 62))
    }

    @Test func twoNodesThatDisagreeAtTheSameBlockAreRefused() async {
        let a = FakeNode(word("1")), b = FakeNode(word("2"))
        #expect(await refused { try await chain(a, b).balance(token: PinnedBase.usdc, owner: me) } == "offline")
        // Once at "latest", then twice more at one block number.
        #expect(a.asked.count == 3 && b.asked.count == 3)
        #expect(a.asked.map(\.block) == ["latest", "0x64", "0x64"])
        #expect(b.asked.map(\.block) == ["latest", "0x64", "0x64"])
        #expect(a.heightAsks == 2 && b.heightAsks == 2)

        let c = FakeNode(word("1")), d = FakeNode(word("2"))
        #expect(await refused { try await chain(c, d, retries: 0).allowance(token: PinnedBase.usdc, owner: me, spender: morpho) } == "offline")
        #expect(c.asked.count == 1 && c.heightAsks == 0)

        let e = FakeNode("0x01"), f = FakeNode("0x02")
        #expect(await refused { try await chain(e, f).call(to: morpho, data: "0x5c60e39a") } == "offline")
        let g = FakeNode("0x1"), h = FakeNode("0x2")
        #expect(await refused { try await chain(g, h).ethBalance(me) } == "offline")
    }

    @Test func twoNodesABlockApartAreAskedAgainAtTheLowerBlockAndAgree() async throws {
        // At "latest" the first node is a block ahead and its number has moved.
        let a = FakeNode(word("2"), word("1"), heights: ["0x65"]), b = FakeNode(word("1"), heights: ["0x64"])
        #expect(try await chain(a, b).balance(token: PinnedBase.weth, owner: me) == 1)
        let pinned = PlanAsk(method: "eth_call", to: PinnedBase.weth, data: "0x70a08231" + meWord, block: "0x64")
        #expect(a.asked == [PlanAsk.balance(token: PinnedBase.weth, owner: me)!, pinned])
        #expect(b.asked == a.asked)
        #expect(a.heightAsks == 1 && b.heightAsks == 1)

        // The same for the wallet's ETH and for a recipe's own call.
        let c = FakeNode("0x2", "0x1", heights: ["0x1f4"]), d = FakeNode("0x1", heights: ["0x1f5"])
        #expect(try await chain(c, d).ethBalance(me) == 1)
        #expect(c.asked.last == PlanAsk(method: "eth_getBalance", to: me, data: nil, block: "0x1f4"))
        let e = FakeNode("0xaa", "0xbb"), f = FakeNode("0xbb")
        #expect(try await chain(e, f).call(to: morpho, data: "0x5c60e39a") == "0xbb")
    }

    @Test func aNodeThatDoesNotHaveTheBlockYetIsAskedAgain() async throws {
        // First pinned ask: the second node has no such block. Second: it does.
        let a = FakeNode(word("2"), word("1")), b = FakeNode(word("1"), nil, word("1"))
        #expect(try await chain(a, b).balance(token: PinnedBase.usdc, owner: me) == 1)
        #expect(a.asked.count == 3 && b.asked.count == 3)
        // And when it never does, nothing is read.
        let c = FakeNode(word("2"), word("1")), d = FakeNode(word("1"), nil)
        #expect(await refused { try await chain(c, d).balance(token: PinnedBase.usdc, owner: me) } == "offline")
    }

    @Test func nodesThatCannotSayHowHighTheyAreOrAreFarApartAreRefused() async {
        func differing(_ a: [String?], _ b: [String?]) -> PlanChain {
            chain(FakeNode(word("1"), heights: a), FakeNode(word("2"), word("1"), heights: b))
        }
        #expect(await refused { try await differing([nil], ["0x64"]).balance(token: PinnedBase.usdc, owner: me) } == "offline")
        #expect(await refused { try await differing(["0x64"], ["latest"]).balance(token: PinnedBase.usdc, owner: me) } == "offline")
        #expect(await refused { try await differing(["0x0"], ["0x0"]).balance(token: PinnedBase.usdc, owner: me) } == "offline")
        // Thirty blocks apart is a minute on Base: still one chain. Thirty-one is not read.
        #expect(await refused { try await differing(["0x64"], ["0x82"]).balance(token: PinnedBase.usdc, owner: me) } == nil)
        #expect(await refused { try await differing(["0x64"], ["0x83"]).balance(token: PinnedBase.usdc, owner: me) } == "offline")
        #expect(PlanTwoNodes.mostApart == 30)
    }

    @Test func aBlockNumberIsPlainHexAboveZero() {
        #expect(PlanTwoNodes.height("0x4394ba9") == 70_863_785)
        #expect(PlanTwoNodes.height("0x1") == 1)
        #expect(PlanTwoNodes.height("0x0") == nil)
        #expect(PlanTwoNodes.height("0x") == nil)
        #expect(PlanTwoNodes.height("70863785") == nil)
        #expect(PlanTwoNodes.height("0x-1") == nil)
        #expect(PlanTwoNodes.height("0x" + String(repeating: "f", count: 13)) == nil)
        #expect(PlanAsk.blockNumber.params.isEmpty)
        #expect(PlanAsk.blockNumber.at(block: 5) == nil)
        #expect(PlanAsk.ethBalance(me)?.at(block: 0) == nil)
        #expect(PlanAsk.ethBalance(me)?.at(block: -4) == nil)
        #expect(PlanAsk.ethBalance(me)?.at(block: 255)?.params as? [String] == [me, "0xff"])
    }

    @Test func oneNodeAloneIsNeverEnough() async {
        let good = word("7270e00")
        #expect(await refused { try await chain(FakeNode(good), FakeNode(nil)).balance(token: PinnedBase.usdc, owner: me) } == "offline")
        #expect(await refused { try await chain(FakeNode(nil), FakeNode(good)).balance(token: PinnedBase.usdc, owner: me) } == "offline")
        #expect(await refused { try await chain(FakeNode(nil), FakeNode(nil)).ethBalance(me) } == "offline")
        // A node that did not answer is not asked again.
        let a = FakeNode(good), b = FakeNode(nil)
        _ = await refused { try await chain(a, b).balance(token: PinnedBase.usdc, owner: me) }
        #expect(a.asked.count == 1 && b.asked.count == 1)
    }

    @Test func anAnswerThatIsNotPlainHexIsRefusedEvenWhenBothGiveIt() async {
        for bad in ["", "0x", "120000000", "0xzz", "null", "0x7270e00", word("7270e00") + "00", " " + word("1")] {
            #expect(await refused { try await chain(FakeNode(bad), FakeNode(bad)).balance(token: PinnedBase.usdc, owner: me) } == "offline", "\(bad)")
        }
        for bad in ["", "0x", "0xzz", "1", "0x" + String(repeating: "1", count: 65)] {
            #expect(await refused { try await chain(FakeNode(bad), FakeNode(bad)).ethBalance(me) } == "offline", "\(bad)")
        }
        for bad in ["", "0xabc", "zz"] {
            #expect(await refused { try await chain(FakeNode(bad), FakeNode(bad)).call(to: morpho, data: "0x5c60e39a") } == "offline", "\(bad)")
        }
    }

    @Test func aBadAskNeverReachesANode() async {
        let a = FakeNode("0x1"), b = FakeNode("0x1")
        #expect(await refused { try await chain(a, b).ethBalance("nate.eth") } == "bad-read")
        #expect(await refused { try await chain(a, b).balance(token: "USDC", owner: me) } == "bad-read")
        #expect(await refused { try await chain(a, b).allowance(token: PinnedBase.usdc, owner: me, spender: "") } == "bad-read")
        #expect(await refused { try await chain(a, b).call(to: morpho, data: "0x") } == "bad-read")
        #expect(a.asked.isEmpty && b.asked.isEmpty)
    }

    @Test func theTwoNodesAreTheTwoTheReceiptsUse() {
        let live = PlanTwoNodes()
        #expect((live.first as? PlanNode)?.endpoint == EvmRPC.baseMainnet)
        #expect((live.second as? PlanNode)?.endpoint == TwoSourceReceipts.secondEndpoint)
        #expect(EvmRPC.baseMainnet.host != TwoSourceReceipts.secondEndpoint.host)
        #expect(EvmRPC.baseMainnet.scheme == "https" && TwoSourceReceipts.secondEndpoint.scheme == "https")
    }

    // MARK: A test never reaches the network

    @Test func aRealNodeRefusesInsideATestProcess() async {
        #expect(PlanChain.underTest)
        #expect(await refused { try await PlanNode(endpoint: EvmRPC.baseMainnet).answer(PlanAsk.ethBalance(me)!) } == "offline")
        #expect(await refused { try await PlanChain(source: PlanTwoNodes()).ethBalance(me) } == "offline")
        #expect(await refused { try await PlanChain(source: PlanTwoNodes()).call(to: morpho, data: "0x5c60e39a") } == "offline")
    }

    // MARK: The stand-in

    @Test func theSampleHoldsWhatTheBriefSays() async throws {
        let demo = PlanChainDemo.sample
        #expect(try await demo.ethBalance(me) == 50_000_000_000_000_000)                             // 0.05 ETH
        #expect(try await demo.balance(token: PinnedBase.usdc, owner: me) == 120_000_000)            // 120 USDC
        #expect(try await demo.balance(token: PinnedBase.weth, owner: me) == 20_000_000_000_000_000) // 0.02 WETH
        #expect(try await demo.balance(token: PinnedBase.dai, owner: me) == 0)
        #expect(try await demo.allowance(token: PinnedBase.usdc, owner: me, spender: morpho) == 0)
        #expect(try await demo.call(to: morpho, data: "0x5c60e39a") == "0x" + String(repeating: "0", count: 64))
    }

    @Test func theLaunchArgumentPicksTheSample() async {
        #expect(await refused { try await PlanChainDemo.named("offline").ethBalance(me) } == "offline")
        #expect(await refused { try await PlanChainDemo.named("OFFLINE").balance(token: PinnedBase.usdc, owner: me) } == "offline")
        #expect(await refused { try await PlanChainDemo.named("offline").allowance(token: PinnedBase.usdc, owner: me, spender: morpho) } == "offline")
        #expect(await refused { try await PlanChainDemo.named("offline").call(to: morpho, data: "0x5c60e39a") } == "offline")
        #expect((try? await PlanChainDemo.named("empty").ethBalance(me)) == 0)
        #expect((try? await PlanChainDemo.named("empty").balance(token: PinnedBase.usdc, owner: me)) == 0)
        #expect((try? await PlanChainDemo.named("sample").ethBalance(me)) == 50_000_000_000_000_000)
        #expect((try? await PlanChainDemo.named(nil).ethBalance(me)) == 50_000_000_000_000_000)
        #expect((try? await PlanChainDemo.named("anything else").ethBalance(me)) == 50_000_000_000_000_000)
    }

    @Test func anotherLanesTestCanMakeItsOwnChain() async throws {
        let mixed = "0xBBBBBbbBBb9cC5e90e3b3Af64bdAF62C37EEFFCb"
        let demo = PlanChainDemo(
            eth: 1,
            balances: [PinnedBase.usdc: 5],
            allowances: [PlanChainDemo.allowanceKey(token: PinnedBase.usdc, spender: mixed): 7],
            calls: [PlanChainDemo.callKey(to: mixed, data: "0xABCDEF01"): "0x01"]
        )
        #expect(PlanChainDemo.allowanceKey(token: PinnedBase.usdc, spender: mixed) == "\(PinnedBase.usdc)|\(morpho)")
        #expect(PlanChainDemo.callKey(to: mixed, data: "0xABCDEF01") == "\(morpho)|0xabcdef01")
        #expect(try await demo.ethBalance(me) == 1)
        #expect(try await demo.balance(token: PinnedBase.usdc, owner: me) == 5)
        #expect(try await demo.balance(token: "0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913", owner: me) == 5) // any letter case
        #expect(try await demo.allowance(token: PinnedBase.usdc, owner: me, spender: morpho) == 7)
        #expect(try await demo.allowance(token: PinnedBase.usdc, owner: me, spender: PinnedBase.router) == 0)
        #expect(try await demo.call(to: morpho, data: "0xabcdef01") == "0x01")
        #expect(try await demo.call(to: morpho, data: "0xabcdef02") == PlanChainDemo.zeroWord)
    }

    @Test func theLiveChainOfAStandInWalletIsTheSampleAndTouchesNothing() async throws {
        // A test process runs on a stand-in wallet (no `-wallet YES`), so `live` is the sample.
        #expect(Features.walletStandIn != nil)
        #expect(try await PlanChain.live.ethBalance(me) == 50_000_000_000_000_000)
        #expect(try await PlanChain.live.balance(token: PinnedBase.usdc, owner: me) == 120_000_000)
        #expect(try await PlanChain.live.allowance(token: PinnedBase.usdc, owner: me, spender: morpho) == 0)
    }
}
