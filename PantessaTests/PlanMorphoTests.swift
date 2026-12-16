import Foundation
import Testing
@testable import Pantessa

// Squad ios-plan (2026-12-15), lane lend: `MorphoRecipe`. No network: a fake chain of this
// file's own answers every read. Nothing is signed.
//
// The long hex strings are records, not inventions:
//   - `chainTuples` is what `idToMarketParams(id)` answered on Base on 2026-12-15, from
//     two public nodes (mainnet.base.org and base-rpc.publicnode.com), byte for byte;
//   - `viem…` is the calldata viem's encoder writes for the same call (the encoder the
//     site's builder uses), so the phone's bytes are checked against a second writer;
//   - `usdcMarketAnswer` is what `market(id)` answered at the same time.

private let wallet = "0x1234567890abcdef1234567890abcdef12345678"
private let stranger = "0x00000000000000000000000000000000000a11ce"

private enum Recorded {
    static let chainTuples: [String: String] = [
        "0x9103c3b4e834476c9a62ea009ba2c884ee42e94e6e314a26f04d312434191836":
            "000000000000000000000000833589fcd6edb6e08f4c7c32d4f71b54bda02913000000000000000000000000cbb7c0000ab88b473b1f5afd9ef808440eed33bf000000000000000000000000663becd10dae6c4a3dcd89f1d76c1174199639b900000000000000000000000046415998764c29ab2a25cbea6254146d50d226870000000000000000000000000000000000000000000000000bef55718ad60000",
        "0x84662b4f95b85d6b082b68d32cf71bb565b3f22f216a65509cc2ede7dccdfe8c":
            "00000000000000000000000042000000000000000000000000000000000000060000000000000000000000002ae3f1ec7f1f5012cfeab0185bfc7aa3cf0dec22000000000000000000000000b03855ad5afd6b8db8091dd5551cac4ed621d9e600000000000000000000000046415998764c29ab2a25cbea6254146d50d226870000000000000000000000000000000000000000000000000d1d507e40be8000",
    ]

    static let viemSupplyUsdc50 = "0xa99aad89000000000000000000000000833589fcd6edb6e08f4c7c32d4f71b54bda02913000000000000000000000000cbb7c0000ab88b473b1f5afd9ef808440eed33bf000000000000000000000000663becd10dae6c4a3dcd89f1d76c1174199639b900000000000000000000000046415998764c29ab2a25cbea6254146d50d226870000000000000000000000000000000000000000000000000bef55718ad600000000000000000000000000000000000000000000000000000000000002faf08000000000000000000000000000000000000000000000000000000000000000000000000000000000000000001234567890abcdef1234567890abcdef1234567800000000000000000000000000000000000000000000000000000000000001200000000000000000000000000000000000000000000000000000000000000000"
    static let viemWithdrawUsdc20 = "0x5c2bea49000000000000000000000000833589fcd6edb6e08f4c7c32d4f71b54bda02913000000000000000000000000cbb7c0000ab88b473b1f5afd9ef808440eed33bf000000000000000000000000663becd10dae6c4a3dcd89f1d76c1174199639b900000000000000000000000046415998764c29ab2a25cbea6254146d50d226870000000000000000000000000000000000000000000000000bef55718ad600000000000000000000000000000000000000000000000000000000000001312d0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000001234567890abcdef1234567890abcdef123456780000000000000000000000001234567890abcdef1234567890abcdef12345678"
    static let viemWithdrawUsdcAll = "0x5c2bea49000000000000000000000000833589fcd6edb6e08f4c7c32d4f71b54bda02913000000000000000000000000cbb7c0000ab88b473b1f5afd9ef808440eed33bf000000000000000000000000663becd10dae6c4a3dcd89f1d76c1174199639b900000000000000000000000046415998764c29ab2a25cbea6254146d50d226870000000000000000000000000000000000000000000000000bef55718ad600000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000028dce7907bde0000000000000000000000001234567890abcdef1234567890abcdef123456780000000000000000000000001234567890abcdef1234567890abcdef12345678"
    static let viemSupplyWeth = "0xa99aad8900000000000000000000000042000000000000000000000000000000000000060000000000000000000000002ae3f1ec7f1f5012cfeab0185bfc7aa3cf0dec22000000000000000000000000b03855ad5afd6b8db8091dd5551cac4ed621d9e600000000000000000000000046415998764c29ab2a25cbea6254146d50d226870000000000000000000000000000000000000000000000000d1d507e40be8000000000000000000000000000000000000000000000000000120a871cc002000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000001234567890abcdef1234567890abcdef1234567800000000000000000000000000000000000000000000000000000000000001200000000000000000000000000000000000000000000000000000000000000000"

    /// `market(id)` of the USDC market: supplied, supply shares, lent out, borrow shares,
    /// last update, fee.
    static let usdcTotals = ["1083257298670726", "968555827242816631433", "980564753423238", "864470795882747604776", "1797361760", "0"]
    static let wethTotals = ["3924071952986812548762", "3723780003494726678398912161", "3507766279775338646181", "3305673067933169035639520049", "1797361738", "0"]
    /// The fewest shares worth 50.25 USDC at `usdcTotals` (worked out apart from the app,
    /// with whole-number arithmetic in another language).
    static let usdcShares = "44929242921950"
    static let usdcLiquidity = "102692545247488"

    /// For the rate: `market(id)` and the rate model's `borrowRateView` at one moment.
    static let rateMarketAnswer = "0x0000000000000000000000000000000000000000000000000003d939b7f7362000000000000000000000000000000000000000000000003481859f8192718cae00000000000000000000000000000000000000000000000000037bd2d134b0ab00000000000000000000000000000000000000000000002edd0067a8041e1352000000000000000000000000000000000000000000000000000000006b2191fa0000000000000000000000000000000000000000000000000000000000000000"
    static let rateCall = "0x8c00bf6b000000000000000000000000833589fcd6edb6e08f4c7c32d4f71b54bda02913000000000000000000000000cbb7c0000ab88b473b1f5afd9ef808440eed33bf000000000000000000000000663becd10dae6c4a3dcd89f1d76c1174199639b900000000000000000000000046415998764c29ab2a25cbea6254146d50d226870000000000000000000000000000000000000000000000000bef55718ad600000000000000000000000000000000000000000000000000000003d939b7f7362000000000000000000000000000000000000000000000003481859f8192718cae00000000000000000000000000000000000000000000000000037bd2d134b0ab00000000000000000000000000000000000000000000002edd0067a8041e1352000000000000000000000000000000000000000000000000000000006b2191fa0000000000000000000000000000000000000000000000000000000000000000"
    static let rateAnswer = "0x00000000000000000000000000000000000000000000000000000000699a3283"
}

private func dec(_ digits: String) -> Decimal { Decimal(string: digits, locale: Locale(identifier: "en_US_POSIX"))! }

private func answer(_ numbers: [String]) -> String {
    "0x" + numbers.map { PlanABI.word(uint: dec($0))! }.joined()
}

/// A chain that answers only the reads the recipe should make, for one wallet and one market.
private struct FakeMorphoChain: PlanChainReading {
    struct Unexpected: Error {}
    struct Down: Error {}

    var pin: MorphoMarket = MorphoPins.usdc
    var eth: Decimal = 2_000_000_000_000_000
    var balance: Decimal = 0
    var allowance: Decimal = 0
    var positionAnswer: String = answer(["0", "0", "0"])
    var marketAnswer: String = answer(Recorded.usdcTotals)
    var rateAnswer: String?
    var down = false

    func ethBalance(_ owner: String) async throws -> Decimal {
        guard !down else { throw Down() }
        guard owner == wallet else { throw Unexpected() }
        return eth
    }

    func balance(token: String, owner: String) async throws -> Decimal {
        guard token == pin.loanToken, owner == wallet else { throw Unexpected() }
        return balance
    }

    func allowance(token: String, owner: String, spender: String) async throws -> Decimal {
        guard token == pin.loanToken, owner == wallet, spender == MorphoPins.singleton else { throw Unexpected() }
        return allowance
    }

    func call(to: String, data: String) async throws -> String {
        let id = String(pin.id.dropFirst(2))
        let owner = String(repeating: "0", count: 24) + wallet.dropFirst(2)
        if to == MorphoPins.singleton, data == "0x93c52062" + id + owner { return positionAnswer }
        if to == MorphoPins.singleton, data == "0x5c60e39a" + id { return marketAnswer }
        if to == pin.irm, data.hasPrefix("0x8c00bf6b"), let rateAnswer {
            if marketAnswer == Recorded.rateMarketAnswer, data != Recorded.rateCall { throw Unexpected() }
            return rateAnswer
        }
        throw Unexpected()
    }
}

private func facts(
    _ market: MorphoMarket = MorphoPins.usdc,
    eth: Decimal = 2_000_000_000_000_000,
    balance: Decimal = 0,
    allowance: Decimal = 0,
    supplied: Decimal = 0,
    shares: Decimal = 0,
    liquidity: Decimal = 100_000_000_000
) -> PlanFacts {
    var facts = PlanFacts()
    facts.eth = eth
    facts.balances[market.token] = balance
    facts.allowances[PlanFacts.allowanceKey(token: market.token, spender: MorphoPins.singleton)] = allowance
    facts.positions[PlanFacts.positionKey(app: "morpho", market: nil, token: market.token)] = supplied
    facts.positions[PlanFacts.positionKey(app: "morpho", market: market.id, token: market.token)] = supplied
    facts.positions[MorphoRecipe.sharesKey(market)] = shares
    facts.positions[MorphoRecipe.liquidityKey(market)] = liquidity
    return facts
}

private func lend(_ amount: String, _ token: String = "USDC") -> PlanWish {
    PlanWords.wish(.supply, app: "morpho", token: token, amount: .exact(amount))
}

private func takeBack(_ amount: String, _ token: String = "USDC") -> PlanWish {
    PlanWords.wish(.withdraw, app: "morpho", token: token, amount: .exact(amount))
}

private func refusal(_ wish: PlanWish, _ facts: PlanFacts, wallet owner: String = wallet) -> PlanRefusal? {
    do {
        _ = try MorphoRecipe().plan(for: wish, wallet: owner, facts: facts)
        return nil
    } catch let refusal as PlanRefusal {
        return refusal
    } catch {
        return PlanRefusal(code: "not-a-refusal", sentence: "\(error)")
    }
}

/// The words of a transaction's calldata after the selector.
private func words(_ tx: EvmTx) -> [String] {
    let body = Array((tx.data ?? "").dropFirst(10))
    return stride(from: 0, to: body.count, by: 64).map { String(body[$0..<min($0 + 64, body.count)]) }
}

private func with(_ tx: EvmTx, word index: Int, _ change: (String) -> String) -> EvmTx {
    var all = words(tx)
    all[index] = change(all[index])
    return EvmTx(to: tx.to, data: String((tx.data ?? "").prefix(10)) + all.joined(), value: tx.value, chainId: tx.chainId)
}

/// The top four bits of a word, turned over.
private func highFlip(_ word: String) -> String { (word.first == "0" ? "f" : "0") + word.dropFirst() }
/// The lowest bit of a word, turned over.
private func lowFlip(_ word: String) -> String {
    let last = word.last!.hexDigitValue! ^ 1
    return word.dropLast() + String(last, radix: 16)
}

struct PlanMorphoTests {
    let recipe = MorphoRecipe()

    // MARK: The pins

    @Test func everyPinProvesItself() {
        #expect(MorphoPins.markets.count == 2)
        #expect(Set(MorphoPins.markets.map(\.token)).count == MorphoPins.markets.count, "one market per token")
        for market in MorphoPins.markets {
            // (b) keccak256 of the ABI-encoded tuple, with the app's own Keccak, is the id.
            #expect(market.computedId == market.id, "\(market.label)")
            #expect(market.id.count == 66 && market.id == market.id.lowercased())
            // (a) the tuple is, byte for byte, what idToMarketParams answered on Base.
            #expect(market.words?.joined() == Recorded.chainTuples[market.id], "\(market.label)")
            for address in [market.loanToken, market.collateralToken, market.oracle, market.irm] {
                #expect(StrictASCII.address(address) == address, "lowercase and whole: \(address)")
            }
            // The door finds an approval's token this way (lane guard): the same address.
            #expect(PinnedBase.swapToken(market.token)?.address == market.loanToken)
            #expect(PinnedBase.swapToken(market.token)?.decimals == market.decimals)
            #expect(market.read == "2026-12-15")
            #expect(MorphoPins.market(token: market.token.lowercased()) == market)
            #expect(MorphoPins.market(id: market.id.uppercased().replacingOccurrences(of: "0X", with: "0x")) == market)
        }
        #expect(MorphoPins.usdc.loanToken == PinnedBase.usdc)
        #expect(MorphoPins.usdc.collateralToken == PinnedBase.cbbtc)
        #expect(MorphoPins.weth.loanToken == PinnedBase.weth)
        #expect(MorphoPins.usdc.label == "USDC, backed by cbBTC")
        #expect(MorphoPins.singleton == "0xbbbbbbbbbb9cc5e90e3b3af64bdaf62c37eeffcb")
    }

    @Test func aTypoInAPinDoesNotProveItself() {
        let pin = MorphoPins.usdc
        let wrong = MorphoMarket(id: pin.id, token: pin.token, decimals: pin.decimals, loanToken: pin.loanToken,
                                 collateral: pin.collateral, collateralToken: pin.collateralToken,
                                 oracle: "0x663becd10dae6c4a3dcd89f1d76c1174199639b8", irm: pin.irm, lltv: pin.lltv,
                                 label: pin.label, source: pin.source, read: pin.read)
        #expect(wrong.computedId != nil && wrong.computedId != wrong.id)
    }

    @Test func everySelectorIsDerivedHere() {
        // The site's pins (website lib/morpho-supply.ts, MORPHO_OP_SELECTORS).
        #expect(MorphoPins.selector(of: MorphoPins.supplySignature) == "a99aad89")
        #expect(MorphoPins.selector(of: MorphoPins.withdrawSignature) == "5c2bea49")
        #expect(MorphoPins.supplySelector == MorphoPins.selector(of: MorphoPins.supplySignature))
        #expect(MorphoPins.withdrawSelector == MorphoPins.selector(of: MorphoPins.withdrawSignature))
        #expect(MorphoPins.positionSelector == MorphoPins.selector(of: MorphoPins.positionSignature))
        #expect(MorphoPins.marketSelector == MorphoPins.selector(of: MorphoPins.marketSignature))
        #expect(MorphoPins.idToMarketParamsSelector == MorphoPins.selector(of: MorphoPins.idToMarketParamsSignature))
        #expect(MorphoPins.borrowRateViewSelector == MorphoPins.selector(of: MorphoPins.borrowRateViewSignature))
        #expect(PlanApprove.selector == MorphoPins.selector(of: "approve(address,uint256)"))
    }

    @Test func offersLendAndWithdrawForThePinnedTokens() {
        #expect(recipe.offers == [
            PlanOffer(verb: .supply, app: "morpho", tokens: ["USDC", "WETH"]),
            PlanOffer(verb: .withdraw, app: "morpho", tokens: ["USDC", "WETH"]),
        ])
        #expect(recipe.takes(lend("50")))
        #expect(recipe.takes(takeBack("50", "WETH")))
        #expect(!recipe.takes(lend("50", "DAI")))
        #expect(!recipe.takes(PlanWords.wish(.wrap, app: PlanWish.wrapped, token: "ETH", amount: .exact("1"))))
        #expect(PlanRecipes.recipe(for: lend("50")) is MorphoRecipe)
    }

    // MARK: The bytes

    @Test func thePhoneWritesTheBytesViemWrites() {
        #expect(MorphoCall.supply(MorphoPins.usdc, assets: 50_000_000).build(wallet: wallet)?.data == Recorded.viemSupplyUsdc50)
        #expect(MorphoCall.withdraw(MorphoPins.usdc, assets: 20_000_000).build(wallet: wallet)?.data == Recorded.viemWithdrawUsdc20)
        #expect(MorphoCall.withdrawShares(MorphoPins.usdc, shares: dec(Recorded.usdcShares)).build(wallet: wallet)?.data == Recorded.viemWithdrawUsdcAll)
        #expect(MorphoCall.supply(MorphoPins.weth, assets: dec("1300000000000000000")).build(wallet: wallet)?.data == Recorded.viemSupplyWeth)
        let tx = MorphoCall.supply(MorphoPins.usdc, assets: 50_000_000).build(wallet: wallet)
        #expect(tx?.to == MorphoPins.singleton)
        #expect(tx?.value == "0")
        #expect(tx?.chainId == 8453)
        // Never a zero amount, never one past what an exact approval can cover.
        #expect(MorphoCall.supply(MorphoPins.usdc, assets: 0).build(wallet: wallet) == nil)
        #expect(MorphoCall.supply(MorphoPins.usdc, assets: PlanApprove.most).build(wallet: wallet) == nil)
        #expect(MorphoCall.withdraw(MorphoPins.usdc, assets: 0).build(wallet: wallet) == nil)
        #expect(MorphoCall.withdrawShares(MorphoPins.usdc, shares: 0).build(wallet: wallet) == nil)
        #expect(MorphoCall.supply(MorphoPins.usdc, assets: 1).build(wallet: "0x1234") == nil)
    }

    // MARK: Shares

    @Test func sharesBecomeAssetsAsMorphoCountsThem() throws {
        let usdc = Recorded.usdcTotals.map { MorphoWide(atoms: dec($0))! }
        let shares = try #require(MorphoWide(atoms: dec(Recorded.usdcShares)))
        #expect(MorphoShares.toAssetsDown(shares, totalAssets: usdc[0], totalShares: usdc[1]).atoms == 50_250_000)
        #expect(MorphoShares.toSharesUp(MorphoWide(50_250_000), totalAssets: usdc[0], totalShares: usdc[1]).atoms == dec(Recorded.usdcShares))
        // One share fewer is worth less than the whole: rounding is down.
        let fewer = try #require(shares.minus(MorphoWide(1)))
        #expect(MorphoShares.toAssetsDown(fewer, totalAssets: usdc[0], totalShares: usdc[1]).atoms == 50_249_999)

        // WETH: the product runs to 50 digits, past what Decimal holds. Still exact.
        let weth = Recorded.wethTotals.map { MorphoWide(atoms: dec($0))! }
        let big = try #require(MorphoWide(atoms: dec("1234567890123456789012345678")))
        #expect(MorphoShares.toAssetsDown(big, totalAssets: weth[0], totalShares: weth[1]).atoms == dec("1300971922923755002290"))
        #expect(MorphoShares.toSharesUp(MorphoWide(1_300_000_000_000_000_000), totalAssets: weth[0], totalShares: weth[1]).atoms == dec("1233645575958024060930509"))

        // An empty market: one atom is a million shares, and nothing is worth nothing.
        #expect(MorphoShares.toAssetsDown(.zero, totalAssets: .zero, totalShares: .zero).isZero)
        #expect(MorphoShares.toSharesUp(MorphoWide(1), totalAssets: .zero, totalShares: .zero).atoms == 1_000_000)
        #expect(MorphoShares.toAssetsDown(MorphoWide(1_999_999), totalAssets: .zero, totalShares: .zero).atoms == 1)
    }

    @Test func wideNumbersAreExact() throws {
        let a = try #require(MorphoWide(hex: "ffffffffffffffffffffffffffffffff"))
        let square = a * a
        #expect(square.hex == "fffffffffffffffffffffffffffffffe00000000000000000000000000000001")
        #expect(square.divided(by: a)?.quotient == a)
        #expect(square.divided(by: a)?.remainder.isZero == true)
        #expect((square + MorphoWide(5)).divided(by: a)?.remainder == MorphoWide(5))
        #expect(a.divided(by: .zero) == nil)
        #expect(MorphoWide(7).minus(MorphoWide(9)) == nil)
        #expect(MorphoWide(9).minus(MorphoWide(7)) == MorphoWide(2))
        #expect(MorphoWide(hex: "") == nil)
        #expect(MorphoWide(hex: "0x10") == nil)
        #expect(MorphoWide(hex: "000000") == .zero)
        #expect(MorphoWide(hex: "000000")?.hex == "0")
        #expect(MorphoWide(4_294_967_296).word == String(repeating: "0", count: 55) + "100000000")
        #expect(MorphoWide(atoms: dec("1.5")) == nil)
    }

    // MARK: Facts

    @Test func factsReadTheWalletAndThePosition() async throws {
        var chain = FakeMorphoChain()
        chain.balance = 120_000_000
        chain.allowance = 7
        chain.positionAnswer = answer([Recorded.usdcShares, "0", "0"])
        let read = try await recipe.facts(for: takeBack("50"), wallet: wallet, chain: chain)
        #expect(read.eth == 2_000_000_000_000_000)
        #expect(read.balances == ["USDC": 120_000_000])
        #expect(read.allowances == [PlanFacts.allowanceKey(token: "USDC", spender: MorphoPins.singleton): 7])
        #expect(read.positions[PlanFacts.positionKey(app: "morpho", market: nil, token: "USDC")] == 50_250_000)
        #expect(read.positions[PlanFacts.positionKey(app: "morpho", market: MorphoPins.usdc.id, token: "USDC")] == 50_250_000)
        #expect(read.positions[MorphoRecipe.sharesKey(MorphoPins.usdc)] == dec(Recorded.usdcShares))
        #expect(read.positions[MorphoRecipe.liquidityKey(MorphoPins.usdc)] == dec(Recorded.usdcLiquidity))
        #expect(read.positions.count == 4)
    }

    @Test func factsRefuseAnAnswerTheyCannotRead() async {
        func code(_ change: (inout FakeMorphoChain) -> Void) async -> String? {
            var chain = FakeMorphoChain()
            change(&chain)
            do {
                _ = try await recipe.facts(for: lend("50"), wallet: wallet, chain: chain)
                return nil
            } catch let refusal as PlanRefusal {
                return refusal.code
            } catch {
                return "thrown"
            }
        }
        #expect(await code { _ in } == nil)
        #expect(await code { $0.positionAnswer = "0x" } == "morpho-unreadable")
        #expect(await code { $0.positionAnswer = answer(["0"]) } == "morpho-unreadable")
        #expect(await code { $0.positionAnswer = answer(["0", "0", "0", "0"]) } == "morpho-unreadable")
        #expect(await code { $0.marketAnswer = answer(["0"]) } == "morpho-unreadable")
        #expect(await code { $0.marketAnswer = "0x" + String(repeating: "0", count: 384) } == "morpho-unreadable", "a market never created")
        #expect(await code { $0.marketAnswer = "0x" + String(repeating: "f", count: 64) + String(answer(Recorded.usdcTotals).dropFirst(66)) } == "morpho-unreadable", "a total past uint128")
        #expect(await code { $0.marketAnswer = "nonsense" } == "morpho-unreadable")
        #expect(await code { $0.down = true } == "thrown")
        // A token with no pinned market never reaches the chain.
        do {
            _ = try await recipe.facts(for: lend("50", "DAI"), wallet: wallet, chain: FakeMorphoChain())
            Issue.record("DAI has no market")
        } catch {
            #expect((error as? PlanRefusal)?.code == "morpho-no-market")
        }
    }

    // MARK: Supply

    @Test func supplyWithAnApproval() throws {
        let plan = try recipe.plan(for: lend("50"), wallet: wallet, facts: facts(balance: 120_000_000, allowance: 49_999_999))
        #expect(plan.steps.count == 2)
        #expect(plan.steps.map(\.id) == [0, 1])
        #expect(plan.steps.map(\.app) == ["morpho", "morpho"])
        #expect(plan.steps.map(\.title) == ["Let Morpho take 50 USDC", "Lend 50 USDC"])
        #expect(plan.line == "Lend 50 USDC on Morpho")
        #expect(plan.wallet == wallet)
        #expect(plan.leaves == PlanMoney(symbol: "USDC", human: "50", atoms: "50000000"))
        #expect(plan.arrives == PlanMoney(symbol: "USDC", human: "50", atoms: "50000000", place: "in Morpho"))
        #expect(plan.arrives.line == "50 USDC in Morpho")

        let approve = plan.steps[0]
        #expect(approve.tx.to == PinnedBase.usdc)
        #expect(approve.tx.value == "0")
        let read = try #require(PlanApprove.read(approve.tx))
        #expect(read.spender == MorphoPins.singleton)
        #expect(read.atoms == 50_000_000)
        #expect(approve.reading == PlanReading(
            kind: .approve, leaves: nil, arrives: nil, contract: PinnedBase.usdc, contractName: "USDC on Base",
            checks: ["Only Morpho on Base may take it", "The approval is for exactly 50 USDC", "Nothing leaves your wallet in this step"]
        ))

        let supply = plan.steps[1]
        #expect(supply.tx.data == Recorded.viemSupplyUsdc50)
        #expect(supply.tx.to == MorphoPins.singleton)
        #expect(supply.reading == PlanReading(
            kind: .supply,
            leaves: PlanMoney(symbol: "USDC", human: "50", atoms: "50000000"),
            arrives: PlanMoney(symbol: "USDC", human: "50", atoms: "50000000", place: "in Morpho"),
            contract: MorphoPins.singleton, contractName: "Morpho on Base",
            checks: ["Goes to Morpho on Base", "Into the USDC market backed by cbBTC", "Lends exactly 50 USDC", "Only your wallet can take it back"]
        ))
        for step in plan.steps {
            #expect(recipe.reading(of: step.tx, wallet: wallet) == step.reading)
            #expect(step.tx.chainId == WalletChain.base)
        }
    }

    @Test func supplyLeavesTheApprovalOutWhenTheChainAlreadyAllowsEnough() throws {
        // The last is an unlimited approval somebody gave before: 2^256 - 1.
        for allowance in [Decimal(50_000_000), 50_000_001, dec("115792089237316195423570985008687907853269984665640564039457584007913129639935")] {
            let plan = try recipe.plan(for: lend("50"), wallet: wallet, facts: facts(balance: 50_000_000, allowance: allowance))
            #expect(plan.steps.count == 1)
            #expect(plan.steps[0].id == 0)
            #expect(plan.steps[0].reading.kind == .supply)
            #expect(plan.steps[0].tx.data == Recorded.viemSupplyUsdc50)
        }
    }

    @Test func supplyAllIsTheWholeWalletBalance() throws {
        let wish = PlanWords.wish(.supply, app: "morpho", token: "USDC", amount: .all)
        let plan = try recipe.plan(for: wish, wallet: wallet, facts: facts(balance: 120_500_001))
        #expect(plan.line == "Lend 120.500001 USDC on Morpho")
        #expect(plan.steps.count == 2)
        #expect(PlanApprove.read(plan.steps[0].tx)?.atoms == 120_500_001)
        #expect(MorphoCall.read(plan.steps[1].tx, wallet: wallet) == .supply(MorphoPins.usdc, assets: 120_500_001))
        #expect(plan.wish.words == "Lend all my USDC on Morpho")
    }

    @Test func supplyWethIntoItsOwnMarket() throws {
        let plan = try recipe.plan(for: lend("1.3", "WETH"), wallet: wallet, facts: facts(MorphoPins.weth, balance: dec("2000000000000000000")))
        #expect(plan.steps.count == 2)
        #expect(plan.steps[0].tx.to == PinnedBase.weth)
        #expect(plan.steps[0].reading.checks[1] == "The approval is for exactly 1.3 WETH")
        #expect(plan.steps[1].tx.data == Recorded.viemSupplyWeth)
        #expect(plan.steps[1].reading.checks[1] == "Into the WETH market backed by cbETH")
        #expect(plan.line == "Lend 1.3 WETH on Morpho")
        // A wish that names the pinned market by its id is the same wish.
        var named = lend("1.3", "WETH")
        named.market = MorphoPins.weth.id
        #expect(try recipe.plan(for: named, wallet: wallet, facts: facts(MorphoPins.weth, balance: dec("2000000000000000000"))).steps == plan.steps)
    }

    // MARK: Withdraw

    @Test func withdrawAnExactAmountUsesAssets() throws {
        let plan = try recipe.plan(for: takeBack("20"), wallet: wallet, facts: facts(supplied: 50_250_000, shares: dec(Recorded.usdcShares)))
        #expect(plan.steps.count == 1, "a withdraw never carries an approval")
        #expect(plan.steps[0].tx.data == Recorded.viemWithdrawUsdc20)
        #expect(plan.steps[0].title == "Withdraw 20 USDC")
        #expect(plan.line == "Withdraw 20 USDC from Morpho")
        #expect(plan.leaves == PlanMoney(symbol: "USDC", human: "20", atoms: "20000000", place: "in Morpho"))
        #expect(plan.arrives == PlanMoney(symbol: "USDC", human: "20", atoms: "20000000"))
        #expect(plan.steps[0].reading == PlanReading(
            kind: .withdraw,
            leaves: PlanMoney(symbol: "USDC", human: "20", atoms: "20000000", place: "in Morpho"),
            arrives: PlanMoney(symbol: "USDC", human: "20", atoms: "20000000"),
            contract: MorphoPins.singleton, contractName: "Morpho on Base",
            checks: ["Comes from Morpho on Base", "Out of the USDC market backed by cbBTC", "Takes back exactly 20 USDC", "Paid to your wallet and no one else"]
        ))
        // The whole position, asked for as a number, is still a withdraw of assets.
        let whole = try recipe.plan(for: takeBack("50.25"), wallet: wallet, facts: facts(supplied: 50_250_000, shares: dec(Recorded.usdcShares)))
        #expect(MorphoCall.read(whole.steps[0].tx, wallet: wallet) == .withdraw(MorphoPins.usdc, assets: 50_250_000))
    }

    @Test func withdrawAllUsesSharesSoNoDustIsLeft() throws {
        let wish = PlanWords.wish(.withdraw, app: "morpho", token: "USDC", amount: .all)
        let plan = try recipe.plan(for: wish, wallet: wallet, facts: facts(supplied: 50_250_000, shares: dec(Recorded.usdcShares)))
        #expect(plan.steps.count == 1)
        #expect(plan.steps[0].tx.data == Recorded.viemWithdrawUsdcAll)
        #expect(MorphoCall.read(plan.steps[0].tx, wallet: wallet) == .withdrawShares(MorphoPins.usdc, shares: dec(Recorded.usdcShares)))
        #expect(plan.steps[0].title == "Withdraw all your USDC")
        #expect(plan.line == "Withdraw 50.25 USDC from Morpho")
        #expect(plan.leaves == PlanMoney(symbol: "USDC", human: "50.25", atoms: "50250000", place: "in Morpho"))
        #expect(plan.arrives == PlanMoney(symbol: "USDC", human: "50.25", atoms: "50250000"))
        let reading = plan.steps[0].reading
        #expect(reading.kind == .withdraw)
        #expect(reading.leaves?.line == "all your USDC in Morpho")
        #expect(reading.arrives?.line == "all your USDC")
        #expect(reading.checks == ["Comes from Morpho on Base", "Out of the USDC market backed by cbBTC", "Takes back everything you have there, with what it earned", "Paid to your wallet and no one else"])
    }

    // MARK: Refusals

    @Test func everyRefusalHasItsOwnCodeAndASentence() {
        let rich = facts(balance: 120_000_000, supplied: 50_250_000, shares: dec(Recorded.usdcShares))
        let all = PlanWords.wish(.withdraw, app: "morpho", token: "USDC", amount: .all)
        let lendAll = PlanWords.wish(.supply, app: "morpho", token: "USDC", amount: .all)
        var elsewhere = lend("50")
        elsewhere.market = "0x8793cf302b8ffd655ab97bd1c695dbd967807e8367a65cb2f4edaf1380ba1bda"
        var otherChain = lend("50")
        otherChain.chainId = 1

        let cases: [(String, PlanWish, PlanFacts, String)] = [
            ("zero", lend("0"), rich, "morpho-zero"),
            ("zero with places", takeBack("0.000000"), rich, "morpho-zero"),
            ("words", lend("fifty"), rich, "morpho-amount"),
            ("empty", lend(""), rich, "morpho-amount"),
            ("a sign", lend("-5"), rich, "morpho-amount"),
            ("two dots", lend("1.2.3"), rich, "morpho-amount"),
            ("only a dot", lend("."), rich, "morpho-amount"),
            ("a comma", takeBack("1,5"), rich, "morpho-amount"),
            ("a space", lend("5 0"), rich, "morpho-amount"),
            ("fullwidth digits", lend("５０"), rich, "morpho-amount"),
            ("an exponent", lend("1e3"), rich, "morpho-amount"),
            ("past any real amount", lend("1000000000000000000000000000000"), rich, "morpho-amount"),
            ("too precise", lend("1.0000001"), rich, "morpho-precise"),
            ("too precise to take back", takeBack("0.0000001"), rich, "morpho-precise"),
            ("more than the balance", lend("120.000001"), rich, "morpho-balance"),
            ("nothing to lend", lendAll, facts(), "morpho-empty"),
            ("more than the position", takeBack("50.250001"), rich, "morpho-position"),
            ("no position", takeBack("1"), facts(balance: 5), "morpho-no-position"),
            ("no position at all", all, facts(balance: 5), "morpho-no-position"),
            ("more than the market can pay", takeBack("50"), facts(supplied: 50_250_000, shares: dec(Recorded.usdcShares), liquidity: 49_999_999), "morpho-liquidity"),
            ("all, more than the market can pay", all, facts(supplied: 50_250_000, shares: dec(Recorded.usdcShares), liquidity: 50_249_999), "morpho-liquidity"),
            ("no ETH to lend", lend("50"), facts(eth: 0, balance: 120_000_000), "morpho-no-eth"),
            ("no ETH to withdraw", all, facts(eth: 0, supplied: 50_250_000, shares: dec(Recorded.usdcShares)), "morpho-no-eth"),
            ("no market for the token", lend("50", "DAI"), rich, "morpho-no-market"),
            ("a market the phone did not pin", elsewhere, rich, "morpho-no-market"),
            ("another chain", otherChain, rich, "no-recipe"),
            ("facts not read", lend("50"), PlanFacts(), "morpho-unreadable"),
            ("position not read", all, { var f = rich; f.positions = [:]; return f }(), "morpho-unreadable"),
            ("a balance that is not whole", lend("50"), facts(balance: dec("120000000.5")), "morpho-unreadable"),
            ("an allowance that is not a number", lend("50"), facts(balance: 120_000_000, allowance: -1), "morpho-unreadable"),
        ]
        for (name, wish, facts, code) in cases {
            let refused = refusal(wish, facts)
            #expect(refused?.code == code, "\(name)")
            if let sentence = refused?.sentence {
                #expect(sentence.hasSuffix("."), "\(name)")
                #expect(!sentence.contains("—") && !sentence.contains("–"), "\(name)")
                #expect(!sentence.lowercased().contains("yeetful"))
            }
        }
        #expect(refusal(lend("50"), rich, wallet: "not a wallet") == .noWallet)

        // The sentences a person acts on carry the number.
        #expect(refusal(lend("500"), rich)?.sentence == "You have 120 USDC in your wallet on Base. Lend that much or less.")
        #expect(refusal(lend("1"), facts())?.sentence == "You have no USDC in your wallet on Base to lend.")
        #expect(refusal(takeBack("60"), rich)?.sentence == "You have 50.25 USDC in Morpho. Withdraw that much or less.")
        #expect(refusal(takeBack("50"), facts(supplied: 50_250_000, shares: 1, liquidity: 12_500_000))?.sentence
            == "This Morpho market can pay out 12.5 USDC right now. The rest is lent out. Withdraw that much or less, or try again later.")
        #expect(refusal(lend("1.0000001"), rich)?.sentence == "USDC has 6 decimal places. Write the amount with 6 or fewer.")
        // The limits themselves are allowed.
        #expect(refusal(lend("120"), rich) == nil)
        #expect(refusal(takeBack("50.25"), rich) == nil)
        #expect(refusal(takeBack("50"), facts(supplied: 50_250_000, shares: 1, liquidity: 50_000_000)) == nil)
        #expect(refusal(lend(".5"), rich) == nil)
        #expect(refusal(lend("5."), rich) == nil)
    }

    // MARK: Reading

    private func built() throws -> [(String, EvmTx)] {
        [
            ("supply", try #require(MorphoCall.supply(MorphoPins.usdc, assets: 50_000_000).build(wallet: wallet))),
            ("withdraw", try #require(MorphoCall.withdraw(MorphoPins.usdc, assets: 20_000_000).build(wallet: wallet))),
            ("withdraw all", try #require(MorphoCall.withdrawShares(MorphoPins.usdc, shares: dec(Recorded.usdcShares)).build(wallet: wallet))),
            ("supply WETH", try #require(MorphoCall.supply(MorphoPins.weth, assets: dec("1300000000000000000")).build(wallet: wallet))),
            ("approve", try #require(PlanApprove.build(token: PinnedBase.usdc, spender: MorphoPins.singleton, atoms: 50_000_000))),
        ]
    }

    @Test func readingIsNilForAChangeInAnyWord() throws {
        for (name, tx) in try built() {
            let original = try #require(recipe.reading(of: tx, wallet: wallet), "\(name)")
            let count = words(tx).count
            #expect(count == ["supply": 10, "withdraw": 9, "withdraw all": 9, "supply WETH": 10, "approve": 2][name])
            for index in 0..<count {
                // The top of any word turned over: never read.
                #expect(recipe.reading(of: with(tx, word: index, highFlip), wallet: wallet) == nil, "\(name), word \(index), high")
                #expect(recipe.wish(in: with(tx, word: index, highFlip), wallet: wallet) == nil, "\(name), word \(index), high")
                // Every bit of the word turned over: never read.
                let inverted = with(tx, word: index) { String($0.map { Character(String(15 - $0.hexDigitValue!, radix: 16)) }) }
                #expect(recipe.reading(of: inverted, wallet: wallet) == nil, "\(name), word \(index), inverted")
                // The lowest bit turned over. Only an amount can still read, and then it
                // reads as a different amount, never as the one that was built.
                let low = with(tx, word: index, lowFlip)
                let reading = recipe.reading(of: low, wallet: wallet)
                let isAmount: Bool
                switch name {
                case "approve": isAmount = index == 1
                case "withdraw all": isAmount = index == 6
                default: isAmount = index == 5
                }
                if isAmount {
                    #expect(reading != nil, "\(name), word \(index), low")
                    if name == "withdraw all" {
                        // A count of shares is not on the card: the call differs and so
                        // does the plan's digest, which is what the confirmation is bound to.
                        #expect(MorphoCall.read(low, wallet: wallet) != MorphoCall.read(tx, wallet: wallet))
                    } else {
                        #expect(reading != original, "\(name), word \(index), low")
                    }
                } else {
                    #expect(reading == nil, "\(name), word \(index), low")
                }
                // The word replaced by any other word of the same call: never the original.
                for other in 0..<count where words(tx)[other] != words(tx)[index] {
                    let swappedTx = with(tx, word: index) { _ in words(tx)[other] }
                    let swapped = recipe.reading(of: swappedTx, wallet: wallet)
                    if name == "withdraw all", index == 6 {
                        #expect(swapped == nil || MorphoCall.read(swappedTx, wallet: wallet) != MorphoCall.read(tx, wallet: wallet), "\(name), word \(index) <- \(other)")
                    } else {
                        #expect(swapped == nil || swapped != original, "\(name), word \(index) <- \(other)")
                    }
                }
            }
        }
    }

    @Test func readingIsNilForAnythingAroundTheWords() throws {
        for (name, tx) in try built() {
            let data = try #require(tx.data)
            func changed(to: String? = nil, data newData: String? = nil, value: String? = "0", chainId: Int = 8453) -> EvmTx {
                EvmTx(to: to ?? tx.to, data: newData ?? data, value: value, chainId: chainId)
            }
            #expect(recipe.reading(of: tx, wallet: wallet) != nil, "\(name)")
            #expect(recipe.reading(of: changed(value: nil), wallet: wallet) != nil, "\(name): no value is no ETH")
            #expect(recipe.reading(of: changed(value: "0x0"), wallet: wallet) != nil, "\(name)")
            #expect(recipe.reading(of: changed(value: "1"), wallet: wallet) == nil, "\(name): ETH attached")
            #expect(recipe.reading(of: changed(value: "0x1"), wallet: wallet) == nil, "\(name): ETH attached")
            #expect(recipe.reading(of: changed(value: "00"), wallet: wallet) == nil, "\(name): a value that is not a number")
            #expect(recipe.reading(of: changed(chainId: 1), wallet: wallet) == nil, "\(name): Ethereum")
            #expect(recipe.reading(of: changed(to: stranger), wallet: wallet) == nil, "\(name): another contract")
            #expect(recipe.reading(of: changed(to: PinnedBase.dai), wallet: wallet) == nil, "\(name): another token or contract")
            #expect(recipe.reading(of: changed(data: data + "00"), wallet: wallet) == nil, "\(name): a byte after")
            #expect(recipe.reading(of: changed(data: data + String(repeating: "0", count: 64)), wallet: wallet) == nil, "\(name): a word after")
            #expect(recipe.reading(of: changed(data: String(data.dropLast(2))), wallet: wallet) == nil, "\(name): a byte short")
            #expect(recipe.reading(of: changed(data: String(data.dropLast(64))), wallet: wallet) == nil, "\(name): a word short")
            #expect(recipe.reading(of: changed(data: String(data.dropFirst(2))), wallet: wallet) == nil, "\(name): no 0x")
            #expect(recipe.reading(of: changed(data: "0x"), wallet: wallet) == nil, "\(name): no data")
            #expect(recipe.reading(of: EvmTx(to: tx.to, data: nil, value: "0", chainId: 8453), wallet: wallet) == nil, "\(name): no data at all")
            #expect(recipe.reading(of: changed(data: "0x" + "deadbeef" + data.dropFirst(10)), wallet: wallet) == nil, "\(name): another selector")
            if name != "approve" {
                // Another op of the singleton with the same words: borrow, repay, collateral.
                for selector in ["50d8cd4b", "20b76e81", "238d6579", "8720316d"] {
                    #expect(recipe.reading(of: changed(data: "0x" + selector + data.dropFirst(10)), wallet: wallet) == nil, "\(name): \(selector)")
                }
                #expect(recipe.reading(of: tx, wallet: stranger) == nil, "\(name): built for another wallet")
                #expect(recipe.reading(of: tx, wallet: "0x1234") == nil)
                // The checksummed address the site writes is the same contract.
                #expect(recipe.reading(of: changed(to: "0xBBBBBbbBBb9cC5e90e3b3Af64bdAF62C37EEFFCb"), wallet: wallet) == recipe.reading(of: tx, wallet: wallet))
            }
        }
        // A supply's words under withdraw's selector and the other way round.
        let supply = try #require(MorphoCall.supply(MorphoPins.usdc, assets: 50_000_000).build(wallet: wallet))
        let withdraw = try #require(MorphoCall.withdraw(MorphoPins.usdc, assets: 20_000_000).build(wallet: wallet))
        #expect(recipe.reading(of: EvmTx(to: supply.to, data: "0x5c2bea49" + supply.data!.dropFirst(10), value: "0", chainId: 8453), wallet: wallet) == nil)
        #expect(recipe.reading(of: EvmTx(to: withdraw.to, data: "0xa99aad89" + withdraw.data!.dropFirst(10), value: "0", chainId: 8453), wallet: wallet) == nil)
    }

    @Test func supplyDataMustBeEmptyAndCanonical() throws {
        let supply = try #require(MorphoCall.supply(MorphoPins.usdc, assets: 50_000_000).build(wallet: wallet))
        let zero = String(repeating: "0", count: 64)
        // A callback's bytes after the head: one word of data, length 32.
        let withData = with(supply, word: 9) { _ in String(repeating: "0", count: 62) + "20" }
        let longer = EvmTx(to: supply.to, data: withData.data! + String(repeating: "ab", count: 32), value: "0", chainId: 8453)
        #expect(recipe.reading(of: longer, wallet: wallet) == nil)
        // The offset pointing somewhere else, with the empty length where it points.
        let moved = with(supply, word: 8) { _ in String(repeating: "0", count: 61) + "140" }
        #expect(recipe.reading(of: EvmTx(to: supply.to, data: moved.data! + zero, value: "0", chainId: 8453), wallet: wallet) == nil)
        #expect(recipe.reading(of: moved, wallet: wallet) == nil)
        // Both assets and shares given, or neither.
        #expect(recipe.reading(of: with(supply, word: 6) { _ in String(repeating: "0", count: 63) + "5" }, wallet: wallet) == nil)
        #expect(recipe.reading(of: with(supply, word: 5) { _ in zero }, wallet: wallet) == nil)
        let withdraw = try #require(MorphoCall.withdraw(MorphoPins.usdc, assets: 20_000_000).build(wallet: wallet))
        #expect(recipe.reading(of: with(withdraw, word: 6) { _ in String(repeating: "0", count: 63) + "5" }, wallet: wallet) == nil)
        #expect(recipe.reading(of: with(withdraw, word: 5) { _ in zero }, wallet: wallet) == nil)
    }

    @Test func aDifferentReceiverOrOwnerIsNeverRead() throws {
        let other = String(repeating: "0", count: 24) + stranger.dropFirst(2)
        for call in [MorphoCall.withdraw(MorphoPins.usdc, assets: 20_000_000), .withdrawShares(MorphoPins.usdc, shares: 5_000)] {
            let tx = try #require(call.build(wallet: wallet))
            #expect(recipe.reading(of: with(tx, word: 8) { _ in other }, wallet: wallet) == nil, "paid to a stranger")
            #expect(recipe.reading(of: with(tx, word: 7) { _ in other }, wallet: wallet) == nil, "from a stranger's position")
            #expect(recipe.reading(of: with(tx, word: 8) { _ in other }, wallet: stranger) == nil, "the stranger does not own it")
            #expect(recipe.wish(in: with(tx, word: 8) { _ in other }, wallet: wallet) == nil)
        }
        let supply = try #require(MorphoCall.supply(MorphoPins.usdc, assets: 50_000_000).build(wallet: wallet))
        #expect(recipe.reading(of: with(supply, word: 7) { _ in other }, wallet: wallet) == nil, "lent into a stranger's name")
        #expect(recipe.reading(of: with(supply, word: 7) { _ in String(repeating: "0", count: 64) }, wallet: wallet) == nil)
    }

    @Test func onlyAnExactApprovalToMorphoOfAPinnedTokenIsRead() throws {
        let good = try #require(PlanApprove.build(token: PinnedBase.usdc, spender: MorphoPins.singleton, atoms: 50_000_000))
        #expect(recipe.reading(of: good, wallet: wallet)?.kind == .approve)
        #expect(recipe.reading(of: try #require(PlanApprove.build(token: PinnedBase.weth, spender: MorphoPins.singleton, atoms: 5)), wallet: wallet)?.contractName == "WETH on Base")
        // A wrong spender: the swap router, a stranger, the token itself.
        for spender in [PinnedBase.router, stranger, PinnedBase.usdc] {
            let tx = try #require(PlanApprove.build(token: PinnedBase.usdc, spender: spender, atoms: 50_000_000))
            #expect(recipe.reading(of: tx, wallet: wallet) == nil, "\(spender)")
        }
        // An unlimited approval, and one a little under it.
        let spender = String(repeating: "0", count: 24) + MorphoPins.singleton.dropFirst(2)
        for amount in [String(repeating: "f", count: 64), "0" + String(repeating: "f", count: 63), String(repeating: "0", count: 32) + String(repeating: "f", count: 32), String(repeating: "0", count: 64)] {
            let tx = EvmTx(to: PinnedBase.usdc, data: "0x095ea7b3" + spender + amount, value: "0", chainId: 8453)
            #expect(recipe.reading(of: tx, wallet: wallet) == nil, "\(amount)")
        }
        // A token with no pinned market, and the collateral of one.
        for token in [PinnedBase.dai, PinnedBase.usdbc, PinnedBase.cbbtc, MorphoPins.weth.collateralToken, MorphoPins.singleton] {
            let tx = try #require(PlanApprove.build(token: token, spender: MorphoPins.singleton, atoms: 50_000_000))
            #expect(recipe.reading(of: tx, wallet: wallet) == nil, "\(token)")
        }
        #expect(recipe.reading(of: try #require(PlanApprove.build(token: PinnedBase.usdc, spender: MorphoPins.singleton, atoms: 50_000_000, chainId: 1)), wallet: wallet) == nil)
        // An approval is never a wish: the phone decides its own approvals.
        #expect(recipe.wish(in: good, wallet: wallet) == nil)
    }

    // MARK: Wish

    @Test func wishReadsItsOwnBuildsBackAsTheSameWish() throws {
        let rich = facts(balance: 120_000_000, supplied: 50_250_000, shares: dec(Recorded.usdcShares))
        let richWeth = facts(MorphoPins.weth, balance: dec("2000000000000000000"), supplied: dec("1500000000000000000"), shares: dec("1423000000000000000000000"), liquidity: dec("416305673211473902581"))
        let wishes: [(PlanWish, PlanFacts)] = [
            (lend("50"), rich),
            (lend("0.000001"), rich),
            (takeBack("20"), rich),
            (takeBack("50.25"), rich),
            (PlanWords.wish(.withdraw, app: "morpho", token: "USDC", amount: .all), rich),
            (lend("1.3", "WETH"), richWeth),
            (lend("0.000000000000000001", "WETH"), richWeth),
            (takeBack("0.123456789012345678", "WETH"), richWeth),
            (PlanWords.wish(.withdraw, app: "morpho", token: "WETH", amount: .all), richWeth),
        ]
        for (wish, facts) in wishes {
            let plan = try recipe.plan(for: wish, wallet: wallet, facts: facts)
            let last = try #require(plan.steps.last)
            #expect(recipe.wish(in: last.tx, wallet: wallet) == wish, "\(wish.words)")
            #expect(PlanRecipes.wish(in: last.tx, wallet: wallet) == wish, "\(wish.words)")
            #expect(recipe.wish(in: last.tx, wallet: stranger) == nil, "\(wish.words): built for another wallet")
            for step in plan.steps.dropLast() {
                #expect(recipe.wish(in: step.tx, wallet: wallet) == nil, "an approval is not a wish")
            }
            // The wish read back builds the very same bytes.
            let again = try recipe.plan(for: try #require(recipe.wish(in: last.tx, wallet: wallet)), wallet: wallet, facts: facts)
            #expect(again.steps == plan.steps)
            #expect(again.digest == plan.digest)
        }
        // A whole amount typed with places reads back in the phone's own shape.
        let padded = try recipe.plan(for: lend("50.000000"), wallet: wallet, facts: rich)
        #expect(recipe.wish(in: try #require(padded.steps.last).tx, wallet: wallet) == lend("50"))
    }

    @Test func wishReadsTheSitesTransactionAndOnlyAPinnedMarket() throws {
        // What the site sends: a checksummed address, viem's bytes, value "0".
        let site = EvmTx(to: "0xBBBBBbbBBb9cC5e90e3b3Af64bdAF62C37EEFFCb", data: Recorded.viemSupplyUsdc50, value: "0", chainId: 8453)
        let wish = try #require(recipe.wish(in: site, wallet: wallet))
        #expect(wish == PlanWish(verb: .supply, app: "morpho", token: "USDC", amount: .exact("50"), market: nil, words: "Lend 50 USDC on Morpho"))
        #expect(recipe.wish(in: EvmTx(to: site.to, data: Recorded.viemWithdrawUsdcAll, value: nil, chainId: 8453), wallet: wallet)
            == PlanWish(verb: .withdraw, app: "morpho", token: "USDC", amount: .all, market: nil, words: "Withdraw all my USDC from Morpho"))
        #expect(recipe.wish(in: EvmTx(to: site.to, data: Recorded.viemSupplyUsdc50, value: "0", chainId: 1), wallet: wallet) == nil, "the site's Ethereum")

        // Markets the phone did not pin. The first is a real one from the site's own list
        // today (USDC backed by WETH on Base); the rest are the pinned tuple with one field
        // of another market.
        let pinned = try #require(MorphoPins.usdc.words)
        func supply(_ tuple: [String]) -> EvmTx {
            EvmTx(to: MorphoPins.singleton, data: "0xa99aad89" + tuple.joined() + words(site).dropFirst(5).joined(), value: "0", chainId: 8453)
        }
        #expect(recipe.wish(in: supply(pinned), wallet: wallet) == wish)
        let wethWord = String(repeating: "0", count: 24) + PinnedBase.weth.dropFirst(2)
        let lltv77 = PlanABI.word(uint: dec("770000000000000000"))!
        let unpinned: [[String]] = [
            [pinned[0], wethWord, pinned[2], pinned[3], pinned[4]],
            [pinned[0], pinned[1], pinned[2], pinned[3], lltv77],
            [pinned[0], pinned[1], try #require(MorphoPins.weth.words)[2], pinned[3], pinned[4]],
            [wethWord, pinned[1], pinned[2], pinned[3], pinned[4]],
            [pinned[0], pinned[1], pinned[2], String(repeating: "0", count: 64), pinned[4]],
            [pinned[1], pinned[0], pinned[2], pinned[3], pinned[4]],
        ]
        for tuple in unpinned {
            #expect(recipe.wish(in: supply(tuple), wallet: wallet) == nil)
            #expect(recipe.reading(of: supply(tuple), wallet: wallet) == nil)
        }
    }

    // MARK: End to end

    @Test func theMakerReturnsThePlan() async throws {
        var chain = FakeMorphoChain()
        chain.balance = 120_000_000
        chain.positionAnswer = answer([Recorded.usdcShares, "0", "0"])

        let lent = try await PlanMaker.make(lend("50"), wallet: wallet, chain: chain).get()
        #expect(lent.steps.map(\.reading.kind) == [.approve, .supply])
        #expect(lent.line == "Lend 50 USDC on Morpho")
        #expect(lent.steps[1].tx.data == Recorded.viemSupplyUsdc50)
        for step in lent.steps {
            #expect(PlanRecipes.reading(of: step.tx, wallet: wallet) == step.reading)
        }

        chain.allowance = 50_000_000
        let allowed = try await PlanMaker.make(lend("50"), wallet: wallet.uppercased().replacingOccurrences(of: "0X", with: "0x"), chain: chain).get()
        #expect(allowed.steps.map(\.reading.kind) == [.supply])
        #expect(allowed.wallet == wallet)
        #expect(allowed.digest != lent.digest)

        let all = PlanWords.wish(.withdraw, app: "morpho", token: "USDC", amount: .all)
        let back = try await PlanMaker.make(all, wallet: wallet, chain: chain).get()
        #expect(back.steps.count == 1)
        #expect(back.steps[0].tx.data == Recorded.viemWithdrawUsdcAll)
        #expect(back.line == "Withdraw 50.25 USDC from Morpho")
        #expect(back.arrives.line == "50.25 USDC")
        // A different count of shares is a different plan to the confirmation.
        let fewer = try recipe.plan(for: all, wallet: wallet, facts: facts(supplied: 50_250_000, shares: dec(Recorded.usdcShares) - 1))
        #expect(fewer.digest != back.digest)

        // WETH, read from its own market.
        var weth = FakeMorphoChain(pin: MorphoPins.weth)
        weth.balance = dec("2000000000000000000")
        weth.marketAnswer = answer(Recorded.wethTotals)
        weth.positionAnswer = answer(["1234567890123456789012345678", "0", "0"])
        let wethBack = try await PlanMaker.make(takeBack("1.5", "WETH"), wallet: wallet, chain: weth).get()
        #expect(wethBack.line == "Withdraw 1.5 WETH from Morpho")
        let tooMuch = await PlanMaker.make(takeBack("1300.98", "WETH"), wallet: wallet, chain: weth)
        #expect(tooMuch == .failure(PlanRefusal(code: "morpho-position", sentence: "You have 1300.971922 WETH in Morpho. Withdraw that much or less.")))
        let pastLiquidity = await PlanMaker.make(takeBack("500", "WETH"), wallet: wallet, chain: weth)
        #expect({ if case .failure(let refusal) = pastLiquidity { return refusal.code } else { return "" } }() == "morpho-liquidity")

        // Refusals come through the maker as they are; a chain that is down is "offline".
        let none = await PlanMaker.make(takeBack("1"), wallet: wallet, chain: FakeMorphoChain())
        #expect({ if case .failure(let refusal) = none { return refusal.code } else { return "" } }() == "morpho-no-position")
        var down = FakeMorphoChain()
        down.down = true
        #expect(await PlanMaker.make(lend("50"), wallet: wallet, chain: down) == .failure(.offline))
        #expect(await PlanMaker.make(lend("50"), wallet: nil, chain: chain) == .failure(.noWallet))
        #expect(await PlanMaker.make(lend("50", "DAI"), wallet: wallet, chain: chain) == .failure(.noRecipe))
    }

    /// What lane guard's door asks of a plan (requests.md, 19:24), checked here on the
    /// recipe's own plans so the two cannot drift apart unseen.
    @Test func everyPlanIsWrittenTheWayTheDoorReadsIt() throws {
        let rich = facts(balance: 120_000_000, supplied: 50_250_000, shares: dec(Recorded.usdcShares))
        let richWeth = facts(MorphoPins.weth, balance: dec("2000000000000000000"), supplied: dec("1500000000000000000"), shares: dec("1423000000000000000000000"), liquidity: dec("416305673211473902581"))
        let wishes: [(PlanWish, PlanFacts)] = [
            (lend("50"), rich),
            (PlanWords.wish(.supply, app: "morpho", token: "USDC", amount: .all), rich),
            (takeBack("20"), rich),
            (PlanWords.wish(.withdraw, app: "morpho", token: "USDC", amount: .all), rich),
            (lend("0.123456789012345678", "WETH"), richWeth),
            (PlanWords.wish(.withdraw, app: "morpho", token: "WETH", amount: .all), richWeth),
        ]
        for (wish, facts) in wishes {
            let plan = try recipe.plan(for: wish, wallet: wallet, facts: facts)
            #expect((1...2).contains(plan.steps.count))
            #expect(StrictASCII.address(plan.wallet) == plan.wallet)
            #expect(!plan.line.isEmpty)
            // The door itself: it would confirm this plan, and this is what Face ID says.
            let said = try #require(SendGuard.sentence(for: plan), "\(wish.words)")
            let last = try #require(plan.steps.last)
            #expect(last.reading.kind == (wish.verb == .supply ? .supply : .withdraw))
            let moved = try #require(last.reading.leaves)
            for (index, step) in plan.steps.enumerated() {
                #expect(step.id == index)
                #expect(step.tx.to == StrictASCII.address(step.tx.to), "lowercase")
                #expect(step.tx.data == step.tx.data?.lowercased())
                #expect(step.tx.value == "0", "no ETH, written as 0 and never left out")
                #expect(step.tx.chainId == WalletChain.base)
                #expect(step.reading.contract == step.tx.to)
                #expect(PlanRecipes.reading(of: step.tx, wallet: wallet) == step.reading)
                if step.reading.kind == .approve {
                    #expect(index == 0 && plan.steps.count == 2)
                    let approval = try #require(PlanApprove.read(step.tx))
                    #expect(approval.spender == last.tx.to)
                    #expect(PlanABI.digits(approval.atoms) == moved.atoms)
                } else {
                    #expect(index == plan.steps.count - 1)
                }
            }
            // When the last step carries an amount, the plan's own money is that amount,
            // every place of it. A withdraw of everything carries shares: its step says
            // "all your", and the plan carries what the chain said they are worth.
            if moved.atoms.isEmpty {
                #expect(wish.verb == .withdraw && wish.amount == .all)
                #expect(moved.human == "all your")
                #expect(said == "Withdraw all your \(wish.token) from Morpho")
            } else {
                #expect(said == plan.line)
                #expect(plan.leaves == last.reading.leaves)
                #expect(plan.arrives == last.reading.arrives)
                // The sentence Face ID says, made the door's way, is the plan's own line.
                #expect(PlanWords.sentence(wish.verb, app: wish.app, token: moved.symbol, amount: .exact(moved.human)) == plan.line)
            }
        }
        // Every place of what leaves: never less on the card than in the bytes.
        let small = try recipe.plan(for: lend("0.123456789012345678", "WETH"), wallet: wallet, facts: richWeth)
        #expect(small.line == "Lend 0.123456789012345678 WETH on Morpho")
        #expect(small.leaves == PlanMoney(symbol: "WETH", human: "0.123456789012345678", atoms: "123456789012345678"))
        #expect(small.steps.map(\.title) == ["Let Morpho take 0.123456789012345678 WETH", "Lend 0.123456789012345678 WETH"])
    }

    /// The door itself, with a Face ID that passes: one confirmation, then a permit for each
    /// step in order, each for exactly the bytes the recipe built. Nothing is sent.
    @Test func theDoorGivesAPermitForEachStepTheRecipeBuilt() async throws {
        let rich = facts(balance: 120_000_000, supplied: 50_250_000, shares: dec(Recorded.usdcShares))
        let wishes = [
            lend("50"),
            takeBack("20"),
            PlanWords.wish(.withdraw, app: "morpho", token: "USDC", amount: .all),
        ]
        for wish in wishes {
            let plan = try recipe.plan(for: wish, wallet: wallet, facts: rich)
            let confirmation = try await SendGuard.confirm(plan, authenticator: FakeAuthenticator())
            for step in plan.steps {
                let permit = try SendGuard.issue(forStep: step.id, of: plan, confirmation: confirmation)
                #expect(permit.tx == step.tx, "\(wish.words), step \(step.id)")
            }
            // A step is signed once.
            #expect(throws: PlanGuardError.self) { try SendGuard.issue(forStep: 0, of: plan, confirmation: confirmation) }
        }
        // A plan whose bytes changed after the confirmation is a different plan.
        let all = PlanWords.wish(.withdraw, app: "morpho", token: "USDC", amount: .all)
        let confirmed = try recipe.plan(for: all, wallet: wallet, facts: rich)
        let confirmation = try await SendGuard.confirm(confirmed, authenticator: FakeAuthenticator())
        let other = try recipe.plan(for: all, wallet: wallet, facts: facts(supplied: 50_250_000, shares: dec(Recorded.usdcShares) - 1))
        #expect(other.steps[0].reading == confirmed.steps[0].reading, "the same words on the card")
        #expect(throws: PlanGuardError.refused(SendGuard.planChanged)) { try SendGuard.issue(forStep: 0, of: other, confirmation: confirmation) }
        SendGuard.end(confirmation)
    }

    /// The whole way a stand-in launch goes: the app's own chain (lane guard's sample for a
    /// stand-in), the maker, the door. A test process runs on a stand-in.
    @Test func aStandInLendsThroughTheAppsOwnChainAndTheDoor() async throws {
        guard Features.walletStandIn != nil else { return }
        let sample = PlanChainDemo.sample
        let usdc = try #require(sample.balances[PinnedBase.usdc])
        #expect(usdc > 1_000_000 && sample.eth > 0)
        let chain = PlanChain(source: sample)
        let plan = try await PlanMaker.make(lend("1"), wallet: wallet, chain: chain).get()
        #expect(plan.steps.map(\.reading.kind) == [.approve, .supply])
        #expect(SendGuard.sentence(for: plan) == "Lend 1 USDC on Morpho")
        let all = try await PlanMaker.make(PlanWords.wish(.supply, app: "morpho", token: "USDC", amount: .all), wallet: wallet, chain: chain).get()
        #expect(all.leaves.atoms == PlanABI.digits(usdc))
        // Nothing in Morpho unless the launch asked for the sample position.
        if MorphoDemo.argument == nil {
            let none = await PlanMaker.make(takeBack("1"), wallet: wallet, chain: chain)
            #expect({ if case .failure(let refusal) = none { return refusal.code } else { return "" } }() == "morpho-no-position")
        }
        let empty = await PlanMaker.make(lend("1"), wallet: wallet, chain: PlanChain(source: PlanChainDemo.empty))
        // Short of USDC with no ETH to swap for it: both are said (`FundRecipe`).
        #expect(empty == .failure(PlanRefusal(code: "fund-eth", sentence: "You are short 1 USDC in your wallet on Base, and there is not enough ETH there to swap for it.")))
        // Short of USDC with ETH: the app's own maker puts a swap in front, and the door takes it.
        let funded = try await PlanMaker.make(lend("1"), wallet: wallet, chain: PlanChain(source: PlanChainDemo.ethOnly)).get()
        #expect(funded.steps.map(\.reading.kind) == [.swap, .approve, .supply])
        #expect(funded.line == "Lend 1 USDC on Morpho")
        #expect(SendGuard.sentence(for: funded) == "Swap 0.000403 ETH, then lend 1 USDC on Morpho")
        #expect(await PlanMaker.make(lend("1"), wallet: wallet, chain: PlanChain(source: PlanChainDemo.unreachable)) == .failure(.offline))
    }

    // MARK: Rate

    @Test func theRateIsReadFromTheChain() async throws {
        var chain = FakeMorphoChain()
        chain.marketAnswer = Recorded.rateMarketAnswer
        chain.rateAnswer = Recorded.rateAnswer
        // The same moment, worked out apart from the app: 5.2015% a year.
        let rate = try #require(await recipe.rate(for: lend("50"), chain: chain))
        #expect(abs(rate - 0.052015) < 0.00001)
        #expect(await recipe.rate(for: takeBack("1"), chain: chain) == rate)

        chain.rateAnswer = nil
        #expect(await recipe.rate(for: lend("50"), chain: chain) == nil, "the rate model did not answer")
        chain.rateAnswer = "0x" + String(repeating: "f", count: 64)
        #expect(await recipe.rate(for: lend("50"), chain: chain) == nil, "not a rate")
        chain.rateAnswer = Recorded.rateAnswer + "00"
        #expect(await recipe.rate(for: lend("50"), chain: chain) == nil)
        chain.rateAnswer = Recorded.rateAnswer
        chain.marketAnswer = "0x"
        #expect(await recipe.rate(for: lend("50"), chain: chain) == nil)
        #expect(await recipe.rate(for: lend("50", "DAI"), chain: chain) == nil)
    }

    // MARK: Words and the stand-in

    @Test func amountsAreWrittenExactly() {
        #expect(MorphoPins.human(50_000_000, decimals: 6) == "50")
        #expect(MorphoPins.human(50_250_000, decimals: 6) == "50.25")
        #expect(MorphoPins.human(1, decimals: 6) == "0.000001")
        #expect(MorphoPins.human(0, decimals: 6) == "0")
        #expect(MorphoPins.human(dec("123456789012345678"), decimals: 18) == "0.123456789012345678")
        #expect(MorphoPins.human(dec("123456789012345678"), decimals: 18, places: 6) == "0.123456")
        #expect(MorphoPins.human(dec("1999999999999999999"), decimals: 18, places: 6) == "1.999999", "down, never up")
        #expect(MorphoPins.human(dec("1000000000000000000000"), decimals: 18) == "1000")
        #expect(MorphoPins.human(7, decimals: 0) == "7")
    }

    #if DEBUG
    @Test func theStandInsSamplePositionIsFiftyAndAQuarter() throws {
        let sample = MorphoDemo.state(MorphoPins.usdc, argument: "sample")
        #expect(sample.supplied.atoms == 50_250_000)
        #expect(sample.supplyShares.atoms == dec(Recorded.usdcShares))
        #expect(sample.liquidity.atoms == dec(Recorded.usdcLiquidity))
        #expect(MorphoDemo.state(MorphoPins.usdc, argument: nil).supplied.isZero)
        #expect(MorphoDemo.state(MorphoPins.usdc, argument: "other").supplyShares.isZero)
        #expect(MorphoDemo.state(MorphoPins.weth, argument: "sample").supplyShares.isZero)
        #expect(!MorphoDemo.state(MorphoPins.weth, argument: nil).lastUpdate.isZero)
        #expect(MorphoDemo.rate(MorphoPins.usdc) == 0.052)
        #expect(MorphoDemo.rate(MorphoPins.weth) == 0.0184)
    }

    /// The app's own chain with a stand-in wallet: the position and the rate are the
    /// recipe's sample and nothing is read. (A test process runs on a stand-in.)
    @Test func aStandInOnTheAppsOwnChainReadsNothing() async throws {
        guard Features.walletStandIn != nil else { return }
        let state = try await MorphoRecipe.state(of: MorphoPins.usdc, wallet: wallet, chain: PlanChain.live)
        #expect(state == MorphoDemo.state(MorphoPins.usdc, argument: MorphoDemo.argument))
        #expect(await recipe.rate(for: lend("50"), chain: PlanChain.live) == 0.052)
        #expect(await recipe.rate(for: lend("1", "WETH"), chain: PlanChain.live) == 0.0184)
        #expect(await recipe.rate(for: lend("1", "DAI"), chain: PlanChain.live) == nil)
        // The sample position makes both withdraws.
        let sample = MorphoDemo.state(MorphoPins.usdc, argument: "sample")
        let held = facts(supplied: try #require(sample.supplied.atoms), shares: try #require(sample.supplyShares.atoms), liquidity: try #require(sample.liquidity.atoms))
        #expect(try recipe.plan(for: PlanWords.wish(.withdraw, app: "morpho", token: "USDC", amount: .all), wallet: wallet, facts: held).line == "Withdraw 50.25 USDC from Morpho")
        #expect(try recipe.plan(for: takeBack("20"), wallet: wallet, facts: held).line == "Withdraw 20 USDC from Morpho")
    }
    #endif
}
