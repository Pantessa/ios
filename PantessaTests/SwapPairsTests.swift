import Foundation
import Testing
@testable import Pantessa

// Apps slice 2 (2026-12-08): the trade sheet swaps any two of ETH, WETH, USDC, USDbC and DAI
// on Base. What is tested here: the guard against the site's REAL builds for the new pairs
// (`PairFixtures`), that every build is refused for every other pair's intent, that the swap
// list never widened what the app SENDS, and the sheet's pair. No network, nothing signed.

/// The site, answering each asked pair with its real build and recording what was asked.
private final class PairSite: SwapAPI, @unchecked Sendable {
    private(set) var asked: [String] = []
    func build(sell: String, buy: String, amountHuman: String, from: String) async throws -> SwapBuildResponse {
        asked.append("\(sell)>\(buy) \(amountHuman)")
        guard let pair = PairFixtures.all.first(where: { $0.sell == sell && $0.buy == buy }) else { throw APIError.badResponse }
        return .built(try pair.build)
    }
    func refresh(_ recipe: SwapRefreshRecipe, from: String) async throws -> SwapRefreshResponse { .pending }
}

@Suite struct SwapPairGuardTests {
    /// The pairs whose real build was priced within 2% of the app's own prices that minute.
    /// The two DAI and ETH builds were not: Base's DAI pool against ETH is thin, and it paid
    /// 1.6% and 3.3% under ETH's price. See `aThinPoolIsRefusedNotSigned`.
    static let fair = PairFixtures.all.filter { !($0.sell == "DAI" && $0.buy == "ETH") }

    @Test(arguments: fair)
    func aRealBuildOfANewPairPasses(_ pair: PairFixtures.Pair) throws {
        let build = try pair.build
        let now = try pair.now
        let g = TradeGuard(intent: try pair.intent, wallet: PairFixtures.wallet, now: { now })
        let readings = try build.steps.map { try g.verify(step: $0, in: build) }
        // Selling ETH is one step; selling a token is an exact approval, then the swap.
        #expect(readings.map(\.kind) == (pair.sell == "ETH" ? [.swap] : [.approve, .swap]))
        let swap = try #require(readings.last)
        #expect(swap.line.hasPrefix("Swap \(pair.amount) \(PinnedBase.label(pair.sell)) for at least "))
        #expect(swap.line.hasSuffix(" \(PinnedBase.label(pair.buy)), to your wallet"))
        #expect(swap.notVerified.isEmpty)
        // What reaches the wallet is the server's own "min received" (which it writes to six
        // places), read by the app from the bytes, to the atom.
        let buy = try #require(PinnedBase.swapToken(pair.buy))
        let said = try #require(Atoms.fromHuman(build.quote.buyMin.amount, decimals: buy.decimals))
        let read = try #require(swap.minimumAtoms)
        #expect(abs(NSDecimalNumber(decimal: read - said).doubleValue) <= NSDecimalNumber(decimal: said).doubleValue / 1000, "\(read) against \(said)")
        // The signed bytes are rebuilt by the guard: lowercase, the pinned chain.
        for reading in readings {
            #expect(reading.tx.chainId == 8453)
            #expect(reading.tx.data == reading.tx.data?.lowercased())
        }
        if pair.sell != "ETH" {
            #expect(readings[0].tx.to == PinnedBase.swapToken(pair.sell)?.address)
            #expect(readings[0].line == "Allow the Uniswap router to take exactly \(pair.amount) \(PinnedBase.label(pair.sell))")
        }
    }

    /// DAI to ETH that minute paid 3.3% under the app's ETH price. The guard refuses it.
    @Test func aThinPoolIsRefusedNotSigned() throws {
        let pair = PairFixtures.pair("DAI", "ETH")
        let build = try pair.build
        let now = try pair.now
        let g = TradeGuard(intent: try pair.intent, wallet: PairFixtures.wallet, now: { now })
        // The approval alone is checked without a price; the swap is where it stops.
        #expect(throws: GuardRefusal.priceOff) { _ = try g.verify(step: build.steps[1], in: build) }
    }

    /// Every real build, checked against every OTHER pair's intent, is refused.
    @Test func aBuildForOnePairNeverPassesForAnother() throws {
        for built in PairFixtures.all {
            let build = try built.build
            let now = try built.now
            for asked in PairFixtures.all where asked.sell != built.sell || asked.buy != built.buy {
                var intent = try asked.intent
                intent.referenceAt = now
                // The amount is the built one, so only the tokens differ.
                intent = TradeIntent(sell: asked.sell, buy: asked.buy, amountHuman: built.amount, from: PairFixtures.wallet,
                                     shownMinimum: nil, referencePrice: PairFixtures.eth, referenceAt: now)
                let g = TradeGuard(intent: intent, wallet: PairFixtures.wallet, now: { now })
                for step in build.steps where step.kind == .swap {
                    #expect(throws: GuardRefusal.self, "\(built.testDescription) signed as \(asked.testDescription)") {
                        _ = try g.verify(step: step, in: build)
                    }
                }
            }
        }
    }

    /// WETH and ETH are one contract. A build that pays WETH is not a build that pays ETH,
    /// and the other way round: the payout call differs, and so does `expect`.
    @Test func wethIsNeverTakenForEth() throws {
        let weth = PairFixtures.pair("USDC", "WETH")
        let now = try weth.now
        let asEth = TradeIntent(sell: "USDC", buy: "ETH", amountHuman: "5", from: PairFixtures.wallet, shownMinimum: nil,
                                referencePrice: PairFixtures.eth, referenceAt: now)
        let build = try weth.build
        #expect(throws: GuardRefusal.expectMismatch("token to buy")) {
            _ = try TradeGuard(intent: asEth, wallet: PairFixtures.wallet, now: { now }).verify(step: build.steps[1], in: build)
        }
        // Even with the server's `expect` agreeing, the bytes pay WETH (a sweep), not ETH (an unwrap).
        let e = build.expect
        let lying = SwapBuild(summary: build.summary,
                              quote: SwapQuote(sell: build.quote.sell,
                                               buyExpected: SwapAmount(symbol: "ETH", amount: build.quote.buyExpected.amount, usd: nil),
                                               buyMin: SwapAmount(symbol: "ETH", amount: build.quote.buyMin.amount, usd: nil), slippageBps: 50),
                              fee: build.fee, steps: build.steps, refresh: build.refresh,
                              expect: SwapExpect(chainId: e.chainId, router: e.router, sellTokenAddress: e.sellTokenAddress,
                                                 buyTokenAddress: e.buyTokenAddress, sellIsNative: false, buyIsNative: true,
                                                 spender: e.spender, treasury: e.treasury),
                              guardrails: [], venue: build.venue)
        #expect(throws: GuardRefusal.swapShape) {
            _ = try TradeGuard(intent: asEth, wallet: PairFixtures.wallet, now: { now }).verify(step: lying.steps[1], in: lying)
        }
    }

    @Test func ethForWethAndUnlistedTokensAreRefused() throws {
        let pair = PairFixtures.pair("USDC", "DAI")
        let build = try pair.build
        let now = try pair.now
        for (sell, buy) in [("ETH", "WETH"), ("WETH", "ETH"), ("USDC", "USDC"), ("CBETH", "USDC"), ("USDC", "CBETH"),
                            ("USDT", "USDC"), ("USDC", "AERO"), ("", "USDC")] {
            let intent = TradeIntent(sell: sell, buy: buy, amountHuman: "5", from: PairFixtures.wallet, shownMinimum: nil,
                                     referencePrice: PairFixtures.eth, referenceAt: now)
            #expect(throws: GuardRefusal.unsupportedPair, "\(sell) to \(buy)") {
                try TradeGuard(intent: intent, wallet: PairFixtures.wallet, now: { now }).checkBuild(build)
            }
        }
    }

    /// Two dollar tokens need no ETH price. A pair with ETH or WETH in it does, and a fresh one.
    @Test func onlyAPairWithEthNeedsTheEthPrice() throws {
        let dollars = PairFixtures.pair("USDC", "DAI")
        var intent = try dollars.intent
        intent.referencePrice = nil
        intent.referenceAt = nil
        let dollarBuild = try dollars.build
        let dollarNow = try dollars.now
        _ = try TradeGuard(intent: intent, wallet: PairFixtures.wallet, now: { dollarNow }).verify(step: dollarBuild.steps[1], in: dollarBuild)

        for pair in [PairFixtures.pair("WETH", "USDC"), PairFixtures.pair("USDC", "WETH"), PairFixtures.pair("ETH", "DAI")] {
            let build = try pair.build
            let now = try pair.now
            let swap = try #require(build.steps.last)
            var none = try pair.intent
            none.referencePrice = nil
            none.referenceAt = nil
            var stale = try pair.intent
            stale.referenceAt = now.addingTimeInterval(-TradeGuard.referenceMaxAge - 1)
            for intent in [none, stale] {
                let g = TradeGuard(intent: intent, wallet: PairFixtures.wallet, now: { now })
                #expect(throws: GuardRefusal.noFreshPrice) { _ = try g.verify(step: swap, in: build) }
            }
        }
    }

    /// The app's own price decides, whichever way the trade runs and whichever token it is.
    @Test func aPriceMoreThanTwoPercentOffIsRefusedBothWays() throws {
        for (pair, low, high) in [(PairFixtures.pair("WETH", "USDC"), Decimal(1400), Decimal(1500)),
                                  (PairFixtures.pair("USDC", "WETH"), Decimal(1400), Decimal(1500)),
                                  (PairFixtures.pair("ETH", "DAI"), Decimal(1380), Decimal(1470))] {
            let build = try pair.build
            let now = try pair.now
            for price in [low, high] {
                var intent = try pair.intent
                intent.referencePrice = price
                #expect(throws: GuardRefusal.priceOff, "\(pair.testDescription) at \(price)") {
                    _ = try TradeGuard(intent: intent, wallet: PairFixtures.wallet, now: { now }).verify(step: build.steps.last!, in: build)
                }
            }
        }
    }

    /// A dollar token is counted as one dollar. A build that pays 4% under that is refused,
    /// honest or not: the guard fails closed when a dollar token leaves its dollar.
    @Test func aDollarTokenOffItsDollarIsRefused() throws {
        let pair = PairFixtures.pair("USDC", "DAI")
        let b = try pair.build
        let now = try pair.now
        // "You get about" moved down 4% and still above the bytes' own minimum plus 1%: only
        // the price is wrong. (The real minimum, 4.980147 DAI before the fee, is within 1% of 5.0.)
        let under = SwapBuild(summary: b.summary,
                              quote: SwapQuote(sell: SwapAmount(symbol: "USDC", amount: "5", usd: 5),
                                               buyExpected: SwapAmount(symbol: "DAI", amount: "4.8", usd: nil),
                                               buyMin: b.quote.buyMin, slippageBps: 50),
                              fee: b.fee, steps: b.steps, refresh: b.refresh, expect: b.expect, guardrails: [], venue: b.venue)
        #expect(throws: GuardRefusal.priceOff) {
            _ = try TradeGuard(intent: try pair.intent, wallet: PairFixtures.wallet, now: { now }).verify(step: under.steps[1], in: under)
        }
        // And a build whose bytes guarantee far less than "You get about" is refused before the price.
        let generous = SwapBuild(summary: b.summary,
                                 quote: SwapQuote(sell: b.quote.sell, buyExpected: SwapAmount(symbol: "DAI", amount: "5.2", usd: nil),
                                                  buyMin: b.quote.buyMin, slippageBps: 50),
                                 fee: b.fee, steps: b.steps, refresh: b.refresh, expect: b.expect, guardrails: [], venue: b.venue)
        #expect(throws: GuardRefusal.minimumTooLow) {
            _ = try TradeGuard(intent: try pair.intent, wallet: PairFixtures.wallet, now: { now }).verify(step: generous.steps[1], in: generous)
        }
    }

    /// The approval of a new token is held to the same rules: that token, the router, exactly the amount.
    @Test func anApprovalOfANewTokenIsExactAndOnThatToken() throws {
        let pair = PairFixtures.pair("DAI", "USDC")
        let build = try pair.build
        let now = try pair.now
        let g = TradeGuard(intent: try pair.intent, wallet: PairFixtures.wallet, now: { now })
        let approve = build.steps[0]
        func with(to: String? = nil, data: String? = nil) -> SwapStep {
            SwapStep(kind: .approve, label: nil, title: nil,
                     tx: EvmTx(to: to ?? approve.tx.to, data: data ?? approve.tx.data, value: approve.tx.value, chainId: 8453), validUntil: nil)
        }
        // The same bytes sent to USDC's contract would approve USDC, not DAI.
        #expect(throws: GuardRefusal.approveTarget) { _ = try g.verify(step: with(to: PinnedBase.usdc), in: build) }
        let data = try #require(approve.tx.data)
        let unlimited = String(data.dropLast(64)) + String(repeating: "f", count: 64)
        #expect(throws: GuardRefusal.approveUnlimited) { _ = try g.verify(step: with(data: unlimited), in: build) }
        let one = String(data.dropLast(1)) + (data.last == "0" ? "1" : "0")
        #expect(throws: (any Error).self) { _ = try g.verify(step: with(data: one), in: build) }
    }
}

@Suite struct SwapPinsTests {
    /// The list as `GET https://www.pantessa.com/api/swap/allowlist` answered on 2026-12-08,
    /// typed here a second time: a slip in either place fails.
    @Test func thePinsAreTheSitesOwnList() {
        let site: [String: (String, Int)] = [
            "USDC": ("0x833589fcd6edb6e08f4c7c32d4f71b54bda02913", 6),
            "USDBC": ("0xd9aaec86b65d86f6a7b5b1b0c42ffa531710b6ca", 6),
            "DAI": ("0x50c5725949a6f0c72e6c4a641f24049a917db0cb", 18),
            "WETH": ("0x4200000000000000000000000000000000000006", 18),
            "ETH": ("0x4200000000000000000000000000000000000006", 18),
        ]
        #expect(Set(PinnedBase.swapTokens.keys) == Set(site.keys))
        #expect(Set(PinnedBase.swapOrder) == Set(site.keys) && PinnedBase.swapOrder.count == site.count)
        for (symbol, (address, decimals)) in site {
            let token = PinnedBase.swapTokens[symbol]
            #expect(token?.symbol == symbol)
            #expect(token?.address == address)
            #expect(token?.decimals == decimals)
            #expect(token?.isNative == (symbol == "ETH"))
            #expect(StrictASCII.address(token?.address) == address)
        }
        // cbETH is on the site's list and deliberately not on the app's: no price of its own.
        #expect(PinnedBase.swapToken("CBETH") == nil)
        #expect(PinnedBase.swapToken("usdbc")?.symbol == "USDBC")
        #expect(PinnedBase.label("USDBC") == "USDbC" && PinnedBase.label("dai") == "DAI")
        #expect(PinnedBase.dollarTokens == ["USDC", "USDBC", "DAI"])
        #expect(PinnedBase.swappable("ETH", "USDC") && PinnedBase.swappable("DAI", "USDBC"))
        #expect(!PinnedBase.swappable("ETH", "WETH") && !PinnedBase.swappable("DAI", "DAI") && !PinnedBase.swappable("ETH", "CBETH"))
    }

    /// The swap list is its own list. What the app SENDS is still ETH and USDC.
    @MainActor @Test func theSendListDidNotWiden() {
        #expect(Set(PinnedBase.tokens.keys) == ["ETH", "USDC"])
        for symbol in ["DAI", "USDBC", "WETH", "CBETH"] {
            #expect(PinnedBase.token(symbol) == nil)
            let intent = TransferIntent(token: symbol, amountHuman: "1", to: "0x1111111111111111111111111111111111111111", from: PairFixtures.wallet)
            #expect(throws: TransferRefusal.unsupportedToken) {
                _ = try TransferGuard(wallet: PairFixtures.wallet).verify(intent, balances: TransferBalances(token: 10, eth: 10))
            }
        }
        #expect(SendModel.symbols.sorted() == ["ETH", "USDC"])
    }

    @Test func theReviewSaysWhatThePriceWasCheckedAgainst() {
        #expect(TradeReview.priceChecked(sell: "ETH", buy: "USDC").hasPrefix("This app checked the price against its own ETH price: it is within 2%."))
        #expect(TradeReview.priceChecked(sell: "USDC", buy: "WETH").hasPrefix("This app checked the price against its own ETH price: it is within 2%."))
        #expect(TradeReview.priceChecked(sell: "DAI", buy: "ETH").hasPrefix("This app checked the price against its own ETH price, counting DAI as one dollar: it is within 2%."))
        #expect(TradeReview.priceChecked(sell: "USDBC", buy: "USDC").hasPrefix("This app counted USDbC and USDC as one dollar each and checked the price: it is within 2%."))
    }
}

@MainActor @Suite struct SwapPairSheetTests {
    private let site = PairSite()

    private func sheet(_ symbol: String = "ETH", pick: Bool = true, price: Double? = 1447.8, now: Date = TradeFixtures.now) -> TradeModel {
        let signer = MockSigner(address: PairFixtures.wallet)
        let model = TradeModel(symbol: symbol, price: price, canPickToken: pick, api: site, receipts: FakeReceipts(succeeded: [true]),
                               authenticator: FakeAuthenticator(), nonces: FakeNonces(), hold: MemorySendHoldStore(),
                               now: { now }, signer: { signer }, balanceReader: nil, decimalMark: ".")
        model.accountAddress = { nil }
        model.priceSource = nil
        return model
    }

    @Test func theSheetOpensOnEthAndUsdcAsBefore() {
        let model = sheet()
        #expect(model.symbol == "ETH" && model.counter == "USDC" && model.side == .buy)
        #expect(model.spend.symbol == "USDC" && model.receive.symbol == "ETH")
        // ETH is never offered against WETH.
        #expect(model.counterChoices == ["USDC", "DAI", "USDBC"])
        #expect(model.tokenChoices == ["ETH", "USDC", "DAI", "USDBC", "WETH"])
        // A market the app cannot swap opens on ETH, never on that name.
        #expect(sheet("CBETH").symbol == "ETH" && sheet("AERO").symbol == "ETH")
        #expect(sheet("usdc").symbol == "USDC" && sheet("usdc").counter == "ETH")
    }

    @Test func aChartsSheetKeepsItsToken() {
        let model = sheet(pick: false)
        model.choose(token: "DAI")
        #expect(model.symbol == "ETH" && model.tokenChoices == ["ETH"])
        // The other side can still be picked.
        model.choose(counter: "DAI")
        #expect(model.counter == "DAI")
        #expect(!model.setPair(spend: "DAI", receive: "USDC") && model.symbol == "ETH")
        #expect(model.setPair(spend: "ETH", receive: "USDBC") && model.side == .sell && model.counter == "USDBC")
    }

    @Test func pickingATokenMovesTheOtherSideOnlyWhenItMust() {
        let model = sheet()
        model.choose(counter: "DAI")
        model.choose(token: "WETH")
        #expect(model.symbol == "WETH" && model.counter == "DAI")
        // DAI for DAI is no trade: the other side falls back to USDC.
        model.choose(token: "DAI")
        #expect(model.symbol == "DAI" && model.counter == "USDC")
        // USDC's own default is ETH.
        model.choose(token: "USDC")
        #expect(model.symbol == "USDC" && model.counter == "ETH")
        // Nothing unlisted, and never the same contract.
        model.choose(token: "CBETH")
        model.choose(counter: "USDC")
        model.choose(counter: "AERO")
        #expect(model.symbol == "USDC" && model.counter == "ETH")
        model.choose(token: "ETH")
        #expect(model.symbol == "ETH" && model.counter == "USDC")
        model.choose(counter: "WETH")
        #expect(model.counter == "USDC")
    }

    @Test func dollarsBecomeTheSpentTokensOwnAmount() {
        let model = sheet()
        model.usdText = "5"
        // Buy ETH with USDC, then with DAI: a dollar token to the cent.
        #expect(model.amountHuman == "5" && !model.spendIsCoin && model.spend.symbol == "USDC")
        model.choose(counter: "DAI")
        #expect(model.amountHuman == "5" && model.spend.symbol == "DAI")
        #expect(Atoms.fromHuman(model.amountHuman!, decimals: model.spend.decimals) == Decimal(string: "5000000000000000000"))
        // Sell WETH for DAI: $5 of WETH at the app's ETH price, six places, rounded down.
        model.choose(token: "WETH")
        model.side = .sell
        #expect(model.spendIsCoin && model.spend.symbol == "WETH" && model.amountHuman == "0.003453")
        // No ETH price: nothing to size it with, and it says so.
        model.price = nil
        #expect(model.amountHuman == nil && model.validation == "There is no price for ETH right now." && !model.canReview)
        // A dollar token needs no price at all.
        model.side = .buy
        #expect(model.amountHuman == "5" && model.validation == nil && model.canReview)
    }

    @Test func maxIsForDollarTokensOnly() {
        let model = sheet("DAI")
        model.side = .sell
        model.demoSetBalance(Decimal(string: "12345678900000000000")!)
        #expect(model.canMax && model.balance == "12.34 DAI")
        model.useMax()
        #expect(model.usdText == "12.34" && model.validation == nil)
        model.usdText = "12.35"
        #expect(model.validation == "That is more than the DAI in your wallet.")
        let weth = sheet("WETH")
        weth.side = .sell
        weth.demoSetBalance(Decimal(string: "1000000000000000000")!)
        #expect(!weth.canMax && weth.balance == "1 WETH")
        let usdbc = sheet("USDBC")
        usdbc.side = .sell
        usdbc.demoSetBalance(Decimal(1_500_000))
        #expect(usdbc.balance == "1.5 USDbC")
    }

    @Test func setPairReadsDollarsForSomethingElseAsABuy() {
        let model = sheet()
        #expect(model.setPair(spend: "USDC", receive: "WETH"))
        #expect(model.side == .buy && model.symbol == "WETH" && model.counter == "USDC")
        #expect(model.setPair(spend: "WETH", receive: "DAI"))
        #expect(model.side == .sell && model.symbol == "WETH" && model.counter == "DAI")
        #expect(model.setPair(spend: "DAI", receive: "USDBC"))
        #expect(model.side == .sell && model.symbol == "DAI" && model.counter == "USDBC")
        #expect(model.spend.symbol == "DAI" && model.receive.symbol == "USDBC")
        for (spend, receive) in [("ETH", "WETH"), ("DAI", "DAI"), ("CBETH", "USDC"), ("USDC", "AERO")] {
            #expect(!model.setPair(spend: spend, receive: receive))
        }
        #expect(model.symbol == "DAI" && model.counter == "USDBC")
    }

    @Test func anExactAmountOfWethCanBeSoldAndAPairChangeDropsIt() {
        let model = sheet()
        #expect(model.setPair(spend: "WETH", receive: "USDC"))
        #expect(model.sellExactly("0.002"))
        #expect(model.amountHuman == "0.002" && model.exactSell == "0.002" && model.usdText == "2.89")
        model.choose(counter: "DAI")
        #expect(model.exactSell == nil)
        // A dollar token has no exact form: it is typed to the cent already.
        #expect(model.setPair(spend: "DAI", receive: "USDC"))
        #expect(!model.sellExactly("5"))
    }

    /// Review findings, 2026-12-08: a side flip drops the other token's balance, and a
    /// price handed in for a market that is not ETH is never kept as ETH's.
    @Test func aSideFlipDropsTheOldBalanceAndOnlyEthsPriceIsKept() {
        let model = sheet("DAI")
        model.side = .sell
        model.demoSetBalance(Decimal(string: "50000000000000000000")!)
        #expect(model.canMax)
        model.side = .buy
        #expect(model.balance == nil && model.balanceDecimal == nil && !model.canMax)
        #expect(sheet("DAI", price: 1.0).price == nil)
        #expect(sheet("AERO", price: 0.5).price == nil)
        #expect(sheet("WETH", price: 1447.8).price == 1447.8 && sheet("ETH", price: 1447.8).price == 1447.8)
    }

    /// The whole way: the pair picked, the site asked for exactly that pair, the real build
    /// read by the guard, and the review shown. Then the pair cannot move under the review.
    @Test func aPickedPairIsWhatIsAskedCheckedAndShown() async throws {
        let pair = PairFixtures.pair("USDC", "DAI")
        let model = sheet(now: try pair.now)
        model.choose(token: "DAI")
        model.usdText = "5"
        await model.review()
        #expect(site.asked == ["USDC>DAI 5"])
        #expect(model.stage == .review)
        #expect(model.intent?.sell == "USDC" && model.intent?.buy == "DAI" && model.intent?.shownMinimum != nil)
        #expect(model.readings.last?.line.hasSuffix("DAI, to your wallet") == true)
        model.choose(token: "WETH")
        model.choose(counter: "USDBC")
        #expect(!model.setPair(spend: "ETH", receive: "USDC"))
        #expect(model.symbol == "DAI" && model.counter == "USDC")
    }

    /// The site answering a different pair than the one asked is refused on the review.
    @Test func anotherPairsBuildStopsTheReview() async throws {
        final class Wrong: SwapAPI, @unchecked Sendable {
            func build(sell: String, buy: String, amountHuman: String, from: String) async throws -> SwapBuildResponse {
                .built(try PairFixtures.pair("USDC", "USDBC").build)
            }
            func refresh(_ recipe: SwapRefreshRecipe, from: String) async throws -> SwapRefreshResponse { .pending }
        }
        let now = try PairFixtures.pair("USDC", "USDBC").now
        let signer = MockSigner(address: PairFixtures.wallet)
        let model = TradeModel(symbol: "DAI", price: 1447.8, canPickToken: true, api: Wrong(), receipts: FakeReceipts(succeeded: [true]),
                               authenticator: FakeAuthenticator(), nonces: FakeNonces(), hold: MemorySendHoldStore(),
                               now: { now }, signer: { signer }, balanceReader: nil, decimalMark: ".")
        model.accountAddress = { nil }
        model.priceSource = nil
        model.usdText = "5"
        await model.review()
        guard case .problem(let sentence) = model.stage else { Issue.record("not refused: \(model.stage)"); return }
        #expect(sentence.hasSuffix("Nothing was sent."))
        #expect(model.build == nil && model.readings.isEmpty)
    }
}

@Suite struct SwapPairAskTests {
    private func read(_ text: String) -> AskCommand { AskReader.read(text) }

    @Test func aSentenceMayNameAnyTwoListedTokens() {
        #expect(read("swap 5 usdc to dai") == .trade(AskTrade(spend: "USDC", receive: "DAI", amount: .usd("5"))))
        #expect(read("swap 5 dai for usdc on base") == .trade(AskTrade(spend: "DAI", receive: "USDC", amount: .usd("5"))))
        #expect(read("swap $5 of usdbc to usdc") == .trade(AskTrade(spend: "USDBC", receive: "USDC", amount: .usd("5"))))
        #expect(read("sell 0.002 weth") == .trade(AskTrade(spend: "WETH", receive: "USDC", amount: .token("0.002"))))
        #expect(read("swap 0.002 eth to dai") == .trade(AskTrade(spend: "ETH", receive: "DAI", amount: .token("0.002"))))
        #expect(read("buy $5 of weth") == .trade(AskTrade(spend: "USDC", receive: "WETH", amount: .usd("5"))))
        #expect(read("buy $5 of eth with dai") == .trade(AskTrade(spend: "DAI", receive: "ETH", amount: .usd("5"))))
        // As before, with nothing else named.
        #expect(read("buy $5 of ETH") == .trade(AskTrade(spend: "USDC", receive: "ETH", amount: .usd("5"))))
        #expect(read("sell 0.001 ETH") == .trade(AskTrade(spend: "ETH", receive: "USDC", amount: .token("0.001"))))
        #expect(AskTrade(spend: "ETH", amount: .usd("5")) == AskTrade(spend: "ETH", receive: "USDC", amount: .usd("5")))
        #expect(AskTrade(spend: "USDC", amount: .usd("5")).receive == "ETH")
    }

    @Test func whatTheAppCannotSwapStillGoesToTheSite() {
        for text in ["swap 1 eth to weth", "swap 1 weth for eth", "swap 5 usdc to cbeth", "swap 5 usdt to usdc",
                     "swap 5 usdc to aero", "buy $5 of cbeth", "swap 5 dai to usdc on ethereum", "swap 5 dai to usdc every week"] {
            #expect(read(text) == .handOff, "\(text)")
        }
        #expect(read("swap 5 dai to dai") == .problem(AskCommand.pickTwo))
        #expect(read("swap 5.123 dai to usdc") == .problem(AskCommand.cents("DAI")))
        #expect(AskCommand.cents("USDBC") == "USDbC goes to the cent here. Use two decimal places at most.")
        #expect(AskCommand.centsOnly == "USDC goes to the cent here. Use two decimal places at most.")
    }

    /// The swap list never reaches a send: DAI, USDbC and WETH are not sent by the app.
    @Test func aSendOfANewTokenIsNotTheApps() {
        for token in ["dai", "usdbc", "weth"] {
            #expect(read("send 5 \(token) to 0x1111111111111111111111111111111111111111") == .handOff, "\(token)")
        }
    }

    @Test func theReadingNamesBothTokens() {
        #expect(AskReading.line(AskTrade(spend: "USDC", amount: .usd("5"))) == "Buy ETH with 5 USDC on Base.")
        #expect(AskReading.line(AskTrade(spend: "ETH", amount: .usd("5"))) == "Sell $5 of ETH for USDC on Base.")
        #expect(AskReading.line(AskTrade(spend: "ETH", amount: .token("0.001"))) == "Sell 0.001 ETH for USDC on Base.")
        #expect(AskReading.line(AskTrade(spend: "DAI", receive: "WETH", amount: .usd("5"))) == "Buy WETH with 5 DAI on Base.")
        #expect(AskReading.line(AskTrade(spend: "USDBC", receive: "USDC", amount: .usd("5"))) == "Sell 5 USDbC for USDC on Base.")
        #expect(AskReading.line(AskTrade(spend: "WETH", receive: "DAI", amount: .token("0.002"))) == "Sell 0.002 WETH for DAI on Base.")
    }
}
