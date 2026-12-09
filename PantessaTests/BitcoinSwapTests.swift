import Foundation
import Testing
@testable import Pantessa

// The asset page's trade, slice 2 (2026-12-08): bitcoin on Base, signed in the app. cbBTC
// for USDC and back, through the same build route, the same guard and the same sheet as
// ETH. What is tested here: the pinned token, the guard against the site's REAL builds
// (`BitcoinFixtures`), every way the new token could widen what the app signs, and the
// sheet's sizes. No network, no real key, nothing signed.

private let squat = "35c8afb7d3ad01b154a5e8e0f92f31181d101a3d"
private let cbbtcHex = "cbb7c0000ab88b473b1f5afd9ef808440eed33bf"

private extension SwapBuild {
    func quoting(expected: String) -> SwapBuild {
        SwapBuild(summary: summary,
                  quote: SwapQuote(sell: quote.sell, buyExpected: SwapAmount(symbol: quote.buyExpected.symbol, amount: expected, usd: nil),
                                   buyMin: quote.buyMin, slippageBps: quote.slippageBps),
                  fee: fee, steps: steps, refresh: refresh, expect: expect, guardrails: guardrails, venue: venue)
    }

    func expecting(buy: String) -> SwapBuild {
        let e = expect
        return SwapBuild(summary: summary, quote: quote, fee: fee, steps: steps, refresh: refresh,
                         expect: SwapExpect(chainId: e.chainId, router: e.router, sellTokenAddress: e.sellTokenAddress,
                                            buyTokenAddress: buy, sellIsNative: e.sellIsNative, buyIsNative: e.buyIsNative,
                                            spender: e.spender, treasury: e.treasury),
                         guardrails: guardrails, venue: venue)
    }

    func swapData(replacing old: String, with new: String) -> SwapBuild {
        var steps = self.steps
        let i = steps.count - 1
        let s = steps[i]
        precondition(s.tx.data!.contains(old), "fixture does not contain \(old)")
        steps[i] = SwapStep(kind: s.kind, label: s.label, title: s.title,
                            tx: EvmTx(to: s.tx.to, data: s.tx.data!.replacingOccurrences(of: old, with: new), value: s.tx.value, chainId: s.tx.chainId),
                            validUntil: s.validUntil)
        return SwapBuild(summary: summary, quote: quote, fee: fee, steps: steps, refresh: refresh, expect: expect,
                         guardrails: guardrails, venue: venue)
    }
}

private func refusal(_ body: () throws -> Void) -> GuardRefusal? {
    do { try body(); return nil } catch let r as GuardRefusal { return r } catch { return nil }
}

// MARK: - The pinned token

@Suite("Bitcoin on Base: the pinned token")
struct BitcoinPinnedTests {
    @Test func cbBTCIsCompiledInAndNowhereElse() throws {
        let token = try #require(PinnedBase.tradeToken("cbBTC"))
        #expect(token == PinnedBase.Token(symbol: "CBBTC", address: "0xcbb7c0000ab88b473b1f5afd9ef808440eed33bf", decimals: 8, isNative: false))
        #expect(PinnedBase.isMarketToken(token))
        #expect(PinnedBase.label("CBBTC") == "cbBTC" && PinnedBase.label("cbbtc") == "cbBTC")
        // Not on the swap list (no picker, and Ask does not read it), and never sendable.
        #expect(PinnedBase.swapToken("CBBTC") == nil)
        #expect(!PinnedBase.swapOrder.contains("CBBTC"))
        #expect(PinnedBase.token("CBBTC") == nil)
        #expect(SendModel.symbols.sorted() == ["ETH", "USDC"])
        // The bare ticker is not a token here.
        #expect(PinnedBase.tradeToken("BTC") == nil && PinnedBase.tradeToken("WBTC") == nil)
        // The swap list is exactly what it was.
        #expect(PinnedBase.swapTokens.keys.sorted() == ["DAI", "ETH", "USDBC", "USDC", "WETH"])
        for symbol in PinnedBase.swapOrder { #expect(PinnedBase.tradeToken(symbol) == PinnedBase.swapToken(symbol)) }
    }

    @Test func aMarketTokenTradesAgainstUSDCOnly() {
        #expect(PinnedBase.tradable("CBBTC", "USDC") && PinnedBase.tradable("USDC", "CBBTC"))
        for other in ["ETH", "WETH", "DAI", "USDBC", "CBBTC", "BTC", "AERO"] {
            #expect(!PinnedBase.tradable("CBBTC", other) && !PinnedBase.tradable(other, "CBBTC"), "\(other)")
        }
        // The five are as before: every pair of them but ETH with WETH and a token with itself.
        for a in PinnedBase.swapOrder {
            for b in PinnedBase.swapOrder { #expect(PinnedBase.tradable(a, b) == PinnedBase.swappable(a, b)) }
        }
    }

    @Test func eachTokenIsPricedAtItsOwnMarket() throws {
        #expect(PinnedBase.market(of: try #require(PinnedBase.tradeToken("CBBTC"))) == "BTC")
        #expect(PinnedBase.market(of: try #require(PinnedBase.tradeToken("ETH"))) == "ETH")
        #expect(PinnedBase.market(of: try #require(PinnedBase.tradeToken("WETH"))) == "ETH")
        for dollar in ["USDC", "USDBC", "DAI"] { #expect(PinnedBase.market(of: try #require(PinnedBase.tradeToken(dollar))) == nil) }
        #expect(PinnedBase.chartToken("BTC") == "CBBTC" && PinnedBase.chartToken("btc") == "CBBTC")
        #expect(PinnedBase.chartToken("ETH") == "ETH")
        for market in ["SOL", "UNI", "AAPL", "CBBTC", "WBTC", "USDC", ""] { #expect(PinnedBase.chartToken(market) == nil) }
        #expect(PinnedBase.places(try #require(PinnedBase.tradeToken("CBBTC"))) == 8)
        for symbol in PinnedBase.swapOrder { #expect(PinnedBase.places(try #require(PinnedBase.tradeToken(symbol))) == 6) }
    }
}

// MARK: - The guard

@Suite("Bitcoin on Base: the guard against the site's real builds")
struct BitcoinGuardTests {
    private func verify(_ pair: BitcoinFixtures.Pair, build: SwapBuild? = nil, intent: TradeIntent? = nil, now: Date? = nil) throws -> [StepReading] {
        let build = try build ?? pair.build
        let at = try now ?? pair.now
        let g = TradeGuard(intent: try intent ?? pair.intent, wallet: BitcoinFixtures.wallet, now: { at })
        return try build.steps.map { try g.verify(step: $0, in: build) }
    }

    @Test(arguments: BitcoinFixtures.all)
    func aRealBuildPasses(_ pair: BitcoinFixtures.Pair) throws {
        let build = try pair.build
        let readings = try verify(pair)
        #expect(readings.map(\.kind) == [.approve, .swap])
        #expect(readings[0].line == "Allow the Uniswap router to take exactly \(pair.amount) \(PinnedBase.label(pair.sell))")
        #expect(readings[0].tx.to == PinnedBase.tradeToken(pair.sell)?.address)
        let swap = readings[1]
        #expect(swap.line.hasPrefix("Swap \(pair.amount) \(PinnedBase.label(pair.sell)) for at least "))
        #expect(swap.line.hasSuffix(" \(PinnedBase.label(pair.buy)), to your wallet"))
        #expect(swap.notVerified.isEmpty)
        #expect(swap.tx.to == PinnedBase.router)
        // What reaches the wallet is the site's own "min received" (which it writes to six
        // places), read by the app from the bytes, to the atom.
        let buy = try #require(PinnedBase.tradeToken(pair.buy))
        let said = try #require(Atoms.fromHuman(build.quote.buyMin.amount, decimals: buy.decimals))
        let read = try #require(swap.minimumAtoms)
        #expect(abs(NSDecimalNumber(decimal: read - said).doubleValue) <= NSDecimalNumber(decimal: said).doubleValue / 1000, "\(read) against \(said)")
        for reading in readings {
            #expect(reading.tx.chainId == 8453)
            #expect(reading.tx.data == reading.tx.data?.lowercased())
        }
    }

    /// The buy's line names all eight places of cbBTC: the app's own figure, not the site's six.
    @Test func theMinimumIsReadToTheSatoshi() throws {
        let swap = try #require(try verify(BitcoinFixtures.buy).last)
        let minimum = try #require(swap.minimumAtoms)
        #expect(swap.line == "Swap 25 USDC for at least \(Atoms.human(minimum, decimals: 8, places: 8)) cbBTC, to your wallet")
        #expect(Atoms.human(minimum, decimals: 8, places: 8).hasPrefix("0.000531"))
    }

    /// ETH's price can never stand in for bitcoin's, whatever number it carries.
    @Test(arguments: BitcoinFixtures.all)
    func theReferenceMustBeBitcoinsOwn(_ pair: BitcoinFixtures.Pair) throws {
        var intent = try pair.intent
        intent.referenceMarket = "ETH"
        #expect(refusal { _ = try verify(pair, intent: intent) } == .unsupportedPair)
        // An intent that never said which market its price is of reads as ETH's: refused too.
        let plain = TradeIntent(sell: pair.sell, buy: pair.buy, amountHuman: pair.amount, from: BitcoinFixtures.wallet,
                                shownMinimum: nil, referencePrice: BitcoinFixtures.btc, referenceAt: try pair.now)
        #expect(refusal { _ = try verify(pair, intent: plain) } == .unsupportedPair)
        // And bitcoin's price cannot check an ETH swap.
        var eth = TradeFixtures.ethIntent
        eth.referenceMarket = "BTC"
        let ethBuild = try TradeFixtures.build(TradeFixtures.ethToUsdc)
        #expect(refusal { _ = try TradeGuard(intent: eth, wallet: TradeFixtures.wallet, now: { TradeFixtures.now }).verify(step: ethBuild.steps[0], in: ethBuild) } == .unsupportedPair)
    }

    @Test(arguments: BitcoinFixtures.all)
    func noFreshBitcoinPriceNoSignature(_ pair: BitcoinFixtures.Pair) throws {
        var intent = try pair.intent
        intent.referencePrice = nil
        #expect(refusal { _ = try verify(pair, intent: intent) } == .noFreshPrice)
        intent = try pair.intent
        intent.referenceAt = try pair.now.addingTimeInterval(-301)
        #expect(refusal { _ = try verify(pair, intent: intent) } == .noFreshPrice)
        intent.referenceAt = try pair.now.addingTimeInterval(-299)
        #expect(refusal { _ = try verify(pair, intent: intent) } == nil)
    }

    @Test(arguments: BitcoinFixtures.all)
    func aPriceMoreThanTwoPercentAwayIsRefused(_ pair: BitcoinFixtures.Pair) throws {
        for factor in ["1.035", "0.965", "0.03", "30"] {
            var intent = try pair.intent
            intent.referencePrice = BitcoinFixtures.btc * Decimal(string: factor)!
            #expect(refusal { _ = try verify(pair, intent: intent) } == .priceOff, "\(factor)")
        }
        // ETH's price that minute, said to be bitcoin's: refused as off, not signed.
        var intent = try pair.intent
        intent.referencePrice = 1414.53
        #expect(refusal { _ = try verify(pair, intent: intent) } == .priceOff)
        // Within a percent either way: the pool's own spread and the fee tier fit.
        for factor in ["1.01", "0.99"] {
            intent.referencePrice = BitcoinFixtures.btc * Decimal(string: factor)!
            #expect(refusal { _ = try verify(pair, intent: intent) } == nil, "\(factor)")
        }
    }

    /// cbBTC goes against USDC and nothing else, whatever a build claims.
    @Test func noOtherPairWithBitcoinInIt() throws {
        let build = try BitcoinFixtures.buy.build
        let now = try BitcoinFixtures.buy.now
        for (sell, buy) in [("DAI", "CBBTC"), ("USDBC", "CBBTC"), ("ETH", "CBBTC"), ("WETH", "CBBTC"), ("CBBTC", "ETH"), ("CBBTC", "DAI"),
                            ("CBBTC", "CBBTC"), ("USDC", "BTC"), ("BTC", "USDC"), ("USDC", "WBTC")] {
            let intent = TradeIntent(sell: sell, buy: buy, amountHuman: "25", from: BitcoinFixtures.wallet, shownMinimum: nil,
                                     referencePrice: BitcoinFixtures.btc, referenceAt: now, referenceMarket: "BTC")
            let g = TradeGuard(intent: intent, wallet: BitcoinFixtures.wallet, now: { now })
            #expect(refusal { try g.checkBuild(build) } == .unsupportedPair, "\(sell) for \(buy)")
        }
    }

    /// The site resolves the symbol through an open token list. If that list ever answers
    /// another address for it, the build is refused by name, and so is calldata that pays
    /// out another token.
    @Test func anotherTokenUnderTheSameNameIsRefused() throws {
        let pair = BitcoinFixtures.buy
        let build = try pair.build
        #expect(refusal { _ = try verify(pair, build: build.expecting(buy: "0x" + squat)) } == .expectMismatch("token to buy"))
        // Every place the token's address stands in the swap's bytes, swapped for another's.
        #expect(refusal { _ = try verify(pair, build: build.swapData(replacing: cbbtcHex, with: squat)) } == .tokenMismatch)
        // The approval of a sale must be on cbBTC itself.
        let sale = BitcoinFixtures.sell
        var steps = try sale.build.steps
        let a = steps[0]
        steps[0] = SwapStep(kind: .approve, label: a.label, title: a.title, tx: EvmTx(to: "0x" + squat, data: a.tx.data, value: a.tx.value, chainId: 8453), validUntil: nil)
        let b = try sale.build
        let tampered = SwapBuild(summary: b.summary, quote: b.quote, fee: b.fee, steps: steps, refresh: b.refresh, expect: b.expect, guardrails: b.guardrails, venue: b.venue)
        #expect(refusal { _ = try verify(sale, build: tampered) } == .approveTarget)
    }

    /// The site writes "You get about" cut to six places. A dollar of cbBTC (eight places)
    /// reads "0.000021" for about 0.00002146: 2.1% low, which alone would look like a bad
    /// price. The calldata's own minimum is exact, so the price check counts what comes
    /// back as at least that, by no more than the one unit the cut can hide.
    @Test func aDollarOfBitcoinIsNotRefusedForTheSitesRounding() throws {
        let pair = BitcoinFixtures.small
        let build = try pair.build
        var intent = try pair.intent
        intent.referencePrice = BitcoinFixtures.smallBtc
        #expect(build.quote.buyExpected.amount == "0.000021")
        let readings = try verify(pair, intent: intent)
        #expect(readings.last?.line == "Swap 1 USDC for at least 0.0000213 cbBTC, to your wallet")
        // By the site's own figure alone this build is 2.2% from the app's price.
        let bySiteFigure = Decimal(1) / (Decimal(string: "0.000021")! * BitcoinFixtures.smallBtc) - 1
        #expect(bySiteFigure > TradeGuard.priceTolerance)
    }

    /// The allowance is one unit of the sixth place and no more: a figure further under the
    /// calldata's minimum than the cut explains is still held to the app's price, and a
    /// figure that is too HIGH is still refused.
    @Test func theRoundingAllowanceIsOneUnitAndNoMore() throws {
        let pair = BitcoinFixtures.buy
        let build = try pair.build
        // The real figure is 0.000535. One unit under: still an honest build.
        #expect(refusal { _ = try verify(pair, build: build.quoting(expected: "0.000534")) } == nil)
        // 0.00052 is 2.8% under what the pool quoted, fifteen units: not the cut. Refused.
        #expect(refusal { _ = try verify(pair, build: build.quoting(expected: "0.00052")) } == .priceOff)
        // More than the calldata guarantees within Pantessa's 1%: the minimum is too low for it.
        #expect(refusal { _ = try verify(pair, build: build.quoting(expected: "0.00056")) } == .minimumTooLow)
        #expect(refusal { _ = try verify(pair, build: build.quoting(expected: "0.001")) } == .minimumTooLow)
        // A token of six decimals hides nothing: USDC bought with cbBTC is held to the site's figure.
        let sale = BitcoinFixtures.sell
        #expect(refusal { _ = try verify(sale, build: try sale.build.quoting(expected: "12.2")) } == .priceOff)
        // The floor itself still has to be worth the money at the app's own price.
        var intent = try BitcoinFixtures.small.intent
        intent.referencePrice = BitcoinFixtures.smallBtc * Decimal(string: "0.96")!
        #expect(refusal { _ = try verify(BitcoinFixtures.small, intent: intent) } == .priceOff)
    }

    @Test func everyBuildIsRefusedForTheOtherIntent() throws {
        let buy = BitcoinFixtures.buy, sell = BitcoinFixtures.sell
        #expect(refusal { _ = try verify(buy, intent: try sell.intent) } != nil)
        #expect(refusal { _ = try verify(sell, intent: try buy.intent) } != nil)
        // And for another wallet, and a different amount.
        var other = try buy.intent
        other = TradeIntent(sell: other.sell, buy: other.buy, amountHuman: "26", from: other.from, shownMinimum: nil,
                            referencePrice: other.referencePrice, referenceAt: other.referenceAt, referenceMarket: "BTC")
        #expect(refusal { _ = try verify(buy, intent: other) } == .intentMismatch("amount"))
        let now = try buy.now
        let build = try buy.build
        let stranger = TradeGuard(intent: try buy.intent, wallet: "0x1111111111111111111111111111111111111111", now: { now })
        #expect(refusal { try stranger.checkBuild(build) } == .otherAddress)
    }

    @Test func theReviewSaysWhatThePriceWasCheckedAgainst() {
        let line = "This app checked the price against its own BTC price, counting one cbBTC as one bitcoin: it is within 2%."
        #expect(TradeReview.priceChecked(sell: "USDC", buy: "CBBTC").hasPrefix(line))
        #expect(TradeReview.priceChecked(sell: "CBBTC", buy: "USDC").hasPrefix(line))
        // The five tokens read as before.
        #expect(TradeReview.priceChecked(sell: "ETH", buy: "USDC").hasPrefix("This app checked the price against its own ETH price: it is within 2%."))
        #expect(TradeReview.tokenNote("CBBTC")?.hasPrefix("cbBTC is Coinbase’s wrapped bitcoin on Base, not bitcoin on the Bitcoin network.") == true)
        for symbol in PinnedBase.swapOrder { #expect(TradeReview.tokenNote(symbol) == nil) }
    }
}

// MARK: - The sheet

/// The site, answering with the real builds and recording what it was asked.
private final class BitcoinSite: SwapAPI, @unchecked Sendable {
    private(set) var asked: [String] = []
    func build(sell: String, buy: String, amountHuman: String, from: String) async throws -> SwapBuildResponse {
        asked.append("\(sell)>\(buy) \(amountHuman)")
        guard let pair = BitcoinFixtures.all.first(where: { $0.sell == sell && $0.buy == buy }) else { throw APIError.badResponse }
        return .built(try pair.build)
    }
    func refresh(_ recipe: SwapRefreshRecipe, from: String) async throws -> SwapRefreshResponse { .pending }
}

private final class Asked: @unchecked Sendable { var markets: [String] = [] }

@MainActor @Suite("Bitcoin on Base: the trade sheet")
struct BitcoinSheetTests {
    private let site = BitcoinSite()

    private func sheet(_ symbol: String = "CBBTC", price: Double? = 46_685.58, pick: Bool = false, now: Date? = nil) throws -> TradeModel {
        let at = try now ?? BitcoinFixtures.buy.now
        let signer = MockSigner(address: BitcoinFixtures.wallet)
        let model = TradeModel(symbol: symbol, price: price, canPickToken: pick, api: site, receipts: FakeReceipts(succeeded: [true]),
                               authenticator: FakeAuthenticator(), nonces: FakeNonces(), hold: MemorySendHoldStore(),
                               now: { at }, signer: { signer }, balanceReader: nil, decimalMark: ".")
        model.accountAddress = { nil }
        model.priceSource = nil
        return model
    }

    @Test func theSheetIsBitcoinForUSDCAndNothingElse() throws {
        let model = try sheet()
        #expect(model.symbol == "CBBTC" && model.counter == "USDC" && model.side == .buy)
        #expect(model.spend.symbol == "USDC" && model.receive.symbol == "CBBTC")
        #expect(model.tokenChoices == ["CBBTC"] && model.counterChoices == ["USDC"])
        #expect(model.priceMarket == "BTC" && model.price == 46_685.58)
        // Nothing moves the pair off it.
        model.choose(counter: "DAI")
        model.choose(counter: "ETH")
        model.choose(token: "ETH")
        #expect(!model.setPair(spend: "USDC", receive: "CBBTC"))
        #expect(!model.setPair(spend: "CBBTC", receive: "ETH"))
        #expect(model.symbol == "CBBTC" && model.counter == "USDC")
        // The bare ticker opens the sheet on ETH, as any unlisted name does: never on a guess.
        #expect(try sheet("BTC").symbol == "ETH" && sheet("WBTC").symbol == "ETH")
    }

    @Test func dollarsBecomeUSDCOrBitcoinToTheSatoshi() throws {
        let model = try sheet()
        model.usdText = "25"
        #expect(model.amountHuman == "25" && !model.spendIsCoin)
        model.side = .sell
        // $25 of bitcoin at $46,685.58: 0.000535497… rounded down to eight places.
        #expect(model.spendIsCoin && model.spend.symbol == "CBBTC" && model.amountHuman == "0.00053549")
        model.usdText = "1"
        #expect(model.amountHuman == "0.00002141" && model.validation == nil)
        model.price = nil
        #expect(model.amountHuman == nil && model.validation == "There is no price for BTC right now." && !model.canReview)
        model.side = .buy
        #expect(model.amountHuman == "1" && model.canReview)
    }

    @Test func aPriceHandedInForAnotherMarketIsNotKept() throws {
        // The sheet keeps a price only for its own token's market; a dollar token keeps none.
        #expect(try sheet("USDC", price: 46_685.58).price == nil)
        #expect(try sheet("ETH", price: 1414.53).priceMarket == "ETH")
        #expect(try sheet("CBBTC", price: 46_685.58).priceMarket == "BTC")
    }

    @Test func thePriceIsReadForBitcoin() async throws {
        let model = try sheet(price: nil)
        let asked = Asked()
        model.priceSource = { market in asked.markets.append(market); return 46_700 }
        #expect(await model.refreshPrice())
        #expect(asked.markets == ["BTC"] && model.price == 46_700)
        // The ETH sheet still reads ETH's.
        let eth = try sheet("ETH", price: nil)
        eth.priceSource = { market in asked.markets.append(market); return 1414 }
        #expect(await eth.refreshPrice())
        #expect(asked.markets == ["BTC", "ETH"])
    }

    @Test func aBuyIsBuiltByNameCheckedAndShown() async throws {
        let model = try sheet()
        model.usdText = "25"
        await model.review()
        #expect(model.stage == .review)
        // The site was asked for the token by its own name. "BTC" never leaves the phone.
        #expect(site.asked == ["USDC>CBBTC 25"])
        #expect(model.intent?.referenceMarket == "BTC")
        #expect(model.intent?.referencePrice == Decimal(string: "46685.58"))
        #expect(model.readings.map(\.kind) == [.approve, .swap])
        #expect(model.intent?.shownMinimum == model.readings.last?.minimumAtoms)
    }

    @Test func maxSellsAllOfItExactly() async throws {
        let model = try sheet(now: try BitcoinFixtures.sell.now)
        model.side = .sell
        #expect(!model.canMax)
        model.demoSetBalance(Decimal(27_000))
        #expect(model.canMax && model.balance == "0.00027 cbBTC")
        model.useMax()
        #expect(model.exactSell == "0.00027" && model.amountHuman == "0.00027")
        // The dollar field shows what it is worth at the app's price, rounded down.
        #expect(model.usdText == "12.6")
        await model.review()
        #expect(model.stage == .review)
        #expect(site.asked == ["CBBTC>USDC 0.00027"])
        // Typing dollars again puts the sheet back on dollars.
        model.backToEntry()
        model.usdText = "5"
        #expect(model.exactSell == nil && model.amountHuman == "0.00010709")
    }

    /// ETH keeps a little for the network fee, and WETH is as it was: no Max for either.
    @Test func maxDidNotWidenForTheFiveTokens() throws {
        let eth = try sheet("ETH", price: 1414.53)
        eth.side = .sell
        eth.demoSetBalance(Decimal(string: "4213000000000000")!)
        #expect(!eth.canMax)
        let weth = try sheet("WETH", price: 1414.53, pick: true)
        weth.side = .sell
        weth.demoSetBalance(Decimal(string: "4213000000000000")!)
        #expect(!weth.canMax)
        weth.side = .buy
        weth.demoSetBalance(Decimal(12_500_000))
        #expect(weth.canMax)
    }

    @Test func aStaleBitcoinPriceStopsTheReview() async throws {
        let late = try BitcoinFixtures.buy.now
        let clock = Clock(late.addingTimeInterval(-400))
        let signer = MockSigner(address: BitcoinFixtures.wallet)
        let model = TradeModel(symbol: "CBBTC", price: 46_685.58, api: site, receipts: FakeReceipts(succeeded: [true]),
                               authenticator: FakeAuthenticator(), nonces: FakeNonces(), hold: MemorySendHoldStore(),
                               now: { clock.now }, signer: { signer }, balanceReader: nil, decimalMark: ".")
        model.accountAddress = { nil }
        model.priceSource = nil
        model.usdText = "25"
        clock.now = late
        await model.review()
        #expect(model.needsFreshPrice)
    }

    @Test func aWishCarriesItsSideAndDigitsAndNothingElse() throws {
        let model = try sheet()
        IntentTrade.carry(IntentWish(symbol: "BTC", side: .sell, digits: "12.5"), into: model)
        #expect(model.side == .sell && model.usdText == "12.5" && model.symbol == "CBBTC" && model.counter == "USDC")
        IntentTrade.carry(IntentWish(symbol: "BTC", side: .buy, digits: "25"), into: model)
        #expect(model.side == .buy && model.usdText == "25" && model.amountHuman == "25")
    }

    /// The sheet's token is the phone's own for the market on screen. A market it has no
    /// token for gets no sheet at all.
    @Test func onlyAPinnedMarketGetsASheet() async {
        for symbol in ["SOL", "UNI", "AAPL", "WBTC", "CBBTC", "USDC", "DOGE"] {
            #expect(await IntentTrade.model(wish: IntentWish(symbol: symbol, side: .buy, digits: "25"), price: 100, wallet: nil) == nil, "\(symbol)")
        }
        // In a test run this is the demo's sheet (a stand-in wallet): bitcoin's own token, the wish carried in.
        let model = await IntentTrade.model(wish: IntentWish(symbol: "BTC", side: .sell, digits: "12"), price: 46_685.58, wallet: nil)
        #expect(model?.symbol == "CBBTC" && model?.counter == "USDC" && model?.side == .sell && model?.usdText == "12")
        #expect(model?.isDemo == true)
    }

    /// Ask reads the swap list, which did not change: a sentence naming cbBTC is not a
    /// trade the prompt opens.
    @Test func askDoesNotReadBitcoinAsATrade() {
        for sentence in ["buy $5 of cbBTC", "swap 5 USDC for cbBTC", "sell 0.0001 cbBTC", "swap 5 USDC to BTC"] {
            if case .trade = AskReader.read(sentence) { Issue.record("read as a trade: \(sentence)") }
        }
    }
}

private final class Clock: @unchecked Sendable {
    var now: Date
    init(_ now: Date) { self.now = now }
}
