import Foundation
import Testing
@testable import Pantessa

// Squad ios-plan, lane talk: the site's answer, read into a wish (`PlanWire`), and that
// wish in the conversation. No network. The first suites read through two small recipes
// of this file's own, so every refusal is pinned whatever the real recipes do; the last
// ones read through the phone's own recipes (`PlanRecipes`).

private let me = "0x7eca937acc3e65a7f12bf50dba2015e551ab261c"
private let other = "0x1111111111111111111111111111111111111111"
private let morpho = "0xbbbbbbbbbb9cc5e90e3b3af64bdaf62c37eeffcb"
private let typed = "put my idle dollars to work"

private func word(_ hex: String) -> String { String(repeating: "0", count: 64 - hex.count) + hex }

/// This file's "supply": selector, an amount word, the wallet it is for.
private func supplyData(atoms: String = "7270e00", for wallet: String = me) -> String {
    "0x5ac1e5e5" + word(atoms) + word(String(wallet.dropFirst(2)))
}

private func approveData(spender: String = morpho, amount: String = word("7270e00")) -> String {
    "0x095ea7b3" + word(String(spender.dropFirst(2))) + amount
}

/// Two small readers: a wrap on the pinned WETH, and a "supply" that is for the wallet.
private let recipes = PlanWire.Recipes(
    wish: { tx, wallet in
        if tx.to == PinnedBase.weth, tx.data == "0xd0e30db0", let value = StrictASCII.value(tx.value), value.atoms > 0 {
            return PlanWish(verb: .wrap, app: PlanWish.wrapped, token: "ETH", amount: .exact(value.canonical), words: "THE RECIPE'S WORDS")
        }
        if tx.to == morpho, let reader = ABIReader(tx.data), reader.selector == "5ac1e5e5", let args = reader.args,
           args.byteCount == 64, args.address(1) == wallet, let atoms = args.uint(0), StrictASCII.value(tx.value)?.atoms == 0 {
            return PlanWish(verb: .supply, app: "morpho", token: "USDC", amount: .exact(atoms), words: "THE RECIPE'S WORDS")
        }
        return nil
    },
    takes: { _ in true }
)

private func tx(to: String = PinnedBase.weth, data: String? = "0xd0e30db0", value: Any? = "10000000000000000", chainId: Any? = 8453) -> [String: Any] {
    var tx: [String: Any] = ["to": to, "action": "SITE ACTION"]
    if let data { tx["data"] = data }
    if let value { tx["value"] = value }
    if let chainId { tx["chainId"] = chainId }
    return tx
}

private func step(_ tx: [String: Any], label: String = "step") -> [String: Any] {
    ["label": label, "title": "SITE TITLE", "tx": tx]
}

private let approval = step(tx(to: PinnedBase.usdc, data: approveData(), value: "0"), label: "approve")
private let supply = step(tx(to: morpho, data: supplyData(), value: "0"), label: "supply")

private func single(_ tx: [String: Any], _ more: [String: Any] = [:]) -> [String: Any] {
    var object: [String: Any] = ["reply": "SITE REPLY", "txRequest": tx, "guardrails": ["ok": true, "valueUsd": 31, "checks": [Any]()] as [String: Any], "buildPath": "native-wrap"]
    for (key, value) in more { object[key] = value }
    return object
}

private func chain(_ steps: [[String: Any]], _ more: [String: Any] = [:]) -> [String: Any] {
    var object: [String: Any] = ["reply": "SITE REPLY", "txChain": ["summary": "SITE SUMMARY", "steps": steps] as [String: Any], "guardrails": ["ok": true] as [String: Any]]
    for (key, value) in more { object[key] = value }
    return object
}

/// Through real JSON, as the route's answer arrives: a number is an `NSNumber`, a flag a flag.
private func parsed(_ object: [String: Any]) -> [String: Any] {
    let data = try! JSONSerialization.data(withJSONObject: object)
    return try! JSONSerialization.jsonObject(with: data) as! [String: Any]
}

private func wish(_ object: [String: Any], wallet: String? = me, words: String = typed) -> PlanWish? {
    PlanWire.wish(in: parsed(object), wallet: wallet, words: words, recipes: recipes)
}

private func json(_ text: String) -> [String: Any] {
    try! JSONSerialization.jsonObject(with: Data(text.utf8)) as! [String: Any]
}

/// One name for the whole file: `-only-testing:PantessaTests/PlanWireTests` runs it all.
@Suite("Plan wire")
struct PlanWireTests {}

// MARK: - What becomes a wish

extension PlanWireTests {
@Suite("Plan wire: what becomes a wish")
struct Wishes {
    @Test func oneTransactionARecipeReadsIsAWishInThePersonsOwnWords() throws {
        let read = try #require(wish(single(tx())))
        #expect(read.verb == .wrap)
        #expect(read.app == PlanWish.wrapped)
        #expect(read.token == "ETH")
        #expect(read.amount == .exact("10000000000000000"))
        #expect(read.chainId == WalletChain.base)
        // The words are the person's: never the recipe's, never the site's.
        #expect(read.words == typed)
    }

    @Test func theDocumentedWrapAnswerReadsAsItArrives() throws {
        let object = json(#"{"reply":"…","txRequest":{"to":"0x4200000000000000000000000000000000000006","data":"0xd0e30db0","value":"10000000000000000","chainId":8453,"action":"wrap"},"guardrails":{"ok":true,"valueUsd":31,"checks":[]},"buildPath":"native-wrap"}"#)
        #expect(PlanWire.wish(in: object, wallet: me, words: "I want my ETH as WETH", recipes: recipes)?.words == "I want my ETH as WETH")
    }

    @Test func anApprovalAndTheStepAfterItAreOneWishAndTheApprovalIsDropped() throws {
        let read = try #require(wish(chain([approval, supply])))
        #expect(read.verb == .supply)
        #expect(read.app == "morpho")
        #expect(read.amount == .exact("120000000"))
        #expect(read.words == typed)
    }

    @Test func upToFourStepsAreReadWhenAllButOneArePlainExactApprovals() {
        #expect(wish(chain([approval, approval, approval, supply])) != nil)
        #expect(wish(chain([supply])) != nil)
    }

    @Test func nothingOfTheSitesTextOrBytesIsInTheWish() throws {
        let read = try #require(wish(chain([approval, supply])))
        let kept = String(describing: read)
        for theirs in ["SITE", "THE RECIPE'S WORDS", "0x", morpho, "5ac1e5e5", "095ea7b3"] {
            #expect(!kept.contains(theirs), "\(theirs)")
        }
    }

    @Test func theWordsAreTrimmedAndOtherwiseExactlyAsTyped() {
        #expect(wish(single(tx()), words: "  Wrap a little ETH \n")?.words == "Wrap a little ETH")
    }

    @Test func theWalletIsReadStrictlyAndInAnyCase() {
        #expect(wish(chain([approval, supply]), wallet: "0x7eCA937acC3E65a7f12bF50dBA2015E551Ab261c") != nil)
    }

    @Test func anAbsentValueIsNoEthAndAnAbsentGuardrailsReportIsNotARefusal() {
        var supplyNoValue = tx(to: morpho, data: supplyData(), value: nil)
        supplyNoValue["action"] = nil
        #expect(wish(chain([approval, step(supplyNoValue)])) != nil)
        var object = single(tx())
        object["guardrails"] = nil
        #expect(wish(object) != nil)
        #expect(wish(single(tx(), ["blocked": false, "jobId": NSNull()])) != nil)
    }
}

}

// MARK: - What must not

extension PlanWireTests {
@Suite("Plan wire: what must not become a wish")
struct Refusals {
    @Test func noWalletNoWish() {
        #expect(wish(single(tx()), wallet: nil) == nil)
        #expect(wish(single(tx()), wallet: "") == nil)
        #expect(wish(single(tx()), wallet: "0x1234") == nil)
        #expect(wish(single(tx()), wallet: "yfa_1234567890abcdef1234567890abcdef12345678") == nil)
        #expect(wish(single(tx()), wallet: "7eca937acc3e65a7f12bf50dba2015e551ab261c") == nil)
    }

    @Test func aStepForADifferentWalletIsNotAWish() {
        let theirs = step(tx(to: morpho, data: supplyData(for: other), value: "0"))
        #expect(wish(chain([approval, theirs])) == nil)
        // And the same honest chain, read for somebody else's wallet.
        #expect(wish(chain([approval, supply]), wallet: other) == nil)
    }

    @Test(arguments: ["", " ", "\n\t "])
    func nothingTypedNoWish(_ words: String) {
        #expect(wish(single(tx()), words: words) == nil)
    }

    @Test func anyChainButBaseIsRefused() {
        #expect(wish(single(tx(chainId: 1))) == nil)
        #expect(wish(single(tx(chainId: 84530))) == nil)
        #expect(wish(single(tx(chainId: 0))) == nil)
        #expect(wish(single(tx(chainId: -8453))) == nil)
        #expect(wish(chain([approval, step(tx(to: morpho, data: supplyData(), value: "0", chainId: 1))])) == nil)
        // One step of a chain elsewhere is enough.
        #expect(wish(chain([step(tx(to: PinnedBase.usdc, data: approveData(), value: "0", chainId: 1)), supply])) == nil)
    }

    @Test func theChainIdMustBeTheJsonNumber() {
        #expect(wish(single(tx(chainId: "8453"))) == nil)
        #expect(wish(single(tx(chainId: "0x2105"))) == nil)
        #expect(wish(single(tx(chainId: true))) == nil)
        #expect(wish(single(tx(chainId: 8453.5))) == nil)
        #expect(wish(single(tx(chainId: [8453]))) == nil)
        #expect(wish(single(tx(chainId: NSNull()))) == nil)
        #expect(wish(single(tx(chainId: nil))) == nil)
        #expect(PlanWire.wish(in: json(#"{"txRequest":{"to":"0x4200000000000000000000000000000000000006","data":"0xd0e30db0","value":"1","chainId":"8453"}}"#), wallet: me, words: typed, recipes: recipes) == nil)
        #expect(PlanWire.wish(in: json(#"{"txRequest":{"to":"0x4200000000000000000000000000000000000006","data":"0xd0e30db0","value":"1","chainId":8453}}"#), wallet: me, words: typed, recipes: recipes) != nil)
    }

    @Test func aSecondStepThatIsNotAnApprovalIsRefused() {
        let wrap = step(tx())
        let unknown = step(tx(to: PinnedBase.router, data: "0xac9650d8", value: "0"))
        // Two wishes are not one wish.
        #expect(wish(chain([wrap, supply])) == nil)
        #expect(wish(chain([supply, supply])) == nil)
        // A wish and a step nobody reads.
        #expect(wish(chain([approval, supply, unknown])) == nil)
        #expect(wish(chain([unknown, supply])) == nil)
        // A plain send of ETH beside it.
        #expect(wish(chain([supply, step(tx(to: other, data: nil, value: "1"))])) == nil)
    }

    @Test func approvalsAloneAreNotAWish() {
        #expect(wish(chain([approval])) == nil)
        #expect(wish(chain([approval, approval])) == nil)
        #expect(wish(single(tx(to: PinnedBase.usdc, data: approveData(), value: "0"))) == nil)
    }

    @Test func anUnlimitedApprovalIsRefused() {
        let most = String(repeating: "f", count: 64)
        let unlimited = step(tx(to: PinnedBase.usdc, data: approveData(amount: most), value: "0"))
        #expect(wish(chain([unlimited, supply])) == nil)
        // Near the top is unlimited too, and so is an approval of nothing.
        let huge = step(tx(to: PinnedBase.usdc, data: approveData(amount: "0" + String(repeating: "f", count: 63)), value: "0"))
        #expect(wish(chain([huge, supply])) == nil)
        let zero = step(tx(to: PinnedBase.usdc, data: approveData(amount: word("0")), value: "0"))
        #expect(wish(chain([zero, supply])) == nil)
    }

    @Test func anApprovalWithAnythingMoreInItIsRefused() {
        // ETH attached, or bytes after the two words.
        #expect(wish(chain([step(tx(to: PinnedBase.usdc, data: approveData(), value: "1")), supply])) == nil)
        #expect(wish(chain([step(tx(to: PinnedBase.usdc, data: approveData() + word("1"), value: "0")), supply])) == nil)
        // `increaseAllowance`, `permit`, `setApprovalForAll`: not the plain approval.
        #expect(wish(chain([step(tx(to: PinnedBase.usdc, data: "0x39509351" + String(approveData().dropFirst(10)), value: "0")), supply])) == nil)
        #expect(wish(chain([step(tx(to: PinnedBase.usdc, data: "0xa22cb465" + String(approveData().dropFirst(10)), value: "0")), supply])) == nil)
    }

    @Test(arguments: ["orderRequest", "voteRequest", "voteProposal", "jobId", "jobToken", "plan", "ticket", "dcaArm",
                      "spotGuardArm", "guardianPolicyId", "card", "clarify", "connectWallet", "connectAsk", "signInGate",
                      "rateGate", "planGate"])
    func anythingElseToSignOrAnswerBesideItIsRefused(_ key: String) {
        #expect(wish(single(tx(), [key: ["protocol": "cow"]])) == nil)
        #expect(wish(single(tx(), [key: "x"])) == nil)
        #expect(wish(single(tx(), [key: true])) == nil)
        #expect(wish(single(tx(), [key: ""])) == nil)
        #expect(wish(chain([approval, supply], [key: 1])) == nil)
        // Absent, null or false is not "beside it".
        #expect(wish(single(tx(), [key: NSNull()])) != nil)
        #expect(wish(single(tx(), [key: false])) != nil)
    }

    @Test func aPaidPlanWaitingForSignaturesIsRefused() {
        #expect(wish(single(tx(), ["phase": "awaiting-signatures"])) == nil)
    }

    @Test func aBlockedAnswerIsRefused() {
        #expect(wish(single(tx(), ["blocked": true])) == nil)
        #expect(wish(single(tx(), ["blocked": "yes"])) == nil)
        #expect(wish(single(tx(), ["blocked": 1])) == nil)
    }

    @Test func theSitesOwnChecksMustHavePassedWhenItSentThem() {
        #expect(wish(single(tx(), ["guardrails": ["ok": false]])) == nil)
        #expect(wish(single(tx(), ["guardrails": ["ok": "true"]])) == nil)
        #expect(wish(single(tx(), ["guardrails": ["ok": 1]])) == nil)
        #expect(wish(single(tx(), ["guardrails": ["valueUsd": 5]])) == nil)
        #expect(wish(single(tx(), ["guardrails": "ok"])) == nil)
        #expect(wish(single(tx(), ["guardrails": true])) == nil)
    }

    @Test func fiveStepsAreRefusedAndSoIsNone() {
        #expect(wish(chain([approval, approval, approval, approval, supply])) == nil)
        #expect(wish(chain([])) == nil)
    }

    @Test(arguments: ["010000000000000000", "00", "١٠", "１０", "10 ", " 10", "+10", "-10", "1e16", "1.0", "0x2386f26fc10000", "",
                      "100000000000000000000000000000000000000000"])
    func aValueThatIsNotCanonicalAsciiDigitsIsRefused(_ value: String) {
        #expect(wish(single(tx(value: value))) == nil)
    }

    @Test func aValueThatIsNotAStringIsRefused() {
        #expect(wish(single(tx(value: 10000000000000000))) == nil)
        #expect(wish(single(tx(value: true))) == nil)
        #expect(wish(single(tx(value: NSNull()))) == nil)
        #expect(wish(single(tx(value: ["10"]))) == nil)
    }

    @Test(arguments: ["d0e30db0", "0xd0e30db", "0xd0e30dbg", "0x d0e30db0", "０ｘd0e30db0", "0xd0e30db0\n"])
    func dataThatIsNotPlainHexBytesIsRefused(_ data: String) {
        #expect(wish(single(tx(data: data))) == nil)
    }

    @Test func dataThatIsNotAStringIsRefused() {
        var bad = tx()
        bad["data"] = NSNull()
        #expect(wish(single(bad)) == nil)
        bad["data"] = 0
        #expect(wish(single(bad)) == nil)
    }

    @Test(arguments: ["", "0x42", "4200000000000000000000000000000000000006", "0x420000000000000000000000000000000000000g",
                      "0x42000000000000000000000000000000000000060", "weth.eth"])
    func aToThatIsNotAnAddressIsRefused(_ to: String) {
        #expect(wish(single(tx(to: to))) == nil)
    }

    @Test func aMissingFieldIsRefused() {
        var noTo = tx()
        noTo["to"] = nil
        #expect(wish(single(noTo)) == nil)
        #expect(wish(chain([["label": "wrap", "title": "t"]])) == nil)
        #expect(wish(["reply": "x", "txChain": ["summary": "s"]]) == nil)
        #expect(wish(["reply": "x"]) == nil)
        #expect(wish([:]) == nil)
    }

    @Test func anUnknownShapeIsRefused() {
        // A key the phone does not know, in the transaction, the step or the chain.
        var gas = tx()
        gas["gas"] = "21000"
        #expect(wish(single(gas)) == nil)
        var from = tx()
        from["from"] = other
        #expect(wish(single(from)) == nil)
        var odd = step(tx())
        odd["then"] = "more"
        #expect(wish(chain([odd])) == nil)
        #expect(wish(["txChain": ["summary": "s", "steps": [step(tx())], "next": 1] as [String: Any]]) == nil)
        // A step the site says it will rebuild later is not the step that was read.
        #expect(wish(["txChain": ["summary": "s", "steps": [approval, supply], "refresh": ["kind": "uniswap-swap", "stepIndex": 1]] as [String: Any]]) == nil)
        // Both at once, or the wrong kind of thing under the key.
        var both = single(tx())
        both["txChain"] = ["summary": "s", "steps": [step(tx())]] as [String: Any]
        #expect(wish(both) == nil)
        #expect(wish(["txRequest": [tx()]]) == nil)
        #expect(wish(["txRequest": "0xd0e30db0"]) == nil)
        #expect(wish(["txChain": [step(tx())]]) == nil)
        #expect(wish(["txChain": ["steps": ["wrap"]] as [String: Any]]) == nil)
        #expect(wish(["txChain": ["steps": [step(tx())] + [NSNull()]] as [String: Any]]) == nil)
    }

    @Test func aWishNoRecipeOfThePhoneTakesIsRefused() {
        let none = PlanWire.Recipes(wish: recipes.wish, takes: { _ in false })
        #expect(PlanWire.wish(in: parsed(single(tx())), wallet: me, words: typed, recipes: none) == nil)
        // A wish for another chain, whatever read it.
        let elsewhere = PlanWire.Recipes(wish: { tx, wallet in
            var wish = recipes.wish(tx, wallet)
            wish?.chainId = 1
            return wish
        }, takes: { _ in true })
        #expect(PlanWire.wish(in: parsed(single(tx())), wallet: me, words: typed, recipes: elsewhere) == nil)
    }
}
}
