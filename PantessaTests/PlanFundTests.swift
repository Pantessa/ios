import Foundation
import Testing
@testable import Pantessa

// A plan paid for with ETH (2026-12-16): the swap the phone builds itself (`FundRecipe`),
// the plan the maker puts it in front of, and the door it goes through.
// A fake chain (`PlanChainDemo`), a fake authenticator. No network, nothing signed.

private let me = "0x7eca937acc3e65a7f12bf50dba2015e551ab261c"
private let other = "0x5aaeb6053f3e94c9b9a09f33669435e7ef1beaed"
private let usdc = PinnedBase.swapToken("USDC")!

/// The call this recipe builds for 0.000737069736476332 ETH and a minimum of 1.002005 USDC,
/// to the wallet 0x1111…1111, deadline 1797416247. These exact bytes were run with
/// `eth_call` on two public Base nodes on 2026-12-16 and both paid out 1.007015 USDC.
private let simulated = "0x" +
    "5ae401dc000000000000000000000000000000000000000000000000000000006b226537000000000000000000000000" +
    "000000000000000000000000000000000000004000000000000000000000000000000000000000000000000000000000" +
    "000000020000000000000000000000000000000000000000000000000000000000000040000000000000000000000000" +
    "000000000000000000000000000000000000016000000000000000000000000000000000000000000000000000000000" +
    "000000e404e45aaf00000000000000000000000042000000000000000000000000000000000000060000000000000000" +
    "00000000833589fcd6edb6e08f4c7c32d4f71b54bda02913000000000000000000000000000000000000000000000000" +
    "00000000000001f400000000000000000000000000000000000000000000000000000000000000020000000000000000" +
    "0000000000000000000000000000000000029e5c6bd13eac000000000000000000000000000000000000000000000000" +
    "00000000000f4a1500000000000000000000000000000000000000000000000000000000000000000000000000000000" +
    "000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000" +
    "000000a4e0e189a0000000000000000000000000833589fcd6edb6e08f4c7c32d4f71b54bda029130000000000000000" +
    "0000000000000000000000000000000000000000000f4a15000000000000000000000000111111111111111111111111" +
    "111111111111111100000000000000000000000000000000000000000000000000000000000000140000000000000000" +
    "000000009cc0b7a0ddb091e17647d689206e730131e9892a000000000000000000000000000000000000000000000000" +
    "00000000"

private func word(_ value: Decimal) -> String { PlanABI.word(uint: value)! }

/// What the quoter is asked for `need` atoms of USDC reaching the wallet.
private func quoteCall(need: Decimal) -> String {
    PlanABI.calldata(FundRecipe.quoteSelector, [
        PlanABI.word(address: PinnedBase.weth), PlanABI.word(address: PinnedBase.usdc),
        PlanABI.word(uint: FundRecipe.minimum(for: need)), PlanABI.word(int: FundRecipe.poolFee), PlanABI.word(int: 0),
    ])!
}

/// A wallet's chain: ETH, USDC, an allowance to Morpho, the pool's quote for `need`, and
/// Chainlink's answer. Defaults: 0.05 ETH, no USDC, a price of 1,366 dollars both ways.
private func chain(eth: Decimal = 50_000_000_000_000_000, usdcHeld: Decimal = 0, allowance: Decimal = 0,
                   need: Decimal = 1_000_000, quote given: Decimal?? = nil,
                   feed: Decimal = 136_646_940_034, feedAge: TimeInterval = 100, now: Date = Date()) -> PlanChainDemo {
    // The pool's price on the day it was read: 733402722862021 wei for one dollar's worth.
    let quote: Decimal? = given ?? Atoms.floorDiv(733_402_722_862_021 * need, by: 1_000_000)
    var demo = PlanChainDemo(eth: eth, balances: [PinnedBase.usdc: usdcHeld])
    demo.allowances[PlanChainDemo.allowanceKey(token: PinnedBase.usdc, spender: MorphoPins.singleton)] = allowance
    if let quote {
        demo.calls[PlanChainDemo.callKey(to: FundRecipe.quoter, data: quoteCall(need: need))] =
            "0x" + word(quote) + word(1) + word(1) + word(72_755)
    }
    let updated = Decimal(Int(now.timeIntervalSince1970 - feedAge))
    demo.calls[PlanChainDemo.callKey(to: FundRecipe.ethUsdFeed, data: "0x" + FundRecipe.feedSelector)] =
        "0x" + word(1) + word(feed) + word(updated) + word(updated) + word(1)
    return demo
}

private func lend(_ amount: String) -> PlanWish { PlanWords.wish(.supply, app: "morpho", token: "USDC", amount: .exact(amount)) }

/// Morpho's facts for a wallet, without Morpho's own view calls.
private func facts(eth: Decimal = 50_000_000_000_000_000, usdcHeld: Decimal = 0, allowance: Decimal = 0) -> PlanFacts {
    let market = MorphoPins.market(token: "USDC")!
    var facts = PlanFacts()
    facts.eth = eth
    facts.balances[market.token] = usdcHeld
    facts.allowances[PlanFacts.allowanceKey(token: market.token, spender: MorphoPins.singleton)] = allowance
    facts.positions[PlanFacts.positionKey(app: "morpho", market: nil, token: market.token)] = 0
    facts.positions[PlanFacts.positionKey(app: "morpho", market: market.id, token: market.token)] = 0
    facts.positions[MorphoRecipe.sharesKey(market)] = 0
    facts.positions[MorphoRecipe.liquidityKey(market)] = 100_000_000_000
    return facts
}

/// The plan the maker composes, from facts: the swap, then Morpho's steps as if the swap's
/// minimum were already there. (`PlanMaker.make` does this after reading the facts itself.)
private func fundedPlan(_ amount: String = "1", eth: Decimal = 50_000_000_000_000_000, usdcHeld: Decimal = 0,
                        allowance: Decimal = 0, wallet: String = me, now: Date = Date(),
                        swapping: ((PlanStep) -> PlanStep)? = nil) async throws -> Plan {
    let wish = lend(amount)
    let before = facts(eth: eth, usdcHeld: usdcHeld, allowance: allowance)
    let gap = try #require(MorphoRecipe().shortfall(for: wish, facts: before))
    let need = try #require(Atoms.parse(gap.atoms))
    var swap = try await FundRecipe.step(buying: gap, wallet: wallet, eth: eth,
                                         chain: chain(eth: eth, usdcHeld: usdcHeld, need: need, now: now), now: now)
    if let swapping { swap = swapping(swap) }
    var after = before
    after.balances["USDC", default: 0] += need
    let rest = try MorphoRecipe().plan(for: wish, wallet: wallet, facts: after)
    let steps = [swap] + rest.steps.map { PlanStep(id: $0.id + 1, app: $0.app, title: $0.title, tx: $0.tx, reading: $0.reading) }
    return Plan(wish: rest.wish, wallet: rest.wallet, steps: steps, line: rest.line, leaves: rest.leaves, arrives: rest.arrives)
}

private final class Asked: DeviceAuthenticator, @unchecked Sendable {
    private let lock = NSLock()
    private var said: [String] = []
    var reasons: [String] { lock.lock(); defer { lock.unlock() }; return said }
    private func note(_ reason: String) { lock.lock(); defer { lock.unlock() }; said.append(reason) }
    func authenticate(reason: String) async throws { note(reason) }
}

/// The door's refusal code for a confirm, nil when it let the plan through. `prices`: the
/// chain the door reads Chainlink from, for itself (the day's price unless a test says).
private func confirmRefusal(_ plan: Plan, prices: PlanChainDemo = chain()) async -> String? {
    let auth = Asked()
    do { _ = try await SendGuard.confirm(plan, authenticator: auth, holder: { .standIn }, prices: prices); return nil }
    catch PlanGuardError.refused(let refusal) { return auth.reasons.isEmpty ? refusal.code : "asked-then-" + refusal.code }
    catch { return "other" }
}

/// Real Morpho plans a swap has no business in front of.
private func withdrawal() throws -> Plan {
    var held = facts()
    let market = MorphoPins.market(token: "USDC")!
    held.positions[PlanFacts.positionKey(app: "morpho", market: nil, token: market.token)] = 5_000_000
    held.positions[PlanFacts.positionKey(app: "morpho", market: market.id, token: market.token)] = 5_000_000
    held.positions[MorphoRecipe.sharesKey(market)] = Atoms.parse("4800000000000")!
    return try MorphoRecipe().plan(for: PlanWords.wish(.withdraw, app: "morpho", token: "USDC", amount: .exact("1")), wallet: me, facts: held)
}

private func wethLend() throws -> Plan {
    let market = MorphoPins.market(token: "WETH")!
    var held = PlanFacts()
    held.eth = 50_000_000_000_000_000
    held.balances[market.token] = 2_000_000_000_000_000_000
    held.allowances[PlanFacts.allowanceKey(token: market.token, spender: MorphoPins.singleton)] = 0
    held.positions[PlanFacts.positionKey(app: "morpho", market: nil, token: market.token)] = 0
    held.positions[PlanFacts.positionKey(app: "morpho", market: market.id, token: market.token)] = 0
    held.positions[MorphoRecipe.sharesKey(market)] = 0
    held.positions[MorphoRecipe.liquidityKey(market)] = Atoms.parse("100000000000000000000")!
    return try MorphoRecipe().plan(for: PlanWords.wish(.supply, app: "morpho", token: "WETH", amount: .exact("1")), wallet: me, facts: held)
}

private func renumbered(_ step: PlanStep, _ id: Int) -> PlanStep {
    PlanStep(id: id, app: step.app, title: step.title, tx: step.tx, reading: step.reading)
}

private func refusal(_ work: () async throws -> PlanStep) async -> String? {
    do { _ = try await work(); return nil }
    catch let refusal as PlanRefusal { return refusal.code }
    catch { return "other" }
}

@Suite struct PlanFundTests {
    // MARK: The numbers

    @Test func theMinimumLeavesExactlyWhatIsMissingAfterTheFee() {
        #expect(FundRecipe.minimum(for: 1_000_000) == 1_002_005)
        var needs: [Decimal] = (1...3_000).map { Decimal($0) }
        needs += [999_999, 1_000_000, 1_000_001, 49_900_000, 123_456_789, 5_000_000_000_000]
        for need in needs {
            let swap = FundRecipe.Swap(ethIn: 1, minimum: FundRecipe.minimum(for: need), token: usdc, deadline: 1)
            #expect(swap.arrives == need, "\(need)")
        }
    }

    @Test func theEthSentIsTheQuoteAndHalfAPercentRoundedUpToAMillionth() {
        // 733402722862021 * 1.005 = 737069736476331.1…: up to the wei, then up to 10^12.
        #expect(FundRecipe.ethIn(forQuote: 733_402_722_862_021) == 738_000_000_000_000)
        #expect(FundRecipe.ethIn(forQuote: 1_000_000_000_000_000) == 1_005_000_000_000_000)
        #expect(FundRecipe.ethIn(forQuote: 1) == 1_000_000_000_000)
    }

    // MARK: The bytes

    @Test func theBuilderWritesTheCallThatWasRunOnBase() throws {
        let swap = FundRecipe.Swap(ethIn: 737069736476332, minimum: 1002005, token: usdc, deadline: 1797416247)
        let tx = try #require(FundRecipe.build(swap, wallet: "0x1111111111111111111111111111111111111111"))
        #expect(tx.data == simulated)
        #expect(tx.to == PinnedBase.router)
        #expect(tx.value == "737069736476332")
        #expect(tx.chainId == 8453)
    }

    @Test func whatIsBuiltReadsBackAndGoesThroughTheRegistryAsASwap() throws {
        let swap = FundRecipe.Swap(ethIn: 738_000_000_000_000, minimum: 1_002_005, token: usdc, deadline: 1_900_000_000)
        let tx = try #require(FundRecipe.build(swap, wallet: me))
        #expect(FundRecipe.read(tx, wallet: me) == swap)
        #expect(FundRecipe.deadline(of: tx, wallet: me) == 1_900_000_000)
        let reading = try #require(PlanRecipes.reading(of: tx, wallet: me))
        #expect(reading.kind == .swap)
        #expect(reading.leaves == PlanMoney(symbol: "ETH", human: "0.000738", atoms: "738000000000000"))
        #expect(reading.arrives == PlanMoney(symbol: "USDC", human: "1", atoms: "1000000"))
        #expect(reading.contract == PinnedBase.router)
        #expect(reading.checks.count == 4)
        #expect(reading.checks[1] == "At least 1 USDC arrives in this wallet, or nothing is swapped")
        #expect(FundRecipe.title(swap) == "Swap 0.000738 ETH for at least 1 USDC")
        // No other recipe reads it, and it takes no wish.
        #expect(MorphoRecipe().reading(of: tx, wallet: me) == nil)
        #expect(WrapRecipe().reading(of: tx, wallet: me) == nil)
        #expect(FundRecipe().offers.isEmpty)
        #expect(!FundRecipe().takes(lend("1")))
    }

    @Test func oneByteThatIsNotTheBuildersIsNotThisSwap() throws {
        let swap = FundRecipe.Swap(ethIn: 738_000_000_000_000, minimum: 1_002_005, token: usdc, deadline: 1_900_000_000)
        let tx = try #require(FundRecipe.build(swap, wallet: me))
        func call(_ selector: String, _ words: [String?]) -> String { PlanABI.calldata(selector, words)! }
        func trade(tokenIn: String = PinnedBase.weth, tokenOut: String = PinnedBase.usdc, fee: Int = 500,
                   to: String = PinnedBase.addressThis, amountIn: Decimal = 738_000_000_000_000,
                   minimum: Decimal = 1_002_005, limit: Int = 0) -> String {
            call(PinnedBase.exactInputSingle, [PlanABI.word(address: tokenIn), PlanABI.word(address: tokenOut), PlanABI.word(int: fee),
                                               PlanABI.word(address: to), PlanABI.word(uint: amountIn), PlanABI.word(uint: minimum), PlanABI.word(int: limit)])
        }
        func payout(token: String = PinnedBase.usdc, minimum: Decimal = 1_002_005, to: String = me, bips: Int = 20,
                    treasury: String = PinnedBase.treasury) -> String {
            call(PinnedBase.sweepTokenWithFee, [PlanABI.word(address: token), PlanABI.word(uint: minimum), PlanABI.word(address: to),
                                                PlanABI.word(int: bips), PlanABI.word(address: treasury)])
        }
        func made(_ calls: [String], value: String = "738000000000000", to: String = PinnedBase.router, chainId: Int = 8453) -> EvmTx {
            EvmTx(to: to, data: FundRecipe.multicall(deadline: 1_900_000_000, calls: calls)!, value: value, chainId: chainId)
        }
        // The helpers write the builder's own bytes when nothing is changed.
        #expect(made([trade(), payout()]) == tx)

        let dai = PinnedBase.swapToken("DAI")!.address
        let bad: [(String, EvmTx)] = [
            ("another router", made([trade(), payout()], to: other)),
            ("another chain", made([trade(), payout()], chainId: 1)),
            ("no ETH", made([trade(), payout()], value: "0")),
            ("more ETH than the swap takes", made([trade(), payout()], value: "739000000000000")),
            ("less ETH than the swap takes", made([trade(), payout()], value: "737000000000000")),
            ("not whole millionths", made([trade(amountIn: 738_000_000_000_001), payout()], value: "738000000000001")),
            ("sells another token", made([trade(tokenIn: PinnedBase.usdc), payout()])),
            ("buys DAI", made([trade(tokenOut: dai), payout(token: dai)])),
            ("buys WETH", made([trade(tokenOut: PinnedBase.weth), payout(token: PinnedBase.weth)])),
            ("another pool", made([trade(fee: 3_000), payout()])),
            ("another pool", made([trade(fee: 100), payout()])),
            ("the swap pays a stranger", made([trade(to: other), payout()])),
            ("the swap pays the wallet, past the fee", made([trade(to: me), payout()])),
            ("a price limit", made([trade(limit: 1), payout()])),
            ("no minimum", made([trade(minimum: 0), payout(minimum: 0)])),
            ("the payout has a lower minimum", made([trade(), payout(minimum: 1)])),
            ("the payout has a higher minimum", made([trade(), payout(minimum: 1_002_006)])),
            ("the payout is of another token", made([trade(), payout(token: dai)])),
            ("the payout goes to a stranger", made([trade(), payout(to: other)])),
            ("a larger fee", made([trade(), payout(bips: 50)])),
            ("no fee", made([trade(), payout(bips: 0)])),
            ("the fee goes to a stranger", made([trade(), payout(treasury: other)])),
            ("only the swap", made([trade()])),
            ("only the payout", made([payout()])),
            ("the payout first", made([payout(), trade()])),
            ("a third call", made([trade(), payout(), payout()])),
            ("the swap twice", made([trade(), trade(), payout()])),
            ("bytes after the end", EvmTx(to: tx.to, data: tx.data! + String(repeating: "0", count: 64), value: tx.value, chainId: 8453)),
            ("capital hex", EvmTx(to: tx.to, data: tx.data!.replacingOccurrences(of: "e0e189a0", with: "E0E189A0"), value: tx.value, chainId: 8453)),
            ("no calldata", EvmTx(to: tx.to, data: nil, value: tx.value, chainId: 8453)),
            // The wallet's word with a byte set above its 20: another spelling of the same address.
            ("dirty bits above an address", EvmTx(to: tx.to, data: tx.data!.replacingOccurrences(of: String(repeating: "0", count: 24) + me.dropFirst(2), with: "01" + String(repeating: "0", count: 22) + me.dropFirst(2)), value: tx.value, chainId: 8453)),
            // The last call is 164 bytes, padded to 192: a byte set in the padding.
            ("a byte in the padding", EvmTx(to: tx.to, data: String(tx.data!.dropLast(2)) + "01", value: tx.value, chainId: 8453)),
            ("a value in hex", EvmTx(to: tx.to, data: tx.data, value: "0x29f2d1ec0c000", chainId: 8453)),
            ("a value with a leading zero", EvmTx(to: tx.to, data: tx.data, value: "0738000000000000", chainId: 8453)),
        ]
        #expect(bad.allSatisfy { $0.1 != tx })
        _ = bad
        for (name, tx) in bad {
            #expect(FundRecipe.read(tx, wallet: me) == nil, "\(name)")
            #expect(FundRecipe().reading(of: tx, wallet: me) == nil, "\(name)")
        }
        // Built for one wallet, it is nobody else's.
        #expect(FundRecipe.read(tx, wallet: other) == nil)
        #expect(FundRecipe.read(tx, wallet: "nate.eth") == nil)
    }

    @Test func aChainAnswerIsReadStrictly() {
        let big = "0x" + String(repeating: "f", count: 64)
        #expect(FundRecipe.word("0x" + word(7) + word(9), 1) == 9)
        #expect(FundRecipe.word("0x" + word(7), 1) == nil)
        #expect(FundRecipe.word(big, 0) == nil)          // a negative int256, or nonsense
        #expect(FundRecipe.word("0x", 0) == nil)
        #expect(FundRecipe.word("zz", 0) == nil)
        #expect(FundRecipe.word("0x" + word(136_646_940_034), 0) == 136_646_940_034)
    }

    // MARK: The step, from the chain

    @Test func theStepBuysWhatIsMissingAtThePoolsPriceCheckedAgainstChainlink() async throws {
        let gap = PlanMoney(symbol: "USDC", human: "1", atoms: "1000000")
        let now = Date()
        let step = try await FundRecipe.step(buying: gap, wallet: me, eth: 50_000_000_000_000_000, chain: chain(), now: now)
        #expect(step.id == 0)
        #expect(step.app == "uniswap")
        #expect(step.title == "Swap 0.000738 ETH for at least 1 USDC")
        #expect(step.tx.value == "738000000000000")
        #expect(step.reading.kind == .swap)
        let swap = try #require(FundRecipe.read(step.tx, wallet: me))
        #expect(swap.minimum == 1_002_005)
        #expect(swap.deadline == Int(now.timeIntervalSince1970 + 600))
    }

    @Test func theStepRefusesWithoutEnoughEthOrASecondPrice() async throws {
        let gap = PlanMoney(symbol: "USDC", human: "1", atoms: "1000000")
        func code(_ chain: PlanChainDemo, eth: Decimal = 50_000_000_000_000_000, gap: PlanMoney = gap) async -> String? {
            await refusal { try await FundRecipe.step(buying: gap, wallet: me, eth: eth, chain: chain) }
        }
        #expect(await code(chain()) == nil)
        // The swap and 0.0002 ETH for the fees: 0.000938 ETH is the least.
        #expect(await code(chain(), eth: 938_000_000_000_000) == nil)
        #expect(await code(chain(), eth: 937_999_999_999_999) == "fund-eth")
        #expect(await code(chain(), eth: 200_000_000_000_000) == "fund-eth")
        #expect(await code(chain(), eth: 0) == "fund-eth")
        // No quote, a quote of nothing.
        #expect(await code(chain(quote: .some(nil))) == "fund-price")
        #expect(await code(chain(quote: 0)) == "fund-price")
        // Chainlink: old, from the future, zero.
        #expect(await code(chain(feedAge: 1_700)) == nil)
        #expect(await code(chain(feedAge: 1_900)) == "fund-price")
        #expect(await code(chain(feedAge: -400)) == "fund-price")
        #expect(await code(chain(feed: 0)) == "fund-price")
        // The pool's price against Chainlink's: 2% either way and no further.
        #expect(await code(chain(feed: 139_000_000_000)) == nil)          // pool 1.7% cheaper for ETH
        #expect(await code(chain(feed: 141_000_000_000)) == "fund-price-off")
        #expect(await code(chain(feed: 134_500_000_000)) == nil)
        #expect(await code(chain(feed: 133_000_000_000)) == "fund-price-off")
        #expect(await code(chain(quote: 800_000_000_000_000)) == "fund-price-off")   // a pool that asks 9% too much ETH
        // A phone that cannot reach Base.
        #expect(await code(.unreachable) == "offline")
        // Not a token the swap buys, nothing to buy, not a wallet.
        #expect(await code(chain(), gap: PlanMoney(symbol: "WETH", human: "1", atoms: "1000000000000000000")) == "no-recipe")
        #expect(await code(chain(), gap: PlanMoney(symbol: "USDC", human: "0", atoms: "0")) == "no-recipe")
        #expect(await refusal { try await FundRecipe.step(buying: gap, wallet: "nate.eth", eth: 1, chain: chain()) } == PlanRefusal.noWallet.code)
    }

    @Test func everyRefusalSaysWhatIsShort() {
        let gap = PlanMoney(symbol: "USDC", human: "0.6", atoms: "600000")
        #expect(FundRecipe.noEth(gap).sentence == "You are short 0.6 USDC in your wallet on Base, and there is not enough ETH there to swap for it.")
        for refusal in [FundRecipe.noPrice(gap), FundRecipe.priceOff(gap)] {
            #expect(refusal.sentence.hasPrefix("You are short 0.6 USDC in your wallet on Base. "))
        }
    }

    // MARK: Short of the token

    @Test func morphoSaysHowMuchALendIsShortAndOnlyThen() {
        let recipe = MorphoRecipe()
        #expect(recipe.shortfall(for: lend("1"), facts: facts()) == PlanMoney(symbol: "USDC", human: "1", atoms: "1000000"))
        #expect(recipe.shortfall(for: lend("1"), facts: facts(usdcHeld: 400_000)) == PlanMoney(symbol: "USDC", human: "0.6", atoms: "600000"))
        #expect(recipe.shortfall(for: lend("1"), facts: facts(usdcHeld: 1_000_000)) == nil)
        #expect(recipe.shortfall(for: lend("1"), facts: facts(usdcHeld: 5_000_000)) == nil)
        // "all" of nothing, a withdraw, an amount that is not one: nothing a swap could fix.
        #expect(recipe.shortfall(for: PlanWords.wish(.supply, app: "morpho", token: "USDC", amount: .all), facts: facts()) == nil)
        #expect(recipe.shortfall(for: PlanWords.wish(.withdraw, app: "morpho", token: "USDC", amount: .exact("1")), facts: facts()) == nil)
        #expect(recipe.shortfall(for: lend("1.0000001"), facts: facts()) == nil)
        #expect(recipe.shortfall(for: lend("x"), facts: facts()) == nil)
        // The other recipes are never short.
        #expect(WrapRecipe().shortfall(for: PlanWords.wish(.wrap, app: PlanWish.wrapped, token: "ETH", amount: .exact("9")), facts: facts()) == nil)
    }

    // MARK: The plan, through the door

    @Test func aLendFromAWalletWithOnlyEthIsOnePlanOfThreeStepsSignedOnce() async throws {
        let plan = try await fundedPlan()
        #expect(plan.steps.map(\.reading.kind) == [.swap, .approve, .supply])
        #expect(plan.steps.map(\.id) == [0, 1, 2])
        #expect(plan.steps.map(\.app) == ["uniswap", "morpho", "morpho"])
        #expect(plan.line == "Lend 1 USDC on Morpho")
        #expect(plan.arrives.line == "1 USDC in Morpho")

        let auth = Asked()
        let confirmation = try await SendGuard.confirm(plan, authenticator: auth, holder: { .standIn }, prices: chain())
        #expect(auth.reasons == ["Swap 0.000738 ETH, then lend 1 USDC on Morpho"])
        #expect(SendGuard.sentence(for: plan) == "Swap 0.000738 ETH, then lend 1 USDC on Morpho")

        // In order, once each, each permit for its own transaction.
        #expect(throws: PlanGuardError.self) { try SendGuard.issue(forStep: 1, of: plan, confirmation: confirmation) }
        #expect(throws: PlanGuardError.self) { try SendGuard.issue(forStep: 2, of: plan, confirmation: confirmation) }
        for index in 0..<3 {
            #expect(try SendGuard.issue(forStep: index, of: plan, confirmation: confirmation).tx == plan.steps[index].tx)
        }
        #expect(auth.reasons.count == 1)
        #expect(!SendGuard.isOpen(confirmation))
    }

    @Test func aWalletThatHoldsPartOfItSwapsOnlyForTheRest() async throws {
        let plan = try await fundedPlan(usdcHeld: 400_000)
        #expect(plan.steps.map(\.reading.kind) == [.swap, .approve, .supply])
        #expect(plan.steps[0].reading.arrives == PlanMoney(symbol: "USDC", human: "0.6", atoms: "600000"))
        #expect(await confirmRefusal(plan) == nil)
        #expect(PlanFace.leavesLine(plan) == "\(plan.steps[0].reading.leaves!.line) and 0.4 USDC")
    }

    @Test func anAllowanceThatIsAlreadyThereLeavesTwoSteps() async throws {
        let plan = try await fundedPlan(allowance: 1_000_000)
        #expect(plan.steps.map(\.reading.kind) == [.swap, .supply])
        #expect(await confirmRefusal(plan) == nil)
        #expect(PlanFace.count(steps: plan.steps.count, phase: .ready) == "2 steps, signed once")
    }

    @Test func theMakerPutsTheSwapInFrontByItself() async throws {
        // Morpho's own view calls are not in this fake chain, so the maker's whole path is
        // run through a recipe whose facts are given: the same composition, by the maker.
        let wish = lend("1")
        let eth: Decimal = 50_000_000_000_000_000
        let plan = try await PlanMaker.make(wish, wallet: me, chain: chain(), recipe: Given(facts: facts(eth: eth))).get()
        #expect(plan.steps.map(\.reading.kind) == [.swap, .approve, .supply])
        #expect(plan.line == "Lend 1 USDC on Morpho")
        #expect(await confirmRefusal(plan) == nil)
        // Enough USDC: no swap. Not enough ETH: both things are said. "all" of nothing: Morpho's own words.
        let rich = try await PlanMaker.make(wish, wallet: me, chain: chain(), recipe: Given(facts: facts(usdcHeld: 2_000_000))).get()
        #expect(rich.steps.map(\.reading.kind) == [.approve, .supply])
        let poor = await PlanMaker.make(wish, wallet: me, chain: chain(), recipe: Given(facts: facts(eth: 300_000_000_000_000)))
        #expect(poor.failure?.code == "fund-eth")
        let all = await PlanMaker.make(PlanWords.wish(.supply, app: "morpho", token: "USDC", amount: .all), wallet: me, chain: chain(),
                                       recipe: Given(facts: facts()))
        #expect(all.failure?.code == "morpho-empty")
    }

    // MARK: What the door refuses

    @Test func aSwapIsOnlyEverTheFirstStepOfALend() async throws {
        let plan = try await fundedPlan()
        let swap = plan.steps[0], approve = plan.steps[1], supply = plan.steps[2]
        let wrapFacts = PlanFacts(eth: 50_000_000_000_000_000, balances: ["ETH": 50_000_000_000_000_000])
        let wrap = try WrapRecipe().plan(for: PlanWords.wish(.wrap, app: PlanWish.wrapped, token: "ETH", amount: .exact("0.01")), wallet: me, facts: wrapFacts)
        let bad: [(String, Plan)] = [
            ("a swap alone", plan.with(steps: [swap])),
            ("a swap and an approval", plan.with(steps: [swap, approve])),
            ("the swap second", plan.with(steps: [renumbered(approve, 0), renumbered(swap, 1), supply])),
            ("the swap last", plan.with(steps: [renumbered(approve, 0), renumbered(supply, 1), renumbered(swap, 2)])),
            ("two swaps", plan.with(steps: [swap, renumbered(swap, 1), supply])),
            ("four steps", plan.with(steps: [swap, approve, supply, renumbered(supply, 3)])),
            ("three steps with no swap", plan.with(steps: [renumbered(approve, 0), approve, supply])),
            ("a swap in front of a wrap", wrap.with(steps: [swap, renumbered(wrap.steps[0], 1)])),
            ("a swap under another app's name", plan.with(steps: [PlanStep(id: 0, app: "morpho", title: swap.title, tx: swap.tx, reading: swap.reading), approve, supply])),
            ("a swap in front of a withdraw", try withdrawal().with(steps: [swap, renumbered(try withdrawal().steps[0], 1)])),
            ("a swap for USDC in front of a lend of WETH", try wethLend().with(steps: [swap] + (try wethLend().steps.map { renumbered($0, $0.id + 1) }))),
        ]
        for (name, plan) in bad { #expect(await confirmRefusal(plan) == "plan-unread", "\(name)") }
        #expect(await confirmRefusal(plan) == nil)
    }

    @Test func aSwapThatIsNotWhatTheCardShowsOrNotForThisLendIsRefused() async throws {
        let honest = try await fundedPlan()
        // The card would show less ETH than the bytes take.
        let lessShown = try await fundedPlan { step in
            let shown = PlanMoney(symbol: "ETH", human: "0.0001", atoms: "100000000000000")
            return PlanStep(id: 0, app: step.app, title: step.title, tx: step.tx,
                            reading: PlanReading(kind: .swap, leaves: shown, arrives: step.reading.arrives, contract: step.reading.contract,
                                                 contractName: step.reading.contractName, checks: step.reading.checks))
        }
        #expect(await confirmRefusal(lessShown) == "plan-unread")
        // A swap that takes more ETH, with the bytes and the reading agreeing: the door
        // lets it through only with that amount in the Face ID sentence.
        let bigger = try await fundedPlan { _ in
            let swap = FundRecipe.Swap(ethIn: 40_000_000_000_000_000, minimum: 1_002_005, token: usdc, deadline: Int(Date().timeIntervalSince1970) + 600)
            let tx = FundRecipe.build(swap, wallet: me)!
            return PlanStep(id: 0, app: "uniswap", title: FundRecipe.title(swap), tx: tx, reading: FundRecipe.reading(of: swap)!)
        }
        // The bytes and the reading agree, so the sentence is the true one. The door's own
        // price then refuses it before Face ID is asked: 0.04 ETH for one dollar.
        #expect(SendGuard.sentence(for: bigger) == "Swap 0.04 ETH, then lend 1 USDC on Morpho")
        #expect(await confirmRefusal(bigger) == "plan-price-off")
        // The phone's own words for those bytes, or it is not read: a title that says less.
        let titled = try await fundedPlan { step in
            PlanStep(id: 0, app: step.app, title: "Swap 0.0001 ETH for at least 1 USDC", tx: step.tx, reading: step.reading)
        }
        #expect(await confirmRefusal(titled) == "plan-unread")
        // A swap that buys more of the token than the lend takes.
        let more = try await fundedPlan { _ in
            let swap = FundRecipe.Swap(ethIn: 2_000_000_000_000_000, minimum: 2_004_009, token: usdc, deadline: Int(Date().timeIntervalSince1970) + 600)
            let tx = FundRecipe.build(swap, wallet: me)!
            return PlanStep(id: 0, app: "uniswap", title: FundRecipe.title(swap), tx: tx, reading: FundRecipe.reading(of: swap)!)
        }
        #expect(await confirmRefusal(more) == "plan-unread")
        // A swap whose payout goes to another wallet does not read for this one.
        let stranger = try await fundedPlan { step in
            let read = FundRecipe.read(step.tx, wallet: me)!
            return PlanStep(id: 0, app: step.app, title: step.title, tx: FundRecipe.build(read, wallet: other)!, reading: step.reading)
        }
        #expect(await confirmRefusal(stranger) == "plan-unread")
        // The plan's own line may not be the long sentence: it is the lend's.
        #expect(await confirmRefusal(honest.with(line: "Swap 0.000738 ETH, then lend 1 USDC on Morpho")) == "plan-unread")
        #expect(await confirmRefusal(honest) == nil)
    }

    @Test func theDoorHoldsTheSwapToChainlinksPriceByItself() async throws {
        let plan = try await fundedPlan()     // 0.000738 ETH for at least 1.002005 USDC: 1,358 dollars an ETH
        #expect(await confirmRefusal(plan, prices: chain()) == nil)
        // ETH is worth less at Chainlink: more ETH for a dollar is fair. Passes.
        #expect(await confirmRefusal(plan, prices: chain(feed: 130_000_000_000)) == nil)
        // 3% and no further: at 1,400 dollars it still passes, at 1,420 it does not.
        #expect(await confirmRefusal(plan, prices: chain(feed: 140_000_000_000)) == nil)
        #expect(await confirmRefusal(plan, prices: chain(feed: 142_000_000_000)) == "plan-price-off")
        #expect(await confirmRefusal(plan, prices: chain(feed: 250_000_000_000)) == "plan-price-off")
        // No second price, no signature: an old answer, no answer, no network.
        #expect(await confirmRefusal(plan, prices: chain(feedAge: 1_900)) == "plan-price")
        #expect(await confirmRefusal(plan, prices: chain(feed: 0)) == "plan-price")
        #expect(await confirmRefusal(plan, prices: PlanChainDemo()) == "plan-price")
        #expect(await confirmRefusal(plan, prices: .unreachable) == "plan-price")
        // A plan with no swap asks for no price.
        let plain = try MorphoRecipe().plan(for: lend("1"), wallet: me, facts: facts(usdcHeld: 5_000_000))
        #expect(await confirmRefusal(plain, prices: .unreachable) == nil)
        // The dust of rounding the ETH up to a millionth is allowed for and nothing more.
        let dust = try await fundedPlan("0.001")
        #expect(dust.steps[0].reading.leaves?.atoms == "1000000000000")
        #expect(await confirmRefusal(dust) == nil)
        // Each of these can be tried again: the plan is made anew at a fresh price.
        for refusal in [SendGuard.planPrice, SendGuard.planPriceOff, SendGuard.planStale] { #expect(PlanRunner.freshPriceHelps(refusal)) }
        #expect(!PlanRunner.freshPriceHelps(SendGuard.planUnread))
    }

    @Test func aSwapPricedTooLongAgoIsNotConfirmedOrSent() async throws {
        // Made nine and a half minutes ago: thirty seconds left on the swap.
        let old = try await fundedPlan(now: Date().addingTimeInterval(-570))
        #expect(await confirmRefusal(old) == "plan-stale")
        // Already run out.
        #expect(await confirmRefusal(try await fundedPlan(now: Date().addingTimeInterval(-700))) == "plan-stale")
        // Good for longer than half an hour: a swap that could be held back.
        #expect(await confirmRefusal(try await fundedPlan(now: Date().addingTimeInterval(1_300))) == "plan-stale")
        #expect(SendGuard.planStale.sentence == "This plan's swap was priced a few minutes ago, so the app will not sign it at that price. Try again for a fresh one.")
        #expect(PlanFace.way(for: FundRecipe.noPrice(PlanMoney(symbol: "USDC", human: "1", atoms: "1000000"))) == .tryAgain)
        #expect(PlanFace.way(for: FundRecipe.noEth(PlanMoney(symbol: "USDC", human: "1", atoms: "1000000"))) == .close)

        // Confirmed in time, then the swap is asked for after it ran out: refused. The
        // steps after a swap that did land are not held to its clock.
        let plan = try await fundedPlan()
        let late = Date().addingTimeInterval(590)
        let first = try await SendGuard.confirm(plan, authenticator: Asked(), holder: { .standIn }, prices: chain())
        #expect {
            try SendGuard.issue(forStep: 0, of: plan, confirmation: first, now: late)
        } throws: { error in
            if case PlanGuardError.refused(let refusal) = error { return refusal.code == "plan-stale" }
            return false
        }
        _ = try SendGuard.issue(forStep: 0, of: plan, confirmation: first)
        _ = try SendGuard.issue(forStep: 1, of: plan, confirmation: first, now: late)
        _ = try SendGuard.issue(forStep: 2, of: plan, confirmation: first, now: late)
    }

    // MARK: The words

    @Test func aRunThatStopsSaysWhereTheMoneyIs() async throws {
        let plan = try await fundedPlan()
        #expect(PlanRunWords.stopped(plan, landed: 0) == "Nothing was sent.")
        #expect(PlanRunWords.stopped(plan, landed: 1)
                == "The swap went through and nothing else was sent. It took 0.000738 ETH and left at least 1 USDC in your wallet.")
        #expect(PlanRunWords.stopped(plan, landed: 2)
                == "The swap and the approval went through and nothing else was sent. It took 0.000738 ETH and left at least 1 USDC in your wallet. The approval lets Morpho on Base take 1 USDC and no more.")
        #expect(PlanRunWords.rejected(plan, landed: 0, step: 0) == "Your 0.000738 ETH is still in your wallet; only the network fee was spent.")
        #expect(PlanRunWords.unseen(plan, landed: 0, step: 0, sent: true)
                == "The swap may have gone through, and your 0.000738 ETH may have moved. Look at Activity on the Wallet tab before you try again.")
        #expect(PlanRunWords.rejected(.swap) == "The network rejected the swap.")
        // The swap landed and the next step was not seen: the money the swap moved is still said.
        #expect(PlanRunWords.unseen(plan, landed: 1, step: 1, sent: true)
                == "The swap went through. It took 0.000738 ETH and left at least 1 USDC in your wallet. The approval may have gone through. It moves no money by itself. Look at Activity on the Wallet tab before you try again.")
        // What it is kept under says the ETH that left.
        #expect(PlanWords.receiptLine(plan) == "Swap 0.000738 ETH, then lend 1 USDC on Morpho")
        #expect(PlanWords.receiptLine(try withdrawal()) == "Withdraw 1 USDC from Morpho")
    }

    @Test func theCardShowsWhatLeavesTheWalletAndTheFee() async throws {
        let plan = try await fundedPlan()
        #expect(PlanFace.count(steps: 3, phase: .ready) == "3 steps, signed once")
        #expect(plan.steps.map { PlanFace.caption($0.reading.kind) } == ["Swap", "Allow", "Lend"])
        #expect(PlanFace.markedApp(plan.steps[0]) == "uniswap")
        #expect(PlanFace.leavesLine(plan) == "0.000738 ETH")
        #expect(PlanFace.arrives(plan).line == "1 USDC in Morpho")
        #expect(PlanFace.fee(plan) == "0.20% of the swap")
        #expect(PlanFace.status(.working(step: 0, .sending), plan: plan) == "Swapping")
        #expect(PlanFace.hashRows(["0x" + String(repeating: "a", count: 64)], plan: plan).first?.word == "Swap")
        // A plan with no swap is as it was: no fee row, the token in the Leaves row.
        let plain = try MorphoRecipe().plan(for: lend("1"), wallet: me, facts: facts(usdcHeld: 5_000_000))
        #expect(PlanFace.fee(plain) == nil)
        #expect(PlanFace.leavesLine(plain) == "1 USDC")
        #expect(PlanFace.swap(plain) == nil)
    }
}

/// Morpho's recipe with its facts given, so the maker's own composition can be run without
/// Morpho's view calls. Everything else is Morpho's.
private struct Given: PlanRecipe {
    let facts: PlanFacts
    private let morpho = MorphoRecipe()
    var offers: [PlanOffer] { morpho.offers }
    func facts(for wish: PlanWish, wallet: String, chain: PlanChainReading) async throws -> PlanFacts { facts }
    func plan(for wish: PlanWish, wallet: String, facts: PlanFacts) throws -> Plan { try morpho.plan(for: wish, wallet: wallet, facts: facts) }
    func reading(of tx: EvmTx, wallet: String) -> PlanReading? { morpho.reading(of: tx, wallet: wallet) }
    func wish(in tx: EvmTx, wallet: String) -> PlanWish? { morpho.wish(in: tx, wallet: wallet) }
    func shortfall(for wish: PlanWish, facts: PlanFacts) -> PlanMoney? { morpho.shortfall(for: wish, facts: facts) }
}

private extension Plan {
    func with(steps: [PlanStep]? = nil, line: String? = nil) -> Plan {
        Plan(wish: wish, wallet: wallet, steps: steps ?? self.steps, line: line ?? self.line, leaves: leaves, arrives: arrives)
    }
}

private extension Result where Failure == PlanRefusal {
    var failure: PlanRefusal? { if case .failure(let refusal) = self { return refusal }; return nil }
}
