import Foundation

// Lane trade (squad app-transact, 2026-11-30): the verifier. Pure, no network.
// It reads each step's calldata itself and refuses anything it cannot check.

/// Why a step was refused. Each has its own plain sentence.
enum GuardRefusal: Error, Hashable, Sendable {
    case wrongChain
    case expectMismatch(String)
    case unsupportedPair
    case otherAddress
    case intentMismatch(String)
    case approveTarget
    case approveNotApprove
    case approveSpender
    case approveUnlimited
    case approveTooLarge
    case approveAmount
    case approveValue
    case swapTarget
    case swapValue
    case nativeValue
    case emptyCalldata
    case unknownSelector
    case malformed
    case swapShape
    case creatorShare
    case tokenMismatch
    case amountInMismatch
    case recipientNotWallet
    case feeRecipient
    case feeBps
    case payoutMinimum
    case expired
    case deadlineMismatch
    case minimumLower
    /// fix-ios #1: the build is not exactly [swap] or [approve, swap].
    case buildShape
    /// fix-ios #4: the price floor the app enforces itself.
    case noValidUntil
    case deadlineTooFar
    case slippageTooWide
    case minimumTooLow
    case noFreshPrice
    case priceOff

    var sentence: String {
        switch self {
        case .wrongChain: return "This step is not on Base, so the app will not sign it."
        case .expectMismatch(let field): return "Pantessa's server named a \(field) the app does not trust."
        case .unsupportedPair: return "The app can only swap ETH, WETH, USDC, USDbC and DAI on Base for now, and cbBTC for USDC, and not a token for itself."
        case .otherAddress: return "This trade was built for a different wallet than the one signing."
        case .intentMismatch(let field): return "The trade changed (\(field)) from what you reviewed."
        case .approveTarget: return "The approval is not for the token you are selling."
        case .approveNotApprove: return "The approval step is not a plain token approval."
        case .approveSpender: return "The approval would let someone other than the Uniswap router take your tokens."
        case .approveUnlimited: return "The approval asks for an unlimited amount. The app only signs exact approvals."
        case .approveTooLarge: return "The approval asks for more than you are selling."
        case .approveAmount: return "The approval is not for exactly the amount you are selling."
        case .approveValue: return "The approval would also send ETH."
        case .swapTarget: return "The swap is not sent to the Uniswap router."
        case .swapValue: return "The swap would send ETH you did not ask to sell."
        case .nativeValue: return "The swap would send a different amount of ETH than you asked."
        case .emptyCalldata: return "The swap has no instructions."
        case .unknownSelector: return "The swap calls something the app does not recognise."
        case .malformed: return "The swap's instructions could not be read."
        case .swapShape: return "The swap has steps the app does not expect."
        case .creatorShare: return "This trade pays a link creator, which the app cannot check yet. Trade it on pantessa.com."
        case .tokenMismatch: return "The swap trades different tokens than you asked."
        case .amountInMismatch: return "The swap spends a different amount than you asked."
        case .recipientNotWallet: return "The swap would send what you buy to someone else."
        case .feeRecipient: return "The fee would go somewhere other than Pantessa."
        case .feeBps: return "The fee in the swap is not the fee you were shown."
        case .payoutMinimum: return "The swap's two minimums disagree."
        case .expired: return "This price has run out. Getting a new one."
        case .deadlineMismatch: return "The swap's deadline does not match its quote."
        case .minimumLower: return "The new price gives you less than you were shown."
        case .noValidUntil: return "This price has no end time, so the app will not sign it."
        case .deadlineTooFar: return "This swap would stay valid for too long. The app signs swaps that end within 30 minutes."
        case .slippageTooWide: return "This swap allows the price to slip more than Pantessa's 0.5%."
        case .minimumTooLow: return "The least you would get is too far below the price shown."
        case .noFreshPrice: return "The app has no fresh price of its own to check this one against. Close this and try again."
        case .priceOff: return "This price is more than 2% away from the app's own price for these tokens. The app will not sign it."
        case .buildShape: return "This trade has a different set of steps from the one swap the app expects."
        }
    }
}

/// What the app itself read out of one step, in plain words.
struct StepReading: Equatable, Sendable {
    let kind: SwapStep.Kind
    let tx: EvmTx
    /// "Allow the Uniswap router to take exactly 5 USDC".
    let line: String
    /// Fields the app did not verify, said plainly. Empty when everything was checked.
    let notVerified: [String]
    /// The swap's guaranteed minimum after the fee, in the buy token's atoms.
    let minimumAtoms: Decimal?
    /// Unix seconds the step stops being valid (swap only).
    let validUntil: Int?
}

struct TradeGuard {
    /// A step closer than this to its `validUntil` is refused; the caller re-quotes.
    static let safetyMargin: TimeInterval = 30
    /// fix-ios #4. The server's slippage constant: website lib/uniswap-venue.ts:57
    /// `UNI_DEFAULT_SLIPPAGE_BPS = 50`, used by lib/app-swap.ts:144 for every app build.
    static let maxSlippageBps = 50
    /// "At least" (before the fee) may sit at most this far under "You get about": the
    /// slippage plus 50 bps for the server rounding the human figure it sends.
    static let floorBps = maxSlippageBps + 50
    /// The build's implied price must be within this of the app's own quote for that market.
    static let priceTolerance: Decimal = 0.02
    /// The app's own quote must be at most this old.
    static let referenceMaxAge: TimeInterval = 300
    /// A multicall deadline further ahead than this is refused.
    static let maxDeadlineAhead: TimeInterval = 30 * 60

    let intent: TradeIntent
    /// The signer's own address.
    let wallet: String
    var now: () -> Date = Date.init

    // Apps slice 2: the swap list (`PinnedBase.swapTokens`), not the send list. The asset
    // page's trade, slice 2: and a chart's own market token (`PinnedBase.marketTokens`).
    private var sell: PinnedBase.Token? { PinnedBase.tradeToken(intent.sell) }
    private var buy: PinnedBase.Token? { PinnedBase.tradeToken(intent.buy) }

    /// Checks the whole build's `expect` against the pinned list and the intent.
    func checkBuild(_ build: SwapBuild) throws {
        // Two listed tokens that are not one contract (ETH for WETH is a wrap, not a swap),
        // or a market token against USDC (`PinnedBase.tradable`).
        guard let sell, let buy, sell.address != buy.address, PinnedBase.tradable(sell.symbol, buy.symbol) else {
            throw GuardRefusal.unsupportedPair
        }
        guard same(intent.from, wallet) else { throw GuardRefusal.otherAddress }
        // fix-ios #1: one build, one swap, last. Selling ETH: [swap]. Selling a token: [swap]
        // (allowance already set) or [approve, swap]. The server's allowance reset
        // (`v3ApprovalSteps` resetTx, website lib/uniswap-venue.ts) is only for tokens like
        // USDT; none of the listed tokens needs it, so [approve, approve, swap] is refused too.
        let kinds = build.steps.map(\.kind)
        guard kinds == [.swap] || (!sell.isNative && kinds == [.approve, .swap]) else { throw GuardRefusal.buildShape }
        let e = build.expect
        guard e.chainId == PinnedBase.chainId else { throw GuardRefusal.wrongChain }
        guard same(e.router, PinnedBase.router) else { throw GuardRefusal.expectMismatch("router") }
        guard same(e.spender, PinnedBase.spender) else { throw GuardRefusal.expectMismatch("approval spender") }
        guard same(e.treasury, PinnedBase.treasury) else { throw GuardRefusal.expectMismatch("fee address") }
        guard same(e.sellTokenAddress, sell.address), e.sellIsNative == sell.isNative else {
            throw GuardRefusal.expectMismatch("token to sell")
        }
        guard same(e.buyTokenAddress, buy.address), e.buyIsNative == buy.isNative else {
            throw GuardRefusal.expectMismatch("token to buy")
        }
        guard build.quote.sell.symbol.uppercased() == sell.symbol,
              build.quote.buyMin.symbol.uppercased() == buy.symbol else { throw GuardRefusal.intentMismatch("tokens") }
        guard build.quote.sell.amount == intent.amountHuman else { throw GuardRefusal.intentMismatch("amount") }
        // No link slug sent: exactly 20 bps. A slug sent from a link: 20 or 50 (security-web.md #5).
        guard intent.linkSlug == nil ? build.fee.bps == 20 : PinnedBase.feeBps.contains(build.fee.bps) else {
            throw GuardRefusal.feeBps
        }
        guard build.fee.creator == nil, (build.fee.creatorBps ?? 0) == 0 else { throw GuardRefusal.creatorShare }
    }

    /// Verifies one step of `build` and returns what the app read from it.
    func verify(step: SwapStep, in build: SwapBuild) throws -> StepReading {
        try checkBuild(build)
        guard step.tx.chainId == PinnedBase.chainId else { throw GuardRefusal.wrongChain }
        switch step.kind {
        case .approve: return try verifyApprove(step)
        case .swap: return try verifySwap(step, fee: build.fee.bps, quote: build.quote)
        }
    }

    /// fix-ios #2: the transaction the signer gets, REBUILT from what the guard parsed:
    /// lowercase `0x` address, lowercase `0x` calldata, canonical decimal value, the
    /// pinned chain id. None of the server's own strings reach the SDK.
    private func canonical(to: String, data: ABIReader, value: String) -> EvmTx {
        EvmTx(to: to, data: "0x" + data.hex, value: value, chainId: PinnedBase.chainId)
    }

    // MARK: Approve

    private func verifyApprove(_ step: SwapStep) throws -> StepReading {
        guard let sell, let amountIn = Atoms.fromHuman(intent.amountHuman, decimals: sell.decimals) else {
            throw GuardRefusal.unsupportedPair
        }
        // Selling native ETH never needs an approval.
        guard !sell.isNative, let to = StrictASCII.address(step.tx.to), to == sell.address else { throw GuardRefusal.approveTarget }
        guard let value = StrictASCII.value(step.tx.value), value.atoms == 0 else { throw GuardRefusal.approveValue }
        guard let data = ABIReader(step.tx.data), data.byteCount == 68,
              data.selector == PinnedBase.approveSelector, let args = data.args else { throw GuardRefusal.approveNotApprove }
        guard let spender = args.address(0) else { throw GuardRefusal.approveNotApprove }
        guard same(spender, PinnedBase.spender) else { throw GuardRefusal.approveSpender }
        guard let digits = args.uint(1) else { throw GuardRefusal.approveNotApprove }
        guard let amount = Atoms.parse(digits) else { throw GuardRefusal.approveUnlimited }
        if amount > amountIn { throw GuardRefusal.approveTooLarge }
        guard amount == amountIn else { throw GuardRefusal.approveAmount }
        let human = Atoms.human(amount, decimals: sell.decimals, places: PinnedBase.places(sell))
        return StepReading(kind: .approve, tx: canonical(to: to, data: data, value: value.canonical),
                           line: "Allow the Uniswap router to take exactly \(human) \(PinnedBase.label(sell.symbol))",
                           notVerified: [], minimumAtoms: nil, validUntil: nil)
    }

    // MARK: Swap

    private func verifySwap(_ step: SwapStep, fee: Int, quote: SwapQuote) throws -> StepReading {
        guard let sell, let buy, let amountIn = Atoms.fromHuman(intent.amountHuman, decimals: sell.decimals) else {
            throw GuardRefusal.unsupportedPair
        }
        guard let to = StrictASCII.address(step.tx.to), to == PinnedBase.router else { throw GuardRefusal.swapTarget }
        let value = StrictASCII.value(step.tx.value)
        if sell.isNative {
            guard let value, value.atoms == amountIn else { throw GuardRefusal.nativeValue }
        } else {
            guard let value, value.atoms == 0 else { throw GuardRefusal.swapValue }
        }
        let canonicalValue = value?.canonical ?? "0"

        guard let data = ABIReader(step.tx.data), data.byteCount > 0 else { throw GuardRefusal.emptyCalldata }
        guard data.selector == PinnedBase.multicallSelector else { throw GuardRefusal.unknownSelector }
        guard let (deadline, calls) = data.args?.multicall() else { throw GuardRefusal.malformed }

        // Freshness: the quote's own validUntil, required (fix-ios #4), and a deadline
        // no more than 30 minutes ahead.
        guard let validUntil = step.validUntil else { throw GuardRefusal.noValidUntil }
        guard deadline <= validUntil else { throw GuardRefusal.deadlineMismatch }
        guard TimeInterval(deadline) <= now().timeIntervalSince1970 + Self.maxDeadlineAhead else {
            throw GuardRefusal.deadlineTooFar
        }
        guard now().timeIntervalSince1970 + Self.safetyMargin < TimeInterval(min(validUntil, deadline)) else {
            throw GuardRefusal.expired
        }

        let selectors = calls.map { $0.selector ?? "" }
        if selectors.contains(where: PinnedBase.creatorSelectors.contains) { throw GuardRefusal.creatorShare }
        let known: Set<String> = [PinnedBase.exactInputSingle, PinnedBase.sweepTokenWithFee, PinnedBase.unwrapWETH9WithFee]
        guard selectors.allSatisfy(known.contains) else { throw GuardRefusal.unknownSelector }
        if selectors.filter({ $0 == PinnedBase.sweepTokenWithFee }).count > 1 { throw GuardRefusal.creatorShare }
        guard calls.count == 2, selectors[0] == PinnedBase.exactInputSingle else { throw GuardRefusal.swapShape }

        // exactInputSingle((tokenIn, tokenOut, fee, recipient, amountIn, amountOutMinimum, sqrtPriceLimitX96))
        guard calls[0].byteCount == 4 + 7 * 32, let swap = calls[0].args,
              let tokenIn = swap.address(0), let tokenOut = swap.address(1),
              let recipient = swap.address(3), let swapIn = Atoms.parse(swap.uint(4)),
              let swapMin = Atoms.parse(swap.uint(5)), let limit = swap.uint(6) else { throw GuardRefusal.malformed }
        guard same(tokenIn, sell.address), same(tokenOut, buy.address) else { throw GuardRefusal.tokenMismatch }
        guard swapIn == amountIn else { throw GuardRefusal.amountInMismatch }
        guard same(recipient, PinnedBase.addressThis), limit == "0" else { throw GuardRefusal.swapShape }
        guard let poolFee = swap.uint(2), PinnedBase.poolFees.contains(poolFee) else { throw GuardRefusal.swapShape }

        // The payout: the router sends the output to the wallet, minus the fee to the treasury.
        let payout = calls[1]
        let payoutMin: Decimal
        let payTo: String
        let bips: String
        let feeTo: String
        if buy.isNative {
            // unwrapWETH9WithFee(amountMinimum, recipient, feeBips, feeRecipient)
            guard selectors[1] == PinnedBase.unwrapWETH9WithFee else { throw GuardRefusal.swapShape }
            guard payout.byteCount == 4 + 4 * 32, let a = payout.args, let m = Atoms.parse(a.uint(0)),
                  let r = a.address(1), let b = a.uint(2), let f = a.address(3) else { throw GuardRefusal.malformed }
            (payoutMin, payTo, bips, feeTo) = (m, r, b, f)
        } else {
            // sweepTokenWithFee(token, amountMinimum, recipient, feeBips, feeRecipient)
            guard selectors[1] == PinnedBase.sweepTokenWithFee else { throw GuardRefusal.swapShape }
            guard payout.byteCount == 4 + 5 * 32, let a = payout.args, let token = a.address(0),
                  let m = Atoms.parse(a.uint(1)), let r = a.address(2), let b = a.uint(3),
                  let f = a.address(4) else { throw GuardRefusal.malformed }
            guard same(token, buy.address) else { throw GuardRefusal.tokenMismatch }
            (payoutMin, payTo, bips, feeTo) = (m, r, b, f)
        }
        guard same(payTo, wallet) else { throw GuardRefusal.recipientNotWallet }
        guard same(feeTo, PinnedBase.treasury) else { throw GuardRefusal.feeRecipient }
        guard bips == String(fee) else { throw GuardRefusal.feeBps }
        guard payoutMin == swapMin else { throw GuardRefusal.payoutMinimum }

        // What reaches the wallet at least: the bound minus the fee, rounded down.
        let minimum = Atoms.floorDiv(payoutMin * Decimal(10_000 - fee), by: 10_000)
        if let shown = intent.shownMinimum, minimum < shown { throw GuardRefusal.minimumLower }
        try checkPrice(quote: quote, amountIn: amountIn, payoutMin: payoutMin, sell: sell, buy: buy)

        let inHuman = Atoms.human(amountIn, decimals: sell.decimals, places: PinnedBase.places(sell))
        let minHuman = Atoms.human(minimum, decimals: buy.decimals, places: PinnedBase.places(buy))
        return StepReading(
            kind: .swap, tx: canonical(to: to, data: data, value: canonicalValue),
            line: "Swap \(inHuman) \(PinnedBase.label(sell.symbol)) for at least \(minHuman) \(PinnedBase.label(buy.symbol)), to your wallet",
            notVerified: [],
            minimumAtoms: minimum, validUntil: validUntil)
    }

    // MARK: Price (fix-ios #4)

    /// The minimum the calldata guarantees (before the fee) must be within `floorBps` of the
    /// build's expected output, and what is paid must be worth what is expected back, within
    /// 2%, at the app's own prices: a dollar for a dollar token, the app's fresh quote for
    /// the token's own market otherwise (ETH's for ETH and WETH, BTC's for cbBTC). A pair
    /// with such a token in it and no fresh quote for that market: refuse, never guess.
    private func checkPrice(quote: SwapQuote, amountIn: Decimal, payoutMin: Decimal,
                            sell: PinnedBase.Token, buy: PinnedBase.Token) throws {
        guard quote.slippageBps <= Self.maxSlippageBps else { throw GuardRefusal.slippageTooWide }
        guard quote.buyExpected.symbol.uppercased() == buy.symbol,
              let expected = Atoms.fromHuman(quote.buyExpected.amount, decimals: buy.decimals), expected > 0 else {
            throw GuardRefusal.minimumTooLow
        }
        guard payoutMin * 10_000 >= expected * Decimal(10_000 - Self.floorBps) else { throw GuardRefusal.minimumTooLow }
        // The site writes `buyExpected` for people, cut to six places (website lib/cow.ts
        // `formatAtoms`): of a token with more, a small amount reads up to one unit of the
        // sixth place low ("0.000021" cbBTC for 0.00002146, 2% under). The calldata's own
        // minimum is exact and the router enforces it, so what comes back is never counted
        // as less than that, by at most the one unit the cut can hide. A token of six
        // decimals or fewer hides nothing, and nothing changes for it.
        let hidden = buy.decimals > 6 ? pow(Decimal(10), buy.decimals - 6) : 0
        let comesBack = min(max(expected, payoutMin), expected + hidden)
        let paid = amountIn / pow(Decimal(10), sell.decimals) * (try dollars(per: sell))
        let back = comesBack / pow(Decimal(10), buy.decimals) * (try dollars(per: buy))
        guard paid > 0, back > 0 else { throw GuardRefusal.priceOff }
        // The larger over the smaller: the same bound whichever way the trade runs.
        let off = (paid > back ? paid / back : back / paid) - 1
        guard off <= Self.priceTolerance else { throw GuardRefusal.priceOff }
    }

    /// The app's own dollars for one whole token. Dollar tokens are one dollar
    /// (`PinnedBase.dollarTokens`); every other listed token is priced at the app's own
    /// quote for its market (`PinnedBase.market(of:)`), which must be THE market the
    /// intent's price is of, and fresh. So a pair of two markets (cbBTC for ETH) has no
    /// price here and is refused.
    private func dollars(per token: PinnedBase.Token) throws -> Decimal {
        if PinnedBase.isDollar(token) { return 1 }
        guard let market = PinnedBase.market(of: token), market == intent.referenceMarket else {
            throw GuardRefusal.unsupportedPair
        }
        guard let reference = intent.referencePrice, reference > 0, let at = intent.referenceAt,
              now().timeIntervalSince(at) <= Self.referenceMaxAge, now().timeIntervalSince(at) >= -60 else {
            throw GuardRefusal.noFreshPrice
        }
        return reference
    }

    /// How far "At least" (after the fee, `minimum`) sits under "You get about", in percent.
    static func percentBelow(minimum: Decimal, expectedHuman: String, decimals: Int) -> Decimal? {
        guard let expected = Atoms.fromHuman(expectedHuman, decimals: decimals), expected > 0 else { return nil }
        return (1 - minimum / expected) * 100
    }

    // MARK: Helpers

    /// Same address, ASCII only (fix-ios #2).
    private func same(_ a: String, _ b: String) -> Bool {
        guard let a = StrictASCII.address(a), let b = StrictASCII.address(b) else { return false }
        return a == b
    }
}
