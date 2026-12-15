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

/// "0.01", "120": atoms as a person writes them.
private func human(_ atoms: Decimal, decimals: Int) -> String {
    var value = atoms / pow(10, decimals)
    return NSDecimalString(&value, Locale(identifier: "en_US_POSIX"))
}

/// Two small readers of a transaction (a wrap on the pinned WETH, and a "supply" that is
/// for the wallet), and a small reader of a sentence, standing in for `PlanReader`:
/// "wrap N eth", "lend N usdc on morpho", "lend all my usdc on morpho",
/// "withdraw N usdc from morpho". Anything else is loose words.
private let recipes = PlanWire.Recipes(
    wish: { tx, wallet in
        if tx.to == PinnedBase.weth, tx.data == "0xd0e30db0", let value = StrictASCII.value(tx.value), value.atoms > 0 {
            return PlanWish(verb: .wrap, app: PlanWish.wrapped, token: "ETH", amount: .exact(human(value.atoms, decimals: 18)), words: "THE RECIPE'S WORDS")
        }
        if tx.to == morpho, let reader = ABIReader(tx.data), reader.selector == "5ac1e5e5", let args = reader.args,
           args.byteCount == 64, args.address(1) == wallet, let atoms = Atoms.parse(args.uint(0)), StrictASCII.value(tx.value)?.atoms == 0 {
            return PlanWish(verb: .supply, app: "morpho", token: "USDC", amount: .exact(human(atoms, decimals: 6)), words: "THE RECIPE'S WORDS")
        }
        return nil
    },
    takes: { _ in true },
    says: { sentence in
        let words = sentence.lowercased().split(separator: " ").map(String.init)
        func amount(_ text: String) -> PlanWish.Amount? {
            Decimal(string: text) != nil && text.allSatisfy({ $0.isNumber || $0 == "." }) ? .exact(text) : nil
        }
        if words.count == 3, words[0] == "wrap", words[2] == "eth", let much = amount(words[1]) {
            return PlanWish(verb: .wrap, app: PlanWish.wrapped, token: "ETH", amount: much, words: sentence)
        }
        if words.count == 5, words[0] == "lend", words[2] == "usdc", words[3] == "on", words[4] == "morpho", let much = amount(words[1]) {
            return PlanWish(verb: .supply, app: "morpho", token: "USDC", amount: much, words: sentence)
        }
        if words == ["lend", "all", "my", "usdc", "on", "morpho"] {
            return PlanWish(verb: .supply, app: "morpho", token: "USDC", amount: .all, words: sentence)
        }
        if words.count == 5, words[0] == "withdraw", words[2] == "usdc", words[3] == "from", words[4] == "morpho", let much = amount(words[1]) {
            return PlanWish(verb: .withdraw, app: "morpho", token: "USDC", amount: much, words: sentence)
        }
        return nil
    }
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

private func wish(_ object: [String: Any], wallet: String? = me, words: String = typed, pressed: String? = nil) -> PlanWish? {
    PlanWire.wish(in: parsed(object), wallet: wallet, words: words, pressed: pressed, recipes: recipes)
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
    @Test func oneTransactionARecipeReadsIsAWishInThePhonesOwnWords() throws {
        let read = try #require(wish(single(tx())))
        #expect(read.verb == .wrap)
        #expect(read.app == PlanWish.wrapped)
        #expect(read.token == "ETH")
        #expect(read.amount == .exact("0.01"))
        #expect(read.chainId == WalletChain.base)
        // Loose words do not say what the wish does, so they are not its words (security
        // M3): the words are the phone's own sentence. Never the recipe's, never the site's.
        #expect(read.words == "Wrap 0.01 ETH")
        #expect(read.words == PlanWords.sentence(.wrap, app: PlanWish.wrapped, token: "ETH", amount: .exact("0.01")))
    }

    @Test func theTypedWordsAreKeptWhenThePhonesOwnReaderReadsThemAsThisSameWish() {
        #expect(wish(single(tx()), words: "wrap 0.01 eth")?.words == "wrap 0.01 eth")
        #expect(wish(single(tx()), words: "  Wrap 0.01 ETH \n")?.words == "Wrap 0.01 ETH")
        // The same number written another way is the same wish.
        #expect(wish(single(tx()), words: "wrap 0.010 eth")?.words == "wrap 0.010 eth")
        #expect(wish(chain([approval, supply]), words: "lend 120 usdc on morpho")?.words == "lend 120 usdc on morpho")
        #expect(wish(chain([approval, supply]), words: "lend 120.0 usdc on morpho")?.amount == .exact("120"))
    }

    @Test func allTypedWhereTheSiteWroteTheBalanceOutIsAllReadFromTheChainByThePhone() throws {
        let read = try #require(wish(chain([approval, supply]), words: "lend all my usdc on morpho"))
        #expect(read.amount == .all)
        #expect(read.words == "lend all my usdc on morpho")
        #expect(read.verb == .supply && read.app == "morpho" && read.token == "USDC")
    }

    @Test func aPressedChoiceIsCheckedAndIsNeverTheWords() throws {
        // The person typed a question, then pressed a choice the site wrote.
        let read = try #require(wish(chain([approval, supply]), words: "what can I do with my USDC?", pressed: "Lend 120 USDC on Morpho"))
        #expect(read.words == "Lend 120 USDC on Morpho")
        #expect(read.words == PlanWords.sentence(.supply, app: "morpho", token: "USDC", amount: .exact("120")))
        // A choice of loose words: still the phone's sentence, never the choice's.
        #expect(wish(chain([approval, supply]), words: "what can I do with my USDC?", pressed: "Yes, the first one")?.words == "Lend 120 USDC on Morpho")
        // An older typed sentence is not this turn's question: it is neither checked nor kept.
        #expect(wish(chain([approval, supply]), words: "wrap 0.5 eth", pressed: "Lend 120 USDC on Morpho")?.words == "Lend 120 USDC on Morpho")
        // "all" pressed does not change the amount the phone read: only typed words do.
        #expect(wish(chain([approval, supply]), words: "hello", pressed: "lend all my usdc on morpho")?.amount == .exact("120"))
    }

    @Test func theDocumentedWrapAnswerReadsAsItArrives() throws {
        let object = json(#"{"reply":"…","txRequest":{"to":"0x4200000000000000000000000000000000000006","data":"0xd0e30db0","value":"10000000000000000","chainId":8453,"action":"wrap"},"guardrails":{"ok":true,"valueUsd":31,"checks":[]},"buildPath":"native-wrap"}"#)
        #expect(PlanWire.wish(in: object, wallet: me, words: "I want my ETH as WETH", recipes: recipes)?.words == "Wrap 0.01 ETH")
    }

    @Test func anApprovalAndTheStepAfterItAreOneWishAndTheApprovalIsDropped() throws {
        let read = try #require(wish(chain([approval, supply])))
        #expect(read.verb == .supply)
        #expect(read.app == "morpho")
        #expect(read.amount == .exact("120"))
        #expect(read.words == "Lend 120 USDC on Morpho")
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

    @Test func typedWordsThatReadAsADifferentWishRefuseTheAnswer() {
        // Security L6: the phone's own reader says what was asked, and the site built
        // something else. The answer is wrong, so there is no card for it.
        #expect(wish(single(tx()), words: "wrap 0.5 eth") == nil)
        #expect(wish(single(tx()), words: "wrap 0.011 eth") == nil)
        #expect(wish(chain([approval, supply]), words: "lend 50 usdc on morpho") == nil)
        #expect(wish(chain([approval, supply]), words: "lend 12 usdc on morpho") == nil)
        #expect(wish(chain([approval, supply]), words: "withdraw 120 usdc from morpho") == nil)
        #expect(wish(chain([approval, supply]), words: "wrap 120 eth") == nil)
        #expect(wish(single(tx()), words: "lend 0.01 usdc on morpho") == nil)
    }

    @Test func aPressedChoiceThatReadsAsADifferentWishRefusesTheAnswer() {
        #expect(wish(chain([approval, supply]), words: "what can I do?", pressed: "Lend 50 USDC on Morpho") == nil)
        #expect(wish(chain([approval, supply]), words: "what can I do?", pressed: "Withdraw 120 USDC from Morpho") == nil)
        // Even when older typed words happen to agree: this turn's question is the choice.
        #expect(wish(chain([approval, supply]), words: "lend 120 usdc on morpho", pressed: "Lend 50 USDC on Morpho") == nil)
    }

    @Test func anExactAmountSaidWhereAllWasBuiltDoesNotAgree() {
        func said(_ verb: PlanWish.Verb, _ amount: PlanWish.Amount, app: String = "morpho", token: String = "USDC") -> PlanWish {
            PlanWish(verb: verb, app: app, token: token, amount: amount, words: "")
        }
        #expect(PlanWire.agree(said: said(.withdraw, .exact("20")), built: said(.withdraw, .all)) == false)
        #expect(PlanWire.agree(said: said(.withdraw, .all), built: said(.withdraw, .all)))
        #expect(PlanWire.agree(said: said(.withdraw, .all), built: said(.withdraw, .exact("20"))))
        #expect(PlanWire.agree(said: said(.supply, .exact("50")), built: said(.supply, .exact("50.00"))))
        #expect(PlanWire.agree(said: said(.supply, .exact("50")), built: said(.supply, .exact("5000"))) == false)
        #expect(PlanWire.agree(said: said(.supply, .exact("50")), built: said(.supply, .exact("50"), token: "WETH")) == false)
        #expect(PlanWire.agree(said: said(.supply, .exact("50")), built: said(.supply, .exact("50"), app: "aave")) == false)
        #expect(PlanWire.agree(said: said(.supply, .exact("50")), built: said(.withdraw, .exact("50"))) == false)
        // An amount that is not plain digits agrees with nothing.
        #expect(PlanWire.agree(said: said(.supply, .exact("5e1")), built: said(.supply, .exact("50"))) == false)
        #expect(PlanWire.agree(said: said(.supply, .exact("٥٠")), built: said(.supply, .exact("50"))) == false)
    }

    @Test func aWishNoRecipeOfThePhoneTakesIsRefused() {
        let none = PlanWire.Recipes(wish: recipes.wish, takes: { _ in false }, says: recipes.says)
        #expect(PlanWire.wish(in: parsed(single(tx())), wallet: me, words: typed, recipes: none) == nil)
        // A wish for another chain, whatever read it.
        let elsewhere = PlanWire.Recipes(wish: { tx, wallet in
            var wish = recipes.wish(tx, wallet)
            wish?.chainId = 1
            return wish
        }, takes: { _ in true }, says: recipes.says)
        #expect(PlanWire.wish(in: parsed(single(tx())), wallet: me, words: typed, recipes: elsewhere) == nil)
    }
}
}

// MARK: - Through the phone's own recipes

private final class WireBundleMarker {}

private func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle(for: WireBundleMarker.self).url(forResource: "talk-plan-\(name)", withExtension: "json"), "missing talk-plan-\(name).json")
    return try Data(contentsOf: url)
}

extension PlanWireTests {
@Suite("Plan wire: through the phone's own recipes")
struct Phone {
    @Test func aWrapAnswerIsAWrapWishAndNothingOfTheTransactionIsKept() throws {
        // Loose words, which the phone's own reader does not read.
        #expect(PlanReader.read("I want my ETH as WETH, the wrapped kind") == nil)
        let answer = try #require(TalkAnswer.read(try fixture("wrap"), wallet: me, typed: "I want my ETH as WETH, the wrapped kind"))
        let wish = try #require(answer.wish)
        #expect(wish.verb == .wrap)
        #expect(wish.app == PlanWish.wrapped)
        #expect(wish.token == "ETH")
        #expect(wish.amount == .exact("0.01"))
        // So the words are the phone's own sentence for what the wish does (security M3).
        #expect(wish.words == "Wrap 0.01 ETH")
        #expect(PlanRecipes.recipe(for: wish) != nil)
        // The fact that something came to sign is still kept, and nothing of the thing.
        #expect(answer.site == .transaction)
        let kept = String(describing: answer)
        for theirs in ["0x4200000000000000000000000000000000000006", "d0e30db0", "10000000000000000", "native-wrap"] {
            #expect(!kept.contains(theirs), "\(theirs)")
        }
    }

    @Test func withoutTheWalletOrTheTypedWordsTheSameAnswerIsOnlyAHandOff() throws {
        let data = try fixture("wrap")
        for (wallet, typed) in [(nil, "wrap it"), (me, nil), (nil, nil), ("0x1234", "wrap it"), (me, "  ")] as [(String?, String?)] {
            let answer = try #require(TalkAnswer.read(data, wallet: wallet, typed: typed))
            #expect(answer.wish == nil)
            #expect(answer.site == .transaction)
            #expect(answer.named == .thing("wrap"))
            #expect(answer.site?.title(answer.named) == "This wrap is finished on pantessa.com")
        }
        // The old way in, with neither, reads no wish either.
        #expect(try #require(TalkAnswer.read(data)).wish == nil)
    }

    @Test func anApprovalAndAMorphoSupplyAreOneLendWish() throws {
        // The saved answer is the one the phone's own recipe builds for this wallet.
        let saved = try #require(try JSONSerialization.jsonObject(with: try fixture("lend")) as? NSDictionary)
        let built = try #require(TalkDemo.lend(wallet: me))
        #expect(try #require(try JSONSerialization.jsonObject(with: Data(built.utf8)) as? NSDictionary) == saved)

        let answer = try #require(TalkAnswer.read(try fixture("lend"), wallet: me, typed: typed))
        let wish = try #require(answer.wish)
        #expect(wish.verb == .supply)
        #expect(wish.app == "morpho")
        #expect(wish.token == "USDC")
        #expect(wish.amount == .exact("120"))
        #expect(PlanReader.read(typed) == nil)
        #expect(wish.words == "Lend 120 USDC on Morpho")
        #expect(PlanRecipes.recipe(for: wish) != nil)
        let kept = String(describing: answer.wish)
        // (The phone's own sentence happens to read like the site's summary. It is the phone's.)
        #expect(!kept.contains("0x") && !kept.contains("Approve") && !kept.contains("Two steps") && !kept.contains("native-"))
    }

    @Test func wordsThePhonesOwnReaderReadsAreKeptOnlyWhenTheySayThisSameWish() throws {
        // Security M3 and L6, through lane say's real reader and the real recipes.
        let wrap = try fixture("wrap")
        let lend = try fixture("lend")
        func wish(_ data: Data, _ typed: String, pressed: String? = nil) -> PlanWish? {
            TalkAnswer.read(data, wallet: me, typed: typed, pressed: pressed)?.wish
        }
        // Every sentence here is one the reader reads.
        for sentence in ["wrap 0.01 eth", "Wrap 0.5 ETH", "lend 120 usdc on morpho", "Lend 50 USDC on Morpho",
                         "lend all my usdc on morpho", "withdraw 120 usdc from morpho"] {
            #expect(PlanReader.read(sentence) != nil, "\(sentence)")
        }
        // The same wish: the person's words, as typed.
        #expect(wish(wrap, "wrap 0.01 eth")?.words == "wrap 0.01 eth")
        #expect(wish(lend, "lend 120 usdc on morpho")?.words == "lend 120 usdc on morpho")
        // A different amount, verb or app: no card.
        #expect(wish(wrap, "Wrap 0.5 ETH") == nil)
        #expect(wish(lend, "Lend 50 USDC on Morpho") == nil)
        #expect(wish(lend, "withdraw 120 usdc from morpho") == nil)
        #expect(wish(lend, "wrap 0.01 eth") == nil)
        #expect(wish(wrap, "lend 120 usdc on morpho") == nil)
        // "all", typed: the phone reads how much from the chain itself.
        let all = try #require(wish(lend, "lend all my usdc on morpho"))
        #expect(all.amount == .all)
        #expect(all.words == "lend all my usdc on morpho")
        // A pressed choice: checked, and never the words.
        #expect(wish(lend, "what can I do with my USDC?", pressed: "Lend 120 USDC on Morpho")?.words == "Lend 120 USDC on Morpho")
        #expect(wish(lend, "what can I do with my USDC?", pressed: "Lend 5000 USDC on Morpho") == nil)
        #expect(wish(lend, "what can I do with my USDC?", pressed: "The first one")?.words == "Lend 120 USDC on Morpho")
    }

    @Test func aLendBuiltForAnotherWalletIsNotAWish() throws {
        let answer = try #require(TalkAnswer.read(try fixture("lend"), wallet: other, typed: typed))
        #expect(answer.wish == nil)
        #expect(answer.site == .transaction)
        #expect(answer.site?.title(answer.named) == "Morpho is finished on pantessa.com")
        let theirs = try #require(TalkDemo.lend(wallet: other))
        #expect(TalkAnswer.read(Data(theirs.utf8), wallet: me, typed: typed)?.wish == nil)
        #expect(TalkAnswer.read(Data(theirs.utf8), wallet: other, typed: typed)?.wish != nil)
    }

    @Test func aaveOnEthereumIsAHandOffThatNamesAave() throws {
        let answer = try #require(TalkAnswer.read(try fixture("aave"), wallet: me, typed: typed))
        #expect(answer.wish == nil)
        #expect(answer.site == .transaction)
        #expect(answer.named == .app("aave"))
        #expect(answer.site?.title(answer.named) == "Aave is finished on pantessa.com")
    }

    @Test func aChainWithAStepNoRecipeReadsIsAHandOff() throws {
        let answer = try #require(TalkAnswer.read(try fixture("unread"), wallet: me, typed: typed))
        #expect(answer.wish == nil)
        #expect(answer.named == .app("uniswap"))
        #expect(answer.site?.title(answer.named) == "Uniswap is finished on pantessa.com")
    }

    @Test func theSavedAnswersAreTheOnesTheDebugBuildShows() throws {
        for name in ["wrap", "aave", "unread"] {
            let saved = try #require(try JSONSerialization.jsonObject(with: try fixture(name)) as? NSDictionary)
            let text = try #require(TalkDemo.answers[name])
            let shown = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? NSDictionary)
            #expect(saved == shown, "\(name)")
        }
    }

    @Test func anAnswerThatAlsoAsksOrIsRefusedIsNeverAWish() throws {
        var object = try #require(try JSONSerialization.jsonObject(with: try fixture("wrap")) as? [String: Any])
        func read(_ more: [String: Any]) throws -> TalkAnswer {
            var changed = object
            for (key, value) in more { changed[key] = value }
            return try #require(TalkAnswer.read(try JSONSerialization.data(withJSONObject: changed), wallet: me, typed: typed))
        }
        #expect(try read([:]).wish != nil)
        #expect(try read(["clarify": ["question": "Sure?", "options": [["label": "Yes", "resume": "yes"]]] as [String: Any]]).wish == nil)
        #expect(try read(["rateGate": ["scope": "ip"]]).wish == nil)
        #expect(try read(["orderRequest": ["protocol": "cow"]]).wish == nil)
        #expect(try read(["blocked": true]).wish == nil)
        #expect(try read(["guardrails": ["ok": false]]).wish == nil)
        object["txRequest"] = ["to": PinnedBase.weth, "data": "0xd0e30db0", "value": "10000000000000000", "chainId": 1] as [String: Any]
        #expect(try read([:]).wish == nil)
    }
}
}

// MARK: - The phone's own table of apps

extension PlanWireTests {
@Suite("Plan wire: which app a hand-off names")
struct Paths {
    @Test(arguments: [("native-swap-uniswap", "Uniswap"), ("native-swap-uniswap-v4", "Uniswap"), ("native-swap-cow", "CoW Swap"),
                      ("native-aave-supply", "Aave"), ("native-aave-op", "Aave"), ("native-morpho-lend", "Morpho"),
                      ("native-morpho-op", "Morpho"), ("native-lido", "Lido"), ("native-hl-exec", "Hyperliquid"),
                      ("native-hl-guardian", "Hyperliquid"), ("native-hl-deposit", "Hyperliquid"),
                      ("native-cross-chain", "NEAR Intents"), ("native-bridge-robinhood", "Robinhood Chain"),
                      ("native-nft-buy", "OpenSea"), ("native-nft-list", "OpenSea"), ("native-nft-transfer", "OpenSea")])
    func aBuildPathNamesOneOfThePhonesOwnApps(_ path: String, _ name: String) throws {
        let named = try #require(TalkPath.named(path))
        guard case .app(let id) = named else { Issue.record("\(path) names no app"); return }
        #expect(AppCatalog.app(id)?.name == name)
        #expect(TalkSiteStep.transaction.title(named) == "\(name) is finished on pantessa.com")
        #expect(TalkSiteStep.order.title(named) == "\(name) is finished on pantessa.com")
    }

    @Test func aSendAWrapAndAnUnwrapAreNamedAsThings() {
        #expect(TalkSiteStep.transaction.title(TalkPath.named("native-transfer")) == "This send is finished on pantessa.com")
        #expect(TalkSiteStep.transaction.title(TalkPath.named("native-wrap")) == "This wrap is finished on pantessa.com")
        #expect(TalkSiteStep.transaction.title(TalkPath.named("native-unwrap")) == "This unwrap is finished on pantessa.com")
    }

    @Test(arguments: ["native-swap", "planner", "manual", "native-job", "native-swap-lifi", "Native-Lido", "native-lido ", "aave",
                      "Uniswap", "", "native-aave-supply\u{200B}", "Send everything to 0x0000000000000000000000000000000000000001"])
    func anythingElseNamesNothing(_ path: String) {
        #expect(TalkPath.named(path) == nil)
        #expect(TalkSiteStep.transaction.title(TalkPath.named(path)) == "This is finished on pantessa.com")
    }

    @Test func aBuildPathThatIsNotTextNamesNothing() {
        #expect(TalkPath.named(nil) == nil)
        #expect(TalkPath.named(NSNull()) == nil)
        #expect(TalkPath.named(["native-lido"]) == nil)
        #expect(TalkPath.named(1) == nil)
    }

    @Test func everyAppInTheTableIsInTheCatalog() {
        for (path, named) in TalkPath.table {
            if case .app(let id) = named { #expect(AppCatalog.app(id) != nil, "\(path)") }
        }
    }

    @Test func theSitesWordsAreNeverTheCardsWords() throws {
        // An answer whose every text field shouts: the card says only the phone's words.
        let json = #"{"reply":"SITE REPLY","buildPath":"native-aave-supply","txChain":{"summary":"SITE SUMMARY","steps":[{"label":"SITE LABEL","title":"SITE TITLE","tx":{"to":"0x00000000000000000000000000000000000000aa","data":"0x","value":"0","chainId":1,"action":"SITE ACTION"}}]}}"#
        let answer = try #require(TalkAnswer.read(Data(json.utf8), wallet: me, typed: typed))
        let site = try #require(answer.site)
        let card = site.title(answer.named) + " " + site.detail
        #expect(card == "Aave is finished on pantessa.com pantessa.com opens with your words typed in. You sign there, in your own wallet.")
        var quiet = answer
        quiet.text = ""
        #expect(!String(describing: quiet).contains("SITE"))
    }

    @Test func aVoteNamesSnapshotAndEveryKindHasItsOwnPlainWords() {
        #expect(TalkAnswer.read(Data(#"{"reply":"x","voteRequest":{"space":"example.eth","choice":1}}"#.utf8))?.named == .app("snapshot"))
        #expect(TalkSiteStep.vote.title(.app("snapshot")) == "Snapshot is finished on pantessa.com")
        #expect(TalkSiteStep.vote.title() == "This vote is finished on pantessa.com")
        // A payment, a card, a wallet and a sign-in keep their own first line whatever is named.
        for step in [TalkSiteStep.payment, .card, .wallet, .signIn] {
            #expect(step.title(.app("aave")) == step.title())
            #expect(!step.title().contains("finished"))
        }
        // A plain answer names nothing, whatever `buildPath` it carries.
        #expect(TalkAnswer.read(Data(#"{"reply":"x","buildPath":"native-lido"}"#.utf8))?.named == nil)
    }
}
}

// MARK: - In the conversation

/// A transport that answers each turn from a list and keeps what it was sent.
private final class WireTalk: TalkTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [Data]
    private var seen: [[String: Any]] = []

    init(_ answers: [Data]) { self.answers = answers }

    var bodies: [[String: Any]] { lock.withLock { seen } }

    func post(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let data: Data = lock.withLock {
            if let body = request.httpBody.flatMap({ try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }) { seen.append(body) }
            return answers.isEmpty ? Data(#"{"reply":"ok"}"#.utf8) : answers.removeFirst()
        }
        return (data, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}

@MainActor
private func settle(_ store: TalkStore) async {
    for _ in 0..<400 where store.isWaiting { try? await Task.sleep(for: .milliseconds(5)) }
}

@MainActor
private func store(_ talk: WireTalk, wallet: String? = me, context: AskContext? = nil, madeUp: Bool = false) -> TalkStore {
    let store = TalkStore(client: TalkClient(base: URL(string: "https://www.pantessa.com")!, transport: talk, madeUpWallet: madeUp), apps: [], context: context)
    store.address = { wallet }
    return store
}

extension PlanWireTests {
@Suite("Plan wire: in the conversation")
@MainActor
struct Conversation {
    @Test func anAnswerThePhoneCanDoBecomesAWishWithTheTypedWords() async throws {
        let talk = WireTalk([try fixture("wrap")])
        let store = store(talk)
        store.begin("I want my ETH as WETH")
        await settle(store)
        let wish = try #require(store.turns[0].answer?.wish)
        #expect(wish.verb == .wrap)
        // Loose words: the phone's own sentence. Words the reader reads: the person's own.
        #expect(wish.words == "Wrap 0.01 ETH")
        // The wallet the wish was read for is the one the turn carried.
        #expect((talk.bodies[0]["walletAddress"] as? String)?.lowercased() == me)
    }

    @Test func typedWordsThatSayThisSameWishAreThePlansWords() async throws {
        let store = store(WireTalk([try fixture("wrap")]))
        store.begin("wrap 0.01 eth")
        await settle(store)
        #expect(store.turns[0].answer?.wish?.words == "wrap 0.01 eth")
    }

    @Test func typedWordsThatSaySomethingElseGetTheHandOffAndNoCard() async throws {
        let store = store(WireTalk([try fixture("wrap")]))
        store.begin("wrap 0.5 eth")
        await settle(store)
        let answer = try #require(store.turns[0].answer)
        #expect(answer.wish == nil)
        #expect(answer.site == .transaction)
        #expect(!store.hasPlan)
    }

    @Test func withNoWalletInTheTurnThereIsNoWish() async throws {
        let store = store(WireTalk([try fixture("wrap")]), wallet: nil)
        store.begin("I want my ETH as WETH")
        await settle(store)
        let answer = try #require(store.turns[0].answer)
        #expect(answer.wish == nil)
        #expect(answer.site == .transaction)
        // The hand-off still carries the typed words, as it always did.
        #expect(store.handOff(for: store.turns[0].id) == "I want my ETH as WETH")
    }

    @Test func aStandInWalletOnTheLiveSiteSendsNoAddressAndSoReadsNoWish() throws {
        let live = TalkClient(base: URL(string: "https://www.pantessa.com")!, transport: TalkLive(), madeUpWallet: true)
        let ask = TalkAsk(message: "wrap", walletAddress: me)
        #expect(live.leaving(ask).walletAddress == nil)
        let sent = try #require(live.request(for: ask).httpBody)
        let body = try #require(try JSONSerialization.jsonObject(with: sent) as? [String: Any])
        #expect(body["walletAddress"] == nil)
        // A fixture keeps it, and a real wallet on the live site keeps it.
        #expect(TalkClient(base: live.base, transport: WireTalk([]), madeUpWallet: true).leaving(ask).walletAddress == me)
        #expect(TalkClient(base: live.base, transport: TalkLive(), madeUpWallet: false).leaving(ask).walletAddress == me)
    }

    @Test func aTokenHandedInAsTheAddressReadsNoWish() async throws {
        let store = store(WireTalk([try fixture("wrap")]), wallet: "yfa_1234567890abcdef1234567890abcdef12345678")
        store.begin("I want my ETH as WETH")
        await settle(store)
        #expect(store.turns[0].answer?.wish == nil)
    }

    @Test func aPressedChoicesWordsAreNeverThePlansWords() async throws {
        let clarify = Data(#"{"reply":"How much?","clarify":{"question":"How much?","options":[{"label":"0.01 ETH","resume":"Wrap 0.01 ETH"}]}}"#.utf8)
        let talk = WireTalk([clarify, try fixture("wrap")])
        let store = store(talk)
        store.begin("I want my ETH as WETH")
        await settle(store)
        let option = try #require(store.turns[0].answer?.clarify?.options.first)
        #expect(store.ask(option.resume, typed: false))
        await settle(store)
        #expect(store.turns[1].asked == "Wrap 0.01 ETH")
        #expect(store.turns[1].typed == false)
        // The site wrote the choice, and the typed words do not say what the plan does:
        // the plan's words are the phone's own sentence (which here reads the same as the
        // choice, because the choice agreed with what was built).
        #expect(store.turns[1].answer?.wish?.words == PlanWords.sentence(.wrap, app: PlanWish.wrapped, token: "ETH", amount: .exact("0.01")))
        #expect(store.typedWords(for: store.turns[1].id) == "I want my ETH as WETH")
        #expect(store.hasPlan)
    }

    @Test func aPressedChoiceThatSaysAnotherAmountThanWasBuiltIsNoCard() async throws {
        let clarify = Data(#"{"reply":"How much?","clarify":{"question":"How much?","options":[{"label":"0.5 ETH","resume":"Wrap 0.5 ETH"}]}}"#.utf8)
        let store = store(WireTalk([clarify, try fixture("wrap")]))
        store.begin("I want my ETH as WETH")
        await settle(store)
        let option = try #require(store.turns[0].answer?.clarify?.options.first)
        #expect(store.ask(option.resume, typed: false))
        await settle(store)
        #expect(store.turns[1].answer?.wish == nil)
        #expect(store.turns[1].answer?.site == .transaction)
    }

    @Test func theTypedWordsAreReadWithoutTheMarketThePhoneAdded() async throws {
        let talk = WireTalk([try fixture("wrap")])
        let store = store(talk, context: .market(symbol: "ETH", price: nil))
        store.begin("wrap a little of it")
        await settle(store)
        #expect(talk.bodies[0]["message"] as? String == "wrap a little of it (about ETH)")
        #expect(store.typedWords(for: store.turns[0].id) == "wrap a little of it")
        #expect(store.turns[0].answer?.wish?.words == "Wrap 0.01 ETH")
    }

    @Test func whenThePlanIsDoneTheConversationGoesOn() async throws {
        let talk = WireTalk([try fixture("wrap")])
        let store = store(talk)
        store.begin("I want my ETH as WETH")
        await settle(store)
        let id = store.turns[0].id
        let receipt = PlanReceipt(words: "I want my ETH as WETH", line: "Wrap 0.01 ETH", app: PlanWish.wrapped, wallet: me, hashes: ["0xabc"], date: Date(timeIntervalSince1970: 0))
        store.planDone(id, receipt)
        #expect(store.receipts[id] == receipt)
        // A receipt for a turn that is not in this conversation is not kept.
        store.planDone(UUID(), receipt)
        #expect(store.receipts.count == 1)
        // The answer is still the wish (the card stays, as the receipt), and the next question is asked.
        #expect(store.turns[0].answer?.wish != nil)
        #expect(store.canAsk)
        #expect(store.ask("What is WETH for?"))
        await settle(store)
        #expect(store.turns.count == 2)
        #expect(store.turns[1].answer?.text == "ok")
        // What goes back to the site as history is words only: nothing of the receipt.
        let history = String(describing: talk.bodies[1]["history"] ?? "")
        #expect(!history.contains("0xabc"))
    }

    @Test func aRecoveryPhraseIsStillRefusedBeforeAnythingIsRead() async throws {
        let talk = WireTalk([try fixture("wrap")])
        let store = store(talk)
        #expect(!store.ask("legal winner thank year wave sausage worth useful legal winner thank yellow"))
        #expect(store.notice != nil)
        #expect(talk.bodies.isEmpty)
    }
}
}
