import Foundation

// A plan paid for with ETH (2026-12-16, Nate: "lend $1 on morpho" from a wallet that held
// only ETH was a dead end; "build the path to make it work without needing to do all the
// steps").
//
// When a lend is short of its token and the wallet holds ETH, the plan gains one step in
// front: a swap of ETH for exactly what is missing, on Uniswap. The phone builds that swap
// itself, in the one shape the site's own builder writes and `TradeGuard` already reads
// (website lib/uniswap-venue.ts):
//
//   SwapRouter02.multicall(deadline, [
//     exactInputSingle((WETH, token, 500, ADDRESS_THIS, ethIn, minimum, 0)),   value = ethIn
//     sweepTokenWithFee(token, minimum, wallet, 20, treasury)
//   ])
//
// The ETH that leaves is exact (it is the transaction's value). What arrives is at least
// `minimum` less Pantessa's 0.20%, the fee of every swap, or the whole call reverts and
// nothing is swapped. Anything the pool gives above the minimum stays in the wallet.
//
// Every address is compiled in. Checked 2026-12-16 on two public Base nodes
// (mainnet.base.org, base-rpc.publicnode.com), which agreed on every answer:
//   router  0x2626…e481  `PinnedBase.router`; factory() 0x33128a8f…fdfd, WETH9() 0x4200…0006
//   quoter  0x3d4e…b76a  QuoterV2; the SAME factory() and WETH9() as the router
//   feed    0x7104…bb70  Chainlink; description() "ETH / USD", decimals() 8
// and the call this file builds was simulated with `eth_call` on both (0.000737 ETH for a
// minimum of 1.002005 USDC: the pool gave 1.007015, of which about 1.005 reached the wallet
// and the rest was the fee; the same call with the minimum doubled reverted "Too little
// received"). Nothing was signed or sent.
//
// The price is the pool's own, asked of Uniswap's quoter, and the phone does not take the
// pool's word alone: the price the quote implies must be within 2% of Chainlink's ETH / USD
// feed, read from the chain by the phone, or no plan is made. The signing door then holds
// the swap to Chainlink's price again, by itself, before Face ID (`SendGuard.checkSwapPrice`):
// a plan maker that got the price wrong is not what stands between a person and a bad swap.

/// The swap that pays for a plan. It takes no wish of its own: `PlanMaker` asks it for a
/// step when another recipe's plan is short of a token.
struct FundRecipe: PlanRecipe {
    static let app = "uniswap"
    static let router = PinnedBase.router
    static let contractName = "Uniswap's router on Base"
    /// Uniswap's QuoterV2 on Base.
    static let quoter = "0x3d4e44eb1374240ce5f1b871ab261cd16335b76a"
    /// Chainlink's ETH / USD feed on Base, 8 decimals.
    static let ethUsdFeed = "0x71041dddad3595f9ced3dccfbe3d1f4b0a16bb70"
    static let feedDecimals = 8
    /// quoteExactOutputSingle((tokenIn, tokenOut, amount, fee, sqrtPriceLimitX96))
    static let quoteSelector = "bd21704a"
    /// latestRoundData() → (roundId, answer, startedAt, updatedAt, answeredInRound)
    static let feedSelector = "feaf968c"

    /// The one pool: WETH and the token at 0.05%, the cheap one for the small amounts this
    /// is for. A large amount moves its price, and the price check then refuses it.
    static let poolFee = 500
    /// Pantessa's fee on a swap, as on the trade sheet with no link (website lib/fees.ts).
    static let feeBps = 20
    /// How far the price may move before the swap refuses itself: the site's 0.5%.
    static let slippageBps = TradeGuard.maxSlippageBps
    /// The pool's price must be within this of Chainlink's.
    static let priceTolerance: Decimal = 0.02
    /// Chainlink's answer must be at most this old. The feed's own heartbeat is 20 minutes
    /// (the longest gap in 39 rounds read on 2026-12-16 was under 16).
    static let feedMaxAge: TimeInterval = 30 * 60
    /// The swap stops being valid this long after the plan is made.
    static let deadlineAhead: TimeInterval = 10 * 60
    /// A card still waiting for its hold makes the plan again this long before that.
    static let refreshBefore: TimeInterval = 4 * 60
    /// The ETH that leaves is rounded UP to a millionth of an ETH, so the card can write
    /// it exactly in six places.
    static let ethStep: Decimal = 1_000_000_000_000
    /// ETH left in the wallet for the network fees of every step, as a wrap leaves.
    static let feeReserveWei = WrapRecipe.feeReserveWei

    /// What the swap may buy: dollar tokens of the swap list. One dollar is what the price
    /// check counts them as (`PinnedBase.dollarTokens`).
    static let buys = ["USDC"]
    static func buyable(_ symbol: String) -> PinnedBase.Token? {
        guard buys.contains(symbol.uppercased()), let token = PinnedBase.swapToken(symbol),
              !token.isNative, PinnedBase.isDollar(token) else { return nil }
        return token
    }

    // MARK: A recipe that takes no wish

    var offers: [PlanOffer] { [] }
    func facts(for wish: PlanWish, wallet: String, chain: PlanChainReading) async throws -> PlanFacts { throw PlanRefusal.noRecipe }
    func plan(for wish: PlanWish, wallet: String, facts: PlanFacts) throws -> Plan { throw PlanRefusal.noRecipe }
    func wish(in tx: EvmTx, wallet: String) -> PlanWish? { nil }
    func reading(of tx: EvmTx, wallet: String) -> PlanReading? {
        Self.read(tx, wallet: wallet).flatMap { Self.reading(of: $0) }
    }

    // MARK: The swap, as numbers

    struct Swap: Equatable, Sendable {
        /// Wei that leave: the transaction's value and the swap's amountIn.
        let ethIn: Decimal
        /// The least the pool must pay out, before the fee, or the call reverts.
        let minimum: Decimal
        let token: PinnedBase.Token
        /// Unix seconds.
        let deadline: Int

        /// The least that reaches the wallet: the minimum less the fee, rounded down.
        var arrives: Decimal { Atoms.floorDiv(minimum * Decimal(10_000 - FundRecipe.feeBps), by: 10_000) }
    }

    /// The pool minimum that leaves at least `need` in the wallet after the fee.
    static func minimum(for need: Decimal) -> Decimal { ceilDiv(need * 10_000, by: Decimal(10_000 - feeBps)) }

    /// The ETH to send for a quote: the slippage on top, rounded up to `ethStep`.
    static func ethIn(forQuote quote: Decimal) -> Decimal {
        ceilDiv(ceilDiv(quote * Decimal(10_000 + slippageBps), by: 10_000), by: ethStep) * ethStep
    }

    static func ceilDiv(_ x: Decimal, by d: Decimal) -> Decimal {
        let floor = Atoms.floorDiv(x, by: d)
        return floor * d == x ? floor : floor + 1
    }

    // MARK: Build

    static func build(_ swap: Swap, wallet: String) -> EvmTx? {
        guard let wallet = StrictASCII.address(wallet), swap.ethIn > 0, swap.minimum > 0, swap.deadline > 0,
              let value = PlanABI.digits(swap.ethIn),
              let trade = PlanABI.calldata(PinnedBase.exactInputSingle, [
                  PlanABI.word(address: PinnedBase.weth), PlanABI.word(address: swap.token.address),
                  PlanABI.word(int: poolFee), PlanABI.word(address: PinnedBase.addressThis),
                  PlanABI.word(uint: swap.ethIn), PlanABI.word(uint: swap.minimum), PlanABI.word(int: 0),
              ]),
              let payout = PlanABI.calldata(PinnedBase.sweepTokenWithFee, [
                  PlanABI.word(address: swap.token.address), PlanABI.word(uint: swap.minimum),
                  PlanABI.word(address: wallet), PlanABI.word(int: feeBps), PlanABI.word(address: PinnedBase.treasury),
              ]),
              let data = multicall(deadline: swap.deadline, calls: [trade, payout])
        else { return nil }
        return EvmTx(to: router, data: data, value: value, chainId: WalletChain.base)
    }

    /// `multicall(uint256 deadline, bytes[] data)` in the one canonical layout
    /// `ABIReader.multicall()` reads: the array right after the two head words, each call
    /// right after the one before, padded to 32 bytes, nothing after the last.
    static func multicall(deadline: Int, calls: [String]) -> String? {
        var offsets = ""
        var tail = ""
        var next = calls.count * 32
        for call in calls {
            guard let body = StrictASCII.hexBody(call), body.utf8.count % 2 == 0, body.utf8.count >= 8,
                  let offset = PlanABI.word(int: next), let length = PlanABI.word(int: body.utf8.count / 2)
            else { return nil }
            let padded = body + String(repeating: "0", count: (64 - body.utf8.count % 64) % 64)
            offsets += offset
            tail += length + padded
            next += 32 + padded.utf8.count / 2
        }
        guard let deadline = PlanABI.word(int: deadline), let array = PlanABI.word(int: 64),
              let count = PlanABI.word(int: calls.count) else { return nil }
        return "0x" + PinnedBase.multicallSelector + deadline + array + count + offsets + tail
    }

    // MARK: Read

    /// Reads a transaction as this swap, or nil: one byte that is not what `build` writes
    /// for the numbers it carries and it is not this recipe's. Pure. What the door runs.
    static func read(_ tx: EvmTx, wallet: String) -> Swap? {
        guard let wallet = StrictASCII.address(wallet), tx.chainId == WalletChain.base, tx.to == router,
              let value = StrictASCII.value(tx.value), value.atoms > 0,
              let data = ABIReader(tx.data), data.selector == PinnedBase.multicallSelector,
              let (deadline, calls) = data.args?.multicall(), calls.count == 2,
              // exactInputSingle((tokenIn, tokenOut, fee, recipient, amountIn, amountOutMinimum, sqrtPriceLimitX96))
              calls[0].selector == PinnedBase.exactInputSingle, calls[0].byteCount == 4 + 7 * 32,
              let trade = calls[0].args,
              trade.address(0) == PinnedBase.weth, let tokenOut = trade.address(1),
              trade.uint(2) == String(poolFee), trade.address(3) == PinnedBase.addressThis,
              let amountIn = Atoms.parse(trade.uint(4)), amountIn == value.atoms,
              // Whole millionths of an ETH, so the card's six places are the exact amount.
              Atoms.floorDiv(amountIn, by: ethStep) * ethStep == amountIn,
              let minimum = Atoms.parse(trade.uint(5)), minimum > 0, trade.uint(6) == "0",
              // sweepTokenWithFee(token, amountMinimum, recipient, feeBips, feeRecipient)
              calls[1].selector == PinnedBase.sweepTokenWithFee, calls[1].byteCount == 4 + 5 * 32,
              let payout = calls[1].args,
              payout.address(0) == tokenOut, Atoms.parse(payout.uint(1)) == minimum,
              payout.address(2) == wallet, payout.uint(3) == String(feeBps),
              payout.address(4) == PinnedBase.treasury,
              let token = buys.compactMap(buyable).first(where: { $0.address == tokenOut })
        else { return nil }
        let swap = Swap(ethIn: amountIn, minimum: minimum, token: token, deadline: deadline)
        // One spelling: the bytes are exactly what the builder writes for these numbers,
        // and the swap leaves something in the wallet.
        guard swap.arrives > 0, build(swap, wallet: wallet) == tx else { return nil }
        return swap
    }

    /// When the swap stops being valid, read from its own bytes. For the door's clock.
    static func deadline(of tx: EvmTx, wallet: String) -> Int? { read(tx, wallet: wallet)?.deadline }

    static func reading(of swap: Swap) -> PlanReading? {
        guard let ethAtoms = PlanABI.digits(swap.ethIn), let gotAtoms = PlanABI.digits(swap.arrives) else { return nil }
        let eth = PlanMoney(symbol: "ETH", human: Atoms.human(swap.ethIn, decimals: 18, places: 6), atoms: ethAtoms)
        let symbol = PinnedBase.label(swap.token.symbol)
        let got = PlanMoney(symbol: symbol, human: Atoms.human(swap.arrives, decimals: swap.token.decimals, places: swap.token.decimals), atoms: gotAtoms)
        return PlanReading(
            kind: .swap,
            leaves: eth,
            arrives: got,
            contract: router,
            contractName: contractName,
            checks: [
                "Goes to Uniswap's router on Base",
                "At least \(got.line) arrives in this wallet, or nothing is swapped",
                "Pantessa's fee is 0.20% of what the swap buys, as on every swap",
                "Uniswap's pool keeps 0.05%, inside the price. Nobody else is paid",
            ]
        )
    }

    static func title(_ swap: Swap) -> String {
        guard let reading = reading(of: swap), let eth = reading.leaves, let got = reading.arrives else { return "Swap ETH" }
        return "Swap \(eth.line) for at least \(got.line)"
    }

    // MARK: The step, from the chain

    static func short(_ gap: PlanMoney) -> String { "You are short \(gap.line) in your wallet on Base" }

    static func noEth(_ gap: PlanMoney) -> PlanRefusal {
        PlanRefusal(code: "fund-eth", sentence: "\(short(gap)), and there is not enough ETH there to swap for it.")
    }
    static func noPrice(_ gap: PlanMoney) -> PlanRefusal {
        PlanRefusal(code: "fund-price", sentence: "\(short(gap)). The app would swap ETH for it, but it could not check Uniswap's price against a second source just now. Try again in a minute.")
    }
    static func priceOff(_ gap: PlanMoney) -> PlanRefusal {
        PlanRefusal(code: "fund-price-off", sentence: "\(short(gap)). The app would swap ETH for it, but Uniswap's price for that much is more than 2% away from Chainlink's right now, so it will not. A smaller amount may work.")
    }
    static let readBack = PlanRefusal(code: "read-back", sentence: "The app built a step that did not read back as what you asked, so it will not sign it.")

    /// The swap that buys `gap` with ETH, as the first step of a plan. `eth` is the wei the
    /// wallet holds. Throws `PlanRefusal`: not a token it buys, not enough ETH, no second
    /// price, a price too far from it.
    static func step(buying gap: PlanMoney, wallet: String, eth: Decimal, chain: PlanChainReading,
                     now: Date = Date()) async throws -> PlanStep {
        guard let wallet = StrictASCII.address(wallet) else { throw PlanRefusal.noWallet }
        guard let token = buyable(gap.symbol), let need = Atoms.parse(gap.atoms), need > 0 else { throw PlanRefusal.noRecipe }
        // No ETH at all: say so before asking the chain anything.
        guard eth > feeReserveWei else { throw noEth(gap) }
        let least = Self.minimum(for: need)
        let wei = try await Self.quote(of: least, token: token, gap: gap, chain: chain, now: now)
        let sent = Self.ethIn(forQuote: wei)
        guard eth >= sent + feeReserveWei else { throw noEth(gap) }
        let swap = Swap(ethIn: sent, minimum: least, token: token, deadline: Int(now.timeIntervalSince1970 + deadlineAhead))
        guard swap.arrives >= need, let tx = build(swap, wallet: wallet), read(tx, wallet: wallet) == swap,
              let reading = reading(of: swap)
        else { throw readBack }
        return PlanStep(id: 0, app: app, title: title(swap), tx: tx, reading: reading)
    }

    /// Wei the pool asks for `minimum` of the token, checked against Chainlink.
    static func quote(of minimum: Decimal, token: PinnedBase.Token, gap: PlanMoney,
                      chain: PlanChainReading, now: Date) async throws -> Decimal {
        #if DEBUG
        // A stand-in wallet talks to nothing: its price is made up here (2,500 dollars an
        // ETH) and nothing is read. Only for the app's own live chain: a test's fake chain
        // is always read.
        if chain is PlanChain, Features.walletStandIn != nil {
            return ceilDiv(minimum * pow(Decimal(10), 18 - token.decimals), by: 2_500)
        }
        #endif
        guard let quoteCall = PlanABI.calldata(quoteSelector, [
            PlanABI.word(address: PinnedBase.weth), PlanABI.word(address: token.address),
            PlanABI.word(uint: minimum), PlanABI.word(int: poolFee), PlanABI.word(int: 0),
        ]) else { throw readBack }
        async let quoted = chain.call(to: quoter, data: quoteCall)
        async let feed = ethUsd(chain: chain, now: now)
        guard let answer = try await feed else { throw noPrice(gap) }
        // The pool cannot quote it (too much for it, or the node could not be reached):
        // Chainlink answered, so this is said as a price that could not be had.
        guard let reply = try? await quoted, let wei = word(reply, 0), wei > 0 else { throw noPrice(gap) }
        // Dollars paid at Chainlink's price against dollars bought (a dollar token is a
        // dollar): the larger over the smaller, as the trade guard measures it.
        let paid = wei / pow(Decimal(10), 18) * answer / pow(Decimal(10), feedDecimals)
        let bought = minimum / pow(Decimal(10), token.decimals)
        guard paid > 0, bought > 0 else { throw noPrice(gap) }
        let off = (paid > bought ? paid / bought : bought / paid) - 1
        guard off <= priceTolerance else { throw priceOff(gap) }
        return wei
    }

    /// Chainlink's price of one ETH in dollars, with `feedDecimals` decimals, read from the
    /// chain. Nil: the feed's answer is not a price, is older than `feedMaxAge`, or is from
    /// the future. Throws when the chain cannot be read. The maker and the signing door
    /// both ask here, each for itself.
    static func ethUsd(chain: PlanChainReading, now: Date) async throws -> Decimal? {
        #if DEBUG
        // A stand-in wallet talks to nothing: 2,500 dollars, the price its quote is made at.
        if chain is PlanChain, Features.walletStandIn != nil { return 2_500 * pow(Decimal(10), feedDecimals) }
        #endif
        let round = try await chain.call(to: ethUsdFeed, data: "0x" + feedSelector)
        guard let answer = word(round, 1), answer > 0, let updated = word(round, 3) else { return nil }
        let age = Decimal(now.timeIntervalSince1970) - updated
        guard age <= Decimal(feedMaxAge), age >= -300 else { return nil }
        return answer
    }

    /// Wei that `minimum` atoms of a dollar token are worth at Chainlink's price.
    static func fairWei(for minimum: Decimal, token: PinnedBase.Token, ethUsd: Decimal) -> Decimal {
        minimum / ethUsd * pow(Decimal(10), 18 - token.decimals + feedDecimals)
    }

    /// Word `index` of an `eth_call` answer as a whole number. Nil when it is missing, not
    /// hex, or too large to be a real amount (more than 124 bits, so a negative int256 too).
    static func word(_ answer: String, _ index: Int) -> Decimal? {
        guard let body = StrictASCII.hexBody(answer) else { return nil }
        let scalars = Array(body.unicodeScalars)
        guard index >= 0, scalars.count >= (index + 1) * 64 else { return nil }
        let word = scalars[(index * 64)..<((index + 1) * 64)]
        guard word.prefix(33).allSatisfy({ $0 == "0" }) else { return nil }
        var value: Decimal = 0
        for scalar in word.dropFirst(33) {
            let digit = scalar.value <= 57 ? scalar.value - 48 : scalar.value - 87
            value = value * 16 + Decimal(digit)
        }
        return value
    }
}
