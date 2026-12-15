import Foundation
import Testing
@testable import Pantessa

// Squad ios-plan (2026-12-15), lane guard: the wrap recipe. No network, nothing signed.

private let me = "0x7eca937acc3e65a7f12bf50dba2015e551ab261c"
private let weth = "0x4200000000000000000000000000000000000006"
/// 0.01 ETH in wei, and the same number as one 32-byte word.
private let cent = "10000000000000000"
private let centWord = String(repeating: "0", count: 50) + "2386f26fc10000"
/// 0.05 ETH and 0.02 WETH, as the stand-in wallet holds.
private let sample = PlanFacts(eth: 50_000_000_000_000_000, balances: ["ETH": 50_000_000_000_000_000, "WETH": 20_000_000_000_000_000])

private func wrap(_ amount: PlanWish.Amount) -> PlanWish { PlanWords.wish(.wrap, app: PlanWish.wrapped, token: "ETH", amount: amount) }
private func unwrap(_ amount: PlanWish.Amount) -> PlanWish { PlanWords.wish(.unwrap, app: PlanWish.wrapped, token: "WETH", amount: amount) }

private func refusal(_ wish: PlanWish, _ facts: PlanFacts = sample) -> String? {
    do { _ = try WrapRecipe().plan(for: wish, wallet: me, facts: facts); return nil }
    catch let r as PlanRefusal { return r.code }
    catch { return "other" }
}

private func tx(to: String = weth, data: String? = "0xd0e30db0", value: String? = cent, chainId: Int = 8453) -> EvmTx {
    EvmTx(to: to, data: data, value: value, chainId: chainId)
}

@Suite struct PlanWrapTests {
    let recipe = WrapRecipe()

    // MARK: The pins

    @Test func selectorsAreTheHashesOfTheirSignatures() {
        func selector(_ signature: String) -> String { String(Keccak256.hex(Array(signature.utf8)).prefix(8)) }
        #expect(selector("deposit()") == WrapRecipe.depositSelector)
        #expect(selector("withdraw(uint256)") == WrapRecipe.withdrawSelector)
        #expect(WrapRecipe.depositSelector == "d0e30db0")
        #expect(WrapRecipe.withdrawSelector == "2e1a7d4d")
    }

    @Test func theContractIsThePinnedWETHOnBase() {
        #expect(WrapRecipe.contract == weth)
        #expect(WrapRecipe.contract == PinnedBase.weth)
    }

    @Test func offersWrapForETHAndUnwrapForWETHAndNothingElse() {
        #expect(recipe.offers == [
            PlanOffer(verb: .wrap, app: "weth", tokens: ["ETH"]),
            PlanOffer(verb: .unwrap, app: "weth", tokens: ["WETH"]),
        ])
        #expect(recipe.takes(wrap(.exact("1"))))
        #expect(recipe.takes(unwrap(.all)))
        #expect(!recipe.takes(PlanWords.wish(.wrap, app: "weth", token: "WETH", amount: .all)))
        #expect(!recipe.takes(PlanWords.wish(.unwrap, app: "weth", token: "ETH", amount: .all)))
        #expect(!recipe.takes(PlanWords.wish(.supply, app: "weth", token: "ETH", amount: .all)))
        #expect(!recipe.takes(PlanWords.wish(.wrap, app: "morpho", token: "ETH", amount: .all)))
        var elsewhere = wrap(.exact("1"))
        elsewhere.chainId = 1
        #expect(!recipe.takes(elsewhere))
    }

    // MARK: The plan

    @Test func aWrapIsDepositCarryingExactlyTheETH() throws {
        let plan = try recipe.plan(for: wrap(.exact("0.01")), wallet: me, facts: sample)
        #expect(plan.steps.count == 1)
        #expect(plan.steps[0].tx == EvmTx(to: weth, data: "0xd0e30db0", value: cent, chainId: 8453))
        #expect(plan.steps[0].id == 0)
        #expect(plan.steps[0].app == "weth")
        #expect(plan.line == "Wrap 0.01 ETH")
        #expect(plan.steps[0].title == "Wrap 0.01 ETH")
        #expect(plan.wallet == me)
        #expect(plan.leaves == PlanMoney(symbol: "ETH", human: "0.01", atoms: cent))
        #expect(plan.arrives == PlanMoney(symbol: "WETH", human: "0.01", atoms: cent))
        let reading = plan.steps[0].reading
        #expect(reading.kind == .wrap)
        #expect(reading.contract == weth)
        #expect(reading.contractName == "the WETH contract on Base")
        #expect(reading.checks == ["Goes to the WETH contract on Base", "1 WETH for 1 ETH, no fee taken", "The WETH arrives in this wallet", "Nothing else is called"])
        #expect(reading.leaves == plan.leaves)
        #expect(reading.arrives == plan.arrives)
    }

    @Test func anUnwrapIsWithdrawOfOneWordCarryingNoETH() throws {
        let plan = try recipe.plan(for: unwrap(.exact("0.01")), wallet: me, facts: sample)
        #expect(plan.steps.count == 1)
        #expect(plan.steps[0].tx == EvmTx(to: weth, data: "0x2e1a7d4d" + centWord, value: "0", chainId: 8453))
        #expect(plan.line == "Unwrap 0.01 WETH")
        #expect(plan.leaves == PlanMoney(symbol: "WETH", human: "0.01", atoms: cent))
        #expect(plan.arrives == PlanMoney(symbol: "ETH", human: "0.01", atoms: cent))
        #expect(plan.steps[0].reading.kind == .unwrap)
        #expect(plan.steps[0].reading.checks == ["Goes to the WETH contract on Base", "1 ETH for 1 WETH, no fee taken", "The ETH arrives in this wallet", "Nothing else is called"])
    }

    @Test func wrappingAllLeavesTheFeeReserveBehind() throws {
        let plan = try recipe.plan(for: wrap(.all), wallet: me, facts: sample)
        // 0.05 ETH less the 0.0002 ETH kept for fees.
        #expect(plan.steps[0].tx.value == "49800000000000000")
        #expect(plan.line == "Wrap 0.0498 ETH")
        #expect(WrapRecipe.feeReserveWei == 200_000_000_000_000)
        #expect(WrapRecipe.feeReserveWei > TransferGuard.feeReserveWei)
    }

    @Test func unwrappingAllIsTheWholeBalanceToTheLastWei() throws {
        var facts = sample
        facts.balances["WETH"] = Atoms.parse("20000000000000001")
        let plan = try recipe.plan(for: unwrap(.all), wallet: me, facts: facts)
        #expect(plan.leaves.atoms == "20000000000000001")
        // Exact, never rounded: the line says every wei that moves.
        #expect(plan.line == "Unwrap 0.020000000000000001 WETH")
        #expect(plan.steps[0].tx.value == "0")
    }

    @Test func theWalletIsWrittenLowercaseWhateverCaseItCameIn() throws {
        let plan = try recipe.plan(for: wrap(.exact("0.01")), wallet: "0x7eCA937acC3E65a7f12bF50dBA2015E551Ab261c", facts: sample)
        #expect(plan.wallet == me)
        #expect(refusalCode { try recipe.plan(for: wrap(.exact("0.01")), wallet: "0x7eca", facts: sample) } == "no-wallet")
    }

    private func refusalCode(_ body: () throws -> Plan) -> String? {
        do { _ = try body(); return nil } catch let r as PlanRefusal { return r.code } catch { return "other" }
    }

    // MARK: Refusals

    @Test func amountsThatAreNotAmountsAreRefusedEachByName() {
        #expect(refusal(wrap(.exact(""))) == "amount-unreadable")
        #expect(refusal(wrap(.exact("."))) == "amount-unreadable")
        #expect(refusal(wrap(.exact("1,5"))) == "amount-unreadable")
        #expect(refusal(wrap(.exact("1e3"))) == "amount-unreadable")
        #expect(refusal(wrap(.exact("-1"))) == "amount-unreadable")
        #expect(refusal(wrap(.exact(" 1"))) == "amount-unreadable")
        #expect(refusal(wrap(.exact("1.2.3"))) == "amount-unreadable")
        #expect(refusal(wrap(.exact("0x10"))) == "amount-unreadable")
        // Fullwidth and Arabic-Indic digits are not digits here.
        #expect(refusal(wrap(.exact("１"))) == "amount-unreadable")
        #expect(refusal(wrap(.exact("٠.٠١"))) == "amount-unreadable")
        #expect(refusal(wrap(.exact(String(repeating: "9", count: 40)))) == "amount-unreadable")
        #expect(refusal(wrap(.exact("0"))) == "amount-zero")
        #expect(refusal(wrap(.exact("0.000"))) == "amount-zero")
        #expect(refusal(unwrap(.exact("0"))) == "amount-zero")
        #expect(refusal(wrap(.exact("0.0000000000000000001"))) == "amount-too-precise")
        #expect(refusal(unwrap(.exact("1.0000000000000000000"))) == "amount-too-precise")
        // Eighteen places is exact: one wei.
        #expect(refusal(wrap(.exact("0.000000000000000001"))) == nil)
    }

    @Test func aWrapOfMoreThanTheBalanceOrIntoTheFeeReserveIsRefused() {
        #expect(refusal(wrap(.exact("1"))) == "more-than-balance")
        #expect(refusal(wrap(.exact("0.050000000000000001"))) == "more-than-balance")
        // The balance itself, and anything that eats into the 0.0002 ETH kept for fees.
        #expect(refusal(wrap(.exact("0.05"))) == "keep-the-fee")
        #expect(refusal(wrap(.exact("0.049800000000000001"))) == "keep-the-fee")
        #expect(refusal(wrap(.exact("0.0498"))) == nil)
        #expect(WrapRecipe.keepTheFee(eth: 50_000_000_000_000_000).sentence == "A wrap leaves 0.0002 ETH in the wallet to pay network fees. You can wrap up to 0.0498 ETH.")
    }

    @Test func wrappingAllOfAWalletAtOrUnderTheReserveIsRefused() {
        #expect(refusal(wrap(.all), PlanFacts(eth: 0)) == "nothing-to-wrap")
        #expect(refusal(wrap(.all), PlanFacts(eth: 200_000_000_000_000)) == "nothing-to-wrap")
        #expect(refusal(wrap(.all), PlanFacts(eth: 200_000_000_000_001)) == nil)
        #expect(refusal(wrap(.exact("0.0001")), PlanFacts(eth: 150_000_000_000_000)) == "keep-the-fee")
        #expect(WrapRecipe.keepTheFee(eth: 150_000_000_000_000).sentence.hasSuffix("Add ETH to this wallet first."))
    }

    @Test func anUnwrapOfMoreThanTheBalanceOrWithNoETHForTheFeeIsRefused() {
        #expect(refusal(unwrap(.exact("0.03"))) == "more-than-balance")
        #expect(refusal(unwrap(.exact("0.02"))) == nil)
        #expect(refusal(unwrap(.all), PlanFacts(eth: 50_000_000_000_000_000)) == "nothing-to-unwrap")
        #expect(refusal(unwrap(.all), PlanFacts(eth: 0, balances: ["WETH": 20_000_000_000_000_000])) == "no-fee")
        #expect(refusal(unwrap(.exact("0.01")), PlanFacts(eth: 9_999_999_999_999, balances: ["WETH": 20_000_000_000_000_000])) == "no-fee")
        #expect(refusal(unwrap(.exact("0.01")), PlanFacts(eth: 10_000_000_000_000, balances: ["WETH": 20_000_000_000_000_000])) == nil)
    }

    @Test func aWishThisRecipeDoesNotOfferIsNotItsOwn() {
        #expect(refusal(PlanWords.wish(.supply, app: "morpho", token: "USDC", amount: .all)) == "no-recipe")
        #expect(refusal(PlanWords.wish(.wrap, app: "weth", token: "USDC", amount: .all)) == "no-recipe")
        var market = wrap(.exact("0.01"))
        market.market = "anything"
        #expect(refusal(market) == "no-recipe")
    }

    @Test func everyRefusalIsAPlainSentenceWithNoDash() {
        let all: [PlanRefusal] = [
            WrapRecipe.unreadable, WrapRecipe.tooPrecise, WrapRecipe.zero(.wrap), WrapRecipe.zero(.unwrap),
            WrapRecipe.moreThanBalance(asked: 1, held: 2, symbol: "ETH"), WrapRecipe.keepTheFee(eth: 1),
            WrapRecipe.nothingToWrap(eth: 1), WrapRecipe.nothingToUnwrap, WrapRecipe.noFee, WrapRecipe.readBack,
        ]
        for refusal in all {
            #expect(!refusal.sentence.isEmpty && refusal.sentence.hasSuffix("."))
            #expect(!refusal.sentence.contains("\u{2014}") && !refusal.sentence.contains("0x"))
        }
        #expect(Set(all.map(\.code)).count == all.count - 1) // the two zeros share a code
    }

    // MARK: The reading

    @Test func theReadingTakesExactlyTheBytesTheRecipeBuilds() {
        #expect(recipe.reading(of: tx(), wallet: me)?.kind == .wrap)
        #expect(recipe.reading(of: tx(data: "0x2e1a7d4d" + centWord, value: "0"), wallet: me)?.kind == .unwrap)
    }

    @Test func aWrapThatIsNotExactlyDepositWithETHReadsAsNothing() {
        let no: [EvmTx] = [
            tx(chainId: 1),                                         // another chain
            tx(to: "0x4200000000000000000000000000000000000007"),   // another contract
            tx(to: PinnedBase.usdc),
            tx(to: "0X4200000000000000000000000000000000000006"),   // not the canonical spelling
            tx(to: weth + "00"),
            tx(data: nil),                                          // a plain send of ETH to the contract
            tx(data: "0x"),
            tx(data: "0xd0e30db000"),                               // one byte more
            tx(data: "0xd0e30db0" + centWord),                      // an argument deposit() does not take
            tx(data: "0xD0E30DB0"),                                 // capitals
            tx(data: "d0e30db0"),                                   // no prefix
            tx(data: "0xd0e30db"),                                  // half a byte
            tx(data: "0xd0e30db1"),                                 // another function
            tx(data: "0xa9059cbb" + centWord + centWord),           // transfer(address,uint256)
            tx(value: nil),                                         // no ETH on a wrap
            tx(value: "0"),
            tx(value: "0x0"),
            tx(value: "0x2386f26fc10000"),                          // the right amount, written as hex
            tx(value: "010000000000000000"),                        // a leading zero
            tx(value: " 10000000000000000"),
            tx(value: "10000000000000000.0"),
            tx(value: "-1"),
            tx(value: "１"),
            tx(value: String(repeating: "9", count: 39)),           // not a real amount
        ]
        for bad in no {
            #expect(recipe.reading(of: bad, wallet: me) == nil, "\(bad)")
            #expect(PlanRecipes.reading(of: bad, wallet: me) == nil, "\(bad)")
        }
    }

    @Test func anUnwrapThatIsNotExactlyWithdrawOfOneWordWithNoETHReadsAsNothing() {
        let data = "0x2e1a7d4d" + centWord
        let no: [EvmTx] = [
            tx(data: data, value: "0", chainId: 84532),
            tx(to: PinnedBase.router, data: data, value: "0"),
            tx(data: data, value: "1"),                             // ETH attached to an unwrap
            tx(data: data, value: cent),
            tx(data: data, value: nil),                             // not the canonical "0"
            tx(data: data, value: "0x0"),
            tx(data: data, value: "00"),
            tx(data: data + "00", value: "0"),                      // one byte more
            tx(data: data + centWord, value: "0"),                  // a second word
            tx(data: String(data.dropLast(2)), value: "0"),         // one byte short
            tx(data: "0x2e1a7d4d", value: "0"),                     // no amount
            tx(data: "0x2E1A7D4D" + centWord, value: "0"),          // capitals
            tx(data: "0x2e1a7d4d" + centWord.uppercased(), value: "0"),
            tx(data: "0x2e1a7d4d" + String(repeating: "0", count: 64), value: "0"), // zero
            tx(data: "0x2e1a7d4d" + String(repeating: "f", count: 64), value: "0"), // not a real amount
            tx(data: "0x2e1a7d4e" + centWord, value: "0"),          // another function
            tx(data: "0x095ea7b3" + centWord + centWord, value: "0"), // an approval of WETH
        ]
        for bad in no {
            #expect(recipe.reading(of: bad, wallet: me) == nil, "\(bad)")
        }
    }

    @Test func theReadingNeedsAWalletThatIsAnAddress() {
        #expect(recipe.reading(of: tx(), wallet: "") == nil)
        #expect(recipe.reading(of: tx(), wallet: "0x7eca") == nil)
        #expect(recipe.reading(of: tx(), wallet: "nate.eth") == nil)
    }

    @Test func whatIsBuiltReadsBackThroughTheRegistryAsTheSameReading() throws {
        for wish in [wrap(.exact("0.01")), wrap(.all), unwrap(.exact("0.0123456789")), unwrap(.all)] {
            let plan = try recipe.plan(for: wish, wallet: me, facts: sample)
            #expect(PlanRecipes.reading(of: plan.steps[0].tx, wallet: me) == plan.steps[0].reading)
            #expect(PlanRecipes.recipe(for: wish) is WrapRecipe)
        }
    }

    // MARK: The site's transaction, as a wish

    @Test func theSitesWrapIsReadAsAWishInThePhonesOwnWords() throws {
        // The shape in site-facts.md: a wrap `txRequest` on Base.
        let wish = try #require(recipe.wish(in: tx(), wallet: me))
        #expect(wish == PlanWish(verb: .wrap, app: "weth", token: "ETH", amount: .exact("0.01"), words: "Wrap 0.01 ETH"))
        #expect(wish.words == PlanWords.sentence(.wrap, app: "weth", token: "ETH", amount: .exact("0.01")))
        #expect(PlanRecipes.wish(in: tx(), wallet: me) == wish)
        // The phone then builds its own transaction from the wish: the same call.
        #expect(try recipe.plan(for: wish, wallet: me, facts: sample).steps[0].tx == tx())
    }

    @Test func theSitesUnwrapIsReadAsAWish() throws {
        let site = tx(data: "0x2e1a7d4d" + centWord, value: "0")
        let wish = try #require(recipe.wish(in: site, wallet: me))
        #expect(wish == PlanWish(verb: .unwrap, app: "weth", token: "WETH", amount: .exact("0.01"), words: "Unwrap 0.01 WETH"))
        #expect(try recipe.plan(for: wish, wallet: me, facts: sample).steps[0].tx == site)
        // A zero value left out or written as hex is still an unwrap; the phone writes its own "0".
        #expect(recipe.wish(in: tx(data: "0x2E1A7D4D" + centWord, value: nil), wallet: me) == wish)
        #expect(recipe.wish(in: tx(data: "0x2e1a7d4d" + centWord, value: "0x0"), wallet: me) == wish)
    }

    @Test func aTransactionThatIsNotAWrapOrAnUnwrapIsNoWish() {
        let data = "0x2e1a7d4d" + centWord
        let no: [EvmTx] = [
            tx(chainId: 1),
            tx(to: PinnedBase.usdc),
            tx(data: nil),
            tx(data: "0xd0e30db0" + centWord),
            tx(value: "0"),
            tx(value: nil),
            tx(data: data, value: "1"),
            tx(data: data + "00", value: "0"),
            tx(data: "0x2e1a7d4d" + String(repeating: "0", count: 64), value: "0"),
            tx(data: "0x095ea7b3" + centWord + centWord, value: "0"),
        ]
        for bad in no {
            #expect(recipe.wish(in: bad, wallet: me) == nil, "\(bad)")
        }
        #expect(recipe.wish(in: tx(), wallet: "not a wallet") == nil)
    }

    // MARK: Amounts as words

    @Test func weiIsWrittenExactlyAndReadsBackToTheSameWei() {
        let cases: [(String, String)] = [
            ("1", "0.000000000000000001"), ("10000000000000000", "0.01"), ("1000000000000000000", "1"),
            ("1500000000000000000", "1.5"), ("123456789012345678901", "123.456789012345678901"), ("49800000000000000", "0.0498"),
        ]
        for (wei, words) in cases {
            let atoms = Atoms.parse(wei)!
            #expect(WrapRecipe.human(atoms) == words)
            #expect(Atoms.fromHuman(words, decimals: 18) == atoms)
        }
        #expect(WrapRecipe.human(Decimal(string: "0.5")!) == nil)
        #expect(WrapRecipe.human(-1) == nil)
    }

    // MARK: Through the maker, with the stand-in chain

    @Test func theFactsAreTheWalletsETHAndWETH() async throws {
        let facts = try await recipe.facts(for: wrap(.all), wallet: me, chain: PlanChainDemo.sample)
        #expect(facts == sample)
        await #expect(throws: PlanRefusal.offline) { try await recipe.facts(for: wrap(.all), wallet: me, chain: PlanChainDemo.unreachable) }
        await #expect(throws: PlanRefusal.noRecipe) {
            try await recipe.facts(for: PlanWords.wish(.supply, app: "morpho", token: "USDC", amount: .all), wallet: me, chain: PlanChainDemo.sample)
        }
    }

    @Test func theMakerMakesAWrapAndAnUnwrapFromTheStandInWallet() async throws {
        let wrapped = try await PlanMaker.make(wrap(.exact("0.01")), wallet: me, chain: PlanChainDemo.sample).get()
        #expect(wrapped.line == "Wrap 0.01 ETH")
        let unwrapped = try await PlanMaker.make(unwrap(.all), wallet: me, chain: PlanChainDemo.sample).get()
        #expect(unwrapped.line == "Unwrap 0.02 WETH")
        #expect(await PlanMaker.make(wrap(.all), wallet: me, chain: PlanChainDemo.empty) == .failure(WrapRecipe.nothingToWrap(eth: 0)))
        #expect(await PlanMaker.make(unwrap(.all), wallet: me, chain: PlanChainDemo.empty) == .failure(WrapRecipe.nothingToUnwrap))
        #expect(await PlanMaker.make(wrap(.all), wallet: me, chain: PlanChainDemo.unreachable) == .failure(.offline))
        #expect(await PlanMaker.make(wrap(.all), wallet: nil, chain: PlanChainDemo.sample) == .failure(.noWallet))
    }
}
