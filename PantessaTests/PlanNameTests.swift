import Foundation
import Testing
@testable import Pantessa

// The Base name recipe (2026-12-16). No network, nothing signed.
//
// `pinned` is free-mcps `services/basenames/tests/fixtures/register.json`, copied as it
// is: the bytes Pantessa's Basenames MCP builds (viem's encoder) for fixed inputs. The
// phone's own encoder must build the same bytes. When the MCP's builder changes on
// purpose, copy the file again.

private struct Pinned { let label: String; let years: Int; let primary: Bool; let price: String; let data: String }
private let owner = "0x1111111111111111111111111111111111111111"
private let pinned: [Pinned] = [
    Pinned(label: "nate", years: 1, primary: true, price: "9990881717616000",
           data: "0xa3f71f330000000000000000000000000000000000000000000000000000000000000020000000000000000000000000000000000000000000000000000000000000012000000000000000000000000011111111111111111111111111111111111111110000000000000000000000000000000000000000000000000000000001e13380000000000000000000000000426fa03fb86e510d0dd9f70335cf102a98b108750000000000000000000000000000000000000000000000000000000000000160000000000000000000000000000000000000000000000000000000000000000100000000000000000000000000000000000000000000000000000000000004000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000042000000000000000000000000000000000000000000000000000000000000000046e617465000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000003000000000000000000000000000000000000000000000000000000000000006000000000000000000000000000000000000000000000000000000000000000e000000000000000000000000000000000000000000000000000000000000001c00000000000000000000000000000000000000000000000000000000000000044d5fa2b00ec4967412ec6a9580c7c29c37705b37befd3eb6920b605aa09b5d23ae0343dea00000000000000000000000011111111111111111111111111111111111111110000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000a48b95dd71ec4967412ec6a9580c7c29c37705b37befd3eb6920b605aa09b5d23ae0343dea000000000000000000000000000000000000000000000000000000008000210500000000000000000000000000000000000000000000000000000000000000600000000000000000000000000000000000000000000000000000000000000014111111111111111111111111111111111111111100000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000008477372213ec4967412ec6a9580c7c29c37705b37befd3eb6920b605aa09b5d23ae0343dea0000000000000000000000000000000000000000000000000000000000000040000000000000000000000000000000000000000000000000000000000000000d6e6174652e626173652e657468000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000"),
    Pinned(label: "nate", years: 1, primary: false, price: "9990881717616000",
           data: "0xa3f71f330000000000000000000000000000000000000000000000000000000000000020000000000000000000000000000000000000000000000000000000000000012000000000000000000000000011111111111111111111111111111111111111110000000000000000000000000000000000000000000000000000000001e13380000000000000000000000000426fa03fb86e510d0dd9f70335cf102a98b108750000000000000000000000000000000000000000000000000000000000000160000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000004000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000042000000000000000000000000000000000000000000000000000000000000000046e617465000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000003000000000000000000000000000000000000000000000000000000000000006000000000000000000000000000000000000000000000000000000000000000e000000000000000000000000000000000000000000000000000000000000001c00000000000000000000000000000000000000000000000000000000000000044d5fa2b00ec4967412ec6a9580c7c29c37705b37befd3eb6920b605aa09b5d23ae0343dea00000000000000000000000011111111111111111111111111111111111111110000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000a48b95dd71ec4967412ec6a9580c7c29c37705b37befd3eb6920b605aa09b5d23ae0343dea000000000000000000000000000000000000000000000000000000008000210500000000000000000000000000000000000000000000000000000000000000600000000000000000000000000000000000000000000000000000000000000014111111111111111111111111111111111111111100000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000008477372213ec4967412ec6a9580c7c29c37705b37befd3eb6920b605aa09b5d23ae0343dea0000000000000000000000000000000000000000000000000000000000000040000000000000000000000000000000000000000000000000000000000000000d6e6174652e626173652e657468000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000"),
    Pinned(label: "abc", years: 3, primary: true, price: "299726451906912000",
           data: "0xa3f71f330000000000000000000000000000000000000000000000000000000000000020000000000000000000000000000000000000000000000000000000000000012000000000000000000000000011111111111111111111111111111111111111110000000000000000000000000000000000000000000000000000000005a39a80000000000000000000000000426fa03fb86e510d0dd9f70335cf102a98b1087500000000000000000000000000000000000000000000000000000000000001600000000000000000000000000000000000000000000000000000000000000001000000000000000000000000000000000000000000000000000000000000040000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000420000000000000000000000000000000000000000000000000000000000000000361626300000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000003000000000000000000000000000000000000000000000000000000000000006000000000000000000000000000000000000000000000000000000000000000e000000000000000000000000000000000000000000000000000000000000001c00000000000000000000000000000000000000000000000000000000000000044d5fa2b00fd9421843bd5b1e5eca4b9ce68699a46e5758013e0df3d09a3c44e431084965900000000000000000000000011111111111111111111111111111111111111110000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000a48b95dd71fd9421843bd5b1e5eca4b9ce68699a46e5758013e0df3d09a3c44e4310849659000000000000000000000000000000000000000000000000000000008000210500000000000000000000000000000000000000000000000000000000000000600000000000000000000000000000000000000000000000000000000000000014111111111111111111111111111111111111111100000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000008477372213fd9421843bd5b1e5eca4b9ce68699a46e5758013e0df3d09a3c44e43108496590000000000000000000000000000000000000000000000000000000000000040000000000000000000000000000000000000000000000000000000000000000c6162632e626173652e65746800000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000"),
    Pinned(label: "a-long-name-of-20chr", years: 10, primary: true, price: "999087916320000",
           data: "0xa3f71f330000000000000000000000000000000000000000000000000000000000000020000000000000000000000000000000000000000000000000000000000000012000000000000000000000000011111111111111111111111111111111111111110000000000000000000000000000000000000000000000000000000012cc0300000000000000000000000000426fa03fb86e510d0dd9f70335cf102a98b10875000000000000000000000000000000000000000000000000000000000000016000000000000000000000000000000000000000000000000000000000000000010000000000000000000000000000000000000000000000000000000000000400000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000004200000000000000000000000000000000000000000000000000000000000000014612d6c6f6e672d6e616d652d6f662d32306368720000000000000000000000000000000000000000000000000000000000000000000000000000000000000003000000000000000000000000000000000000000000000000000000000000006000000000000000000000000000000000000000000000000000000000000000e000000000000000000000000000000000000000000000000000000000000001c00000000000000000000000000000000000000000000000000000000000000044d5fa2b00a327ca6e47a7ba8f8d8be130f987b866c5dd8eec5c201914d629d45b2349184c00000000000000000000000011111111111111111111111111111111111111110000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000a48b95dd71a327ca6e47a7ba8f8d8be130f987b866c5dd8eec5c201914d629d45b2349184c000000000000000000000000000000000000000000000000000000008000210500000000000000000000000000000000000000000000000000000000000000600000000000000000000000000000000000000000000000000000000000000014111111111111111111111111111111111111111100000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000008477372213a327ca6e47a7ba8f8d8be130f987b866c5dd8eec5c201914d629d45b2349184c0000000000000000000000000000000000000000000000000000000000000040000000000000000000000000000000000000000000000000000000000000001d612d6c6f6e672d6e616d652d6f662d32306368722e626173652e6574680000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000")
]

private let me = "0x7eca937acc3e65a7f12bf50dba2015e551ab261c"
private let price: Decimal = 99_908_791_632_000   // ten letters or more, one year, 2026-12-16
private func facts(_ label: String, free: Decimal = 1, price: Decimal = price, eth: Decimal = 10_000_000_000_000_000) -> PlanFacts {
    PlanFacts(eth: eth, balances: ["ETH": eth], positions: [NameRecipe.priceKey(label): price, NameRecipe.freeKey(label): free])
}
private func refusal(_ wish: PlanWish, _ facts: PlanFacts) -> String? {
    do { _ = try NameRecipe().plan(for: wish, wallet: me, facts: facts); return nil }
    catch let r as PlanRefusal { return r.code }
    catch { return "other" }
}
private struct NoAuth: DeviceAuthenticator {
    func authenticate(reason: String) async throws {}
}

@Suite struct PlanNameTests {
    let recipe = NameRecipe()
    let label = "pantessa-test"

    // MARK: The bytes are the MCP's

    @Test func theSelectorIsTheOneTheMCPSends() {
        #expect(NameRecipe.registerSelector == String(pinned[0].data.dropFirst(2).prefix(8)))
    }

    @Test func everyPinnedCaseIsBuiltByteForByte() throws {
        for c in pinned {
            let tx = try #require(NameRecipe.registerTx(label: c.label, owner: owner, years: c.years, primary: c.primary, priceWei: Atoms.parse(c.price)!))
            #expect(tx.data == c.data, "\(c.label) \(c.years) \(c.primary)")
            #expect(tx.to == "0xa7d2607c6bd39ae9521e514026cbb078405ab322")
            #expect(tx.value == c.price)
            #expect(tx.chainId == 8453)
        }
    }

    @Test func everyPinnedCaseReadsBackAndReadsAsAWish() throws {
        for c in pinned {
            let tx = EvmTx(to: NameRecipe.controller, data: c.data, value: c.price, chainId: 8453)
            let reading = try #require(recipe.reading(of: tx, wallet: owner))
            #expect(reading.kind == .register)
            #expect(reading.leaves?.atoms == c.price)
            #expect(reading.arrives?.symbol == "\(c.label).base.eth")
            #expect(reading.arrives?.atoms == String(c.years))
            #expect(reading.checks.contains("It becomes this wallet's name") == c.primary)
            #expect(PlanRecipes.reading(of: tx, wallet: owner) == reading)
            // Somebody else's wallet reads nothing: the owner in the bytes is not it.
            #expect(recipe.reading(of: tx, wallet: me) == nil)
            let wish = try #require(recipe.wish(in: tx, wallet: owner))
            #expect(wish == NameRecipe.wish(label: c.label, years: c.years))
            #expect(recipe.wish(in: tx, wallet: me) == nil)
        }
    }

    // MARK: One byte

    @Test func anyOneChangedByteIsRefused() throws {
        let c = pinned[0]
        let body = Array(c.data.dropFirst(2))
        var refused = 0
        // Every 7th hex digit, and every digit of the head: flipped, the reader says nil.
        for i in body.indices where i < 8 + 64 * 12 || i % 7 == 0 {
            var changed = body
            changed[i] = changed[i] == "0" ? "1" : "0"
            let tx = EvmTx(to: NameRecipe.controller, data: "0x" + String(changed), value: c.price, chainId: 8453)
            guard let reading = recipe.reading(of: tx, wallet: owner) else { refused += 1; continue }
            // The only digits that may change and still read: the label's own letters, the
            // years and the yes or no, and then the reading says so and the bytes are whole.
            let rebuilt = NameRecipe.registerTx(label: String(reading.arrives!.symbol.dropLast(9)), owner: owner,
                                                years: Int(reading.arrives!.atoms)!, primary: reading.checks.contains("It becomes this wallet's name"),
                                                priceWei: Atoms.parse(c.price)!)
            #expect(rebuilt == tx)
            #expect(reading.arrives?.symbol != "nate.base.eth" || reading.arrives?.atoms != "1" || !reading.checks.contains("It becomes this wallet's name"))
        }
        #expect(refused > 300)
    }

    @Test func theEnvelopeIsStrict() {
        let c = pinned[0]
        func reads(to: String = NameRecipe.controller, data: String? = c.data, value: String? = c.price, chainId: Int = 8453) -> Bool {
            recipe.reading(of: EvmTx(to: to, data: data, value: value, chainId: chainId), wallet: owner) != nil
        }
        #expect(reads())
        #expect(!reads(to: "0xA7D2607C6BD39AE9521E514026CBB078405AB322"))
        #expect(!reads(to: "0x4ccb0bb02fcaba27e82a56646e81d8c5bc4119a5"))   // the first controller
        #expect(!reads(data: c.data + "00"))
        #expect(!reads(data: c.data + String(repeating: "0", count: 64)))
        #expect(!reads(data: String(c.data.dropLast(64))))
        #expect(!reads(data: c.data.uppercased().replacingOccurrences(of: "0X", with: "0x")))
        #expect(!reads(data: nil))
        #expect(!reads(value: nil))
        #expect(!reads(value: "0"))
        #expect(!reads(value: "0x1"))
        #expect(!reads(value: "0" + c.price))
        #expect(!reads(chainId: 1))
        // Over the ceiling for four letters, one year (0.01 ETH).
        #expect(reads(value: "10000000000000000"))
        #expect(!reads(value: "10000000000000001"))
    }

    // MARK: Labels

    @Test func onlyPlainLabels() {
        for good in ["abc", "nate", "my-name-1", "a1b2c3", String(repeating: "a", count: 20)] { #expect(NameRecipe.label(good) == good) }
        for bad in ["", "ab", String(repeating: "a", count: 21), "-nate", "nate-", "na--te", "na_te", "na te", "Nate", "nate.eth", "nat\u{00e9}", "n\u{0430}te", "nate\u{200b}", "nate\u{1F642}"] {
            #expect(NameRecipe.label(bad) == nil, "\(bad)")
            #expect(NameRecipe.registerTx(label: bad, owner: owner, years: 1, primary: true, priceWei: 1) == nil)
        }
    }

    @Test func theNodeIsTheNamehash() {
        // namehash("nate.base.eth"), as the MCP's records carry it (the word after setAddr's selector).
        let data = pinned[0].data
        let at = data.range(of: NameRecipe.setAddrSelector)!.upperBound
        #expect(NameRecipe.node("nate") == String(data[at...].prefix(64)))
    }

    // MARK: The plan

    @Test func aFreeNameBecomesOneStepThatTheDoorWouldSign() async throws {
        let wish = try #require(NameRecipe.wish(label: label))
        let plan = try recipe.plan(for: wish, wallet: me, facts: facts(label))
        #expect(plan.steps.count == 1)
        #expect(plan.steps[0].tx.value == "99908791632000")
        #expect(plan.line == "Pay 0.000099908791632 ETH for 1 year of pantessa-test.base.eth")
        #expect(plan.leaves.line == "0.000099908791632 ETH")
        #expect(plan.arrives.line == "1 year of pantessa-test.base.eth")
        #expect(SendGuard.sentence(for: plan) == plan.line)
        let confirmation = try await SendGuard.confirm(plan, authenticator: NoAuth(), holder: { .real(me) })
        let permit = try SendGuard.issue(forStep: 0, of: plan, confirmation: confirmation)
        #expect(permit.tx == plan.steps[0].tx)
        SendGuard.end(confirmation)
    }

    @Test func theDoorRefusesALineThatNamesAnotherName() throws {
        let wish = try #require(NameRecipe.wish(label: label))
        let plan = try recipe.plan(for: wish, wallet: me, facts: facts(label))
        let lied = Plan(wish: plan.wish, wallet: plan.wallet, steps: plan.steps,
                        line: "Pay 0.000099908791632 ETH for 1 year of nate.base.eth", leaves: plan.leaves, arrives: plan.arrives)
        #expect(SendGuard.sentence(for: lied) == nil)
        let other = PlanMoney(symbol: "nate.base.eth", human: "1 year of", atoms: "1")
        let swapped = Plan(wish: plan.wish, wallet: plan.wallet, steps: plan.steps, line: plan.line, leaves: plan.leaves, arrives: other)
        #expect(SendGuard.sentence(for: swapped) == nil)
    }

    @Test func years() throws {
        let wish = try #require(NameRecipe.wish(label: label, years: 3))
        let plan = try recipe.plan(for: wish, wallet: me, facts: facts(label, price: price * 3))
        #expect(plan.line == "Pay 0.000299726374896 ETH for 3 years of pantessa-test.base.eth")
        #expect(NameRecipe.wish(label: label, years: 0) == nil)
        #expect(NameRecipe.wish(label: label, years: 11) == nil)
    }

    @Test func refusals() throws {
        let wish = try #require(NameRecipe.wish(label: label))
        #expect(refusal(wish, facts(label, free: 0)) == "name-taken")
        #expect(refusal(wish, PlanFacts(eth: 1_000_000_000_000_000_000)) == "name-taken")   // no answer is not "free"
        #expect(refusal(wish, facts(label, price: 0)) == "offline")
        #expect(refusal(wish, facts(label, price: 100_000_000_000_001)) == "name-price")
        #expect(refusal(wish, facts(label, eth: price + NameRecipe.feeReserveWei - 1)) == "name-cannot-pay")
        #expect(refusal(wish, facts(label, eth: price + NameRecipe.feeReserveWei)) == nil)
        var other = wish
        other.market = "Nate"
        #expect(refusal(other, facts("Nate")) == "no-recipe")
    }

    @Test func theChainReadsAreTheMCPsCalls() {
        func selector(_ signature: String) -> String { String(Keccak256.hex(Array(signature.utf8)).prefix(8)) }
        #expect(NameRecipe.availableCall("nate") == "0x" + selector("available(string)")
            + String(repeating: "0", count: 62) + "20" + String(repeating: "0", count: 63) + "4" + "6e617465" + String(repeating: "0", count: 56))
        #expect(NameRecipe.priceCall("nate", years: 1) == "0x" + selector("registerPrice(string,uint256)")
            + String(repeating: "0", count: 62) + "40" + String(repeating: "0", count: 57) + "1e13380"
            + String(repeating: "0", count: 63) + "4" + "6e617465" + String(repeating: "0", count: 56))
    }

    // MARK: The words

    @Test func theReaderReadsWholeSentencesOnly() {
        func read(_ text: String) -> PlanWish? { PlanReader.read(text) }
        #expect(read("register nate.base.eth") == NameRecipe.wish(label: "nate", words: "register nate.base.eth"))
        #expect(read("Get me the base name Nate.base.eth please")?.market == "nate")
        #expect(read("claim my-name.base.eth for 2 years")?.amount == .exact("2"))
        #expect(read("buy the name pantessa.base.eth for 1 year on base")?.market == "pantessa")
        // The phone's own sentence reads back as the same wish.
        for years in [1, 2, 10] {
            let wish = NameRecipe.wish(label: "nate", years: years)!
            #expect(read(wish.words) == wish)
        }
        for no in ["register nate", "buy eth", "get nate.eth", "register nate.base.eth for 2 year", "register nate.base.eth for 11 years",
                   "register nate.base.eth for a friend", "register nat\u{00e9}.base.eth", "register na_te.base.eth", "register sub.nate.base.eth",
                   "is nate.base.eth free?", "register nate.base.eth and alice.base.eth", "send 1 usdc to nate.base.eth"] {
            #expect(read(no) == nil, "\(no)")
        }
        // No offer, no read.
        #expect(PlanReader.read("register nate.base.eth", offers: PlanRecipes.offers.filter { $0.verb != .register }) == nil)
    }
}
