import Foundation
import Testing
@testable import Pantessa

// The asset page's trade, slice 2 (2026-12-08): REAL answers of the site's own builder for
// bitcoin on Base. Made on 2026-12-08 by calling website `lib/app-swap.ts` `buildAppSwap`
// (main at d8a66bba) on this Mac with its test seams: a stand-in balance reader and a
// stand-in dry run, live Base quotes over RPC, the TEST database, the throwaway address
// below. Nothing was funded, signed or sent. BTC was $46,685.58 on the site's quotes route
// (`GET /api/quotes?symbols=BTC`) at that minute.
//
// The site truncates the figures it writes for people to six places ("0.000535" of a token
// with eight), so `buyExpected` here is up to a millionth of a bitcoin under what the pool
// quoted. The calldata's own minimum is exact.
enum BitcoinFixtures {
    static let wallet = TradeFixtures.wallet
    /// The app's own BTC price at the minute these were built.
    static let btc: Decimal = 46685.58

    struct Pair: Sendable, CustomTestStringConvertible {
        let sell: String
        let buy: String
        let amount: String
        let json: String
        var testDescription: String { "\(sell) to \(buy)" }

        var build: SwapBuild { get throws { try TradeFixtures.build(json) } }
        /// Five minutes before this build's own deadline.
        var now: Date { get throws { Date(timeIntervalSince1970: TimeInterval(try build.steps.last!.validUntil! - 300)) } }
        var intent: TradeIntent {
            get throws {
                TradeIntent(sell: sell, buy: buy, amountHuman: amount, from: BitcoinFixtures.wallet, shownMinimum: nil,
                            referencePrice: BitcoinFixtures.btc, referenceAt: try now, referenceMarket: "BTC")
            }
        }
    }

    /// 25 USDC for CBBTC.
    static let buy = Pair(sell: "USDC", buy: "CBBTC", amount: "25", json: #"""
{
 "summary": "Swap 25 USDC \u2192 ~0.000535 CBBTC via Uniswap v3 on Base (5bps pool), min received 0.000531 (50bps slippage, incl. 0.2% Pantessa fee on the output)",
 "quote": {
  "sell": {
   "symbol": "USDC",
   "amount": "25",
   "usd": 25
  },
  "buyExpected": {
   "symbol": "CBBTC",
   "amount": "0.000535"
  },
  "buyMin": {
   "symbol": "CBBTC",
   "amount": "0.000531"
  },
  "slippageBps": 50
 },
 "fee": {
  "bps": 20,
  "usd": 0.05
 },
 "steps": [
  {
   "kind": "approve",
   "label": "approve",
   "title": "Approve USDC to Uniswap's SwapRouter02",
   "tx": {
    "to": "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913",
    "data": "0x095ea7b30000000000000000000000002626664c2603336e57b271c5c0b26f421741e48100000000000000000000000000000000000000000000000000000000017d7840",
    "value": "0",
    "chainId": 8453
   }
  },
  {
   "kind": "swap",
   "label": "swap",
   "title": "Swap 25 USDC \u2192 CBBTC",
   "tx": {
    "to": "0x2626664c2603336e57b271c5c0b26f421741e481",
    "data": "0x5ae401dc000000000000000000000000000000000000000000000000000000006b1824d7000000000000000000000000000000000000000000000000000000000000004000000000000000000000000000000000000000000000000000000000000000020000000000000000000000000000000000000000000000000000000000000040000000000000000000000000000000000000000000000000000000000000016000000000000000000000000000000000000000000000000000000000000000e404e45aaf000000000000000000000000833589fcd6edb6e08f4c7c32d4f71b54bda02913000000000000000000000000cbb7c0000ab88b473b1f5afd9ef808440eed33bf00000000000000000000000000000000000000000000000000000000000001f4000000000000000000000000000000000000000000000000000000000000000200000000000000000000000000000000000000000000000000000000017d7840000000000000000000000000000000000000000000000000000000000000d00700000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000a4e0e189a0000000000000000000000000cbb7c0000ab88b473b1f5afd9ef808440eed33bf000000000000000000000000000000000000000000000000000000000000d0070000000000000000000000007eca937acc3e65a7f12bf50dba2015e551ab261c00000000000000000000000000000000000000000000000000000000000000140000000000000000000000009cc0b7a0ddb091e17647d689206e730131e9892a00000000000000000000000000000000000000000000000000000000",
    "value": "0",
    "chainId": 8453
   },
   "validUntil": 1796744407
  }
 ],
 "refresh": {
  "kind": "uniswap-swap",
  "stepIndex": 1,
  "params": {
   "sellToken": "USDC",
   "buyToken": "CBBTC",
   "amountHuman": "25",
   "chainId": "8453",
   "feeBps": "20"
  }
 },
 "expect": {
  "chainId": 8453,
  "router": "0x2626664c2603336e57b271c5c0b26f421741e481",
  "sellTokenAddress": "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913",
  "buyTokenAddress": "0xcbb7c0000ab88b473b1f5afd9ef808440eed33bf",
  "sellIsNative": false,
  "buyIsNative": false,
  "spender": "0x2626664c2603336e57b271c5c0b26f421741e481",
  "treasury": "0x9cc0b7a0ddb091e17647d689206e730131e9892a"
 },
 "guardrails": [
  {
   "id": "recipient",
   "level": "block",
   "ok": true,
   "note": "Proceeds return to your wallet."
  },
  {
   "id": "validity",
   "level": "block",
   "ok": true,
   "note": "Valid for 10 min."
  },
  {
   "id": "allowance",
   "level": "warn",
   "ok": false,
   "note": "Approve USDC to Uniswap's SwapRouter02 first \u2014 the approve transaction is attached."
  },
  {
   "id": "calldata",
   "level": "block",
   "ok": true,
   "note": "Calldata verified: SwapRouter02 0x262666\u2026, exactly 25 USDC in, CBBTC out to the payer minus the treasury split."
  },
  {
   "id": "fee",
   "level": "warn",
   "ok": true,
   "note": "Pantessa fee: 0.2% of the output, split by the router's own sweepTokenWithFee to the Pantessa treasury \u2014 visible in the multicall, minimum received shown post-fee."
  },
  {
   "id": "policy",
   "level": "warn",
   "ok": true,
   "note": "No spend policy on this wallet \u2014 not gated."
  }
 ],
 "venue": "uniswap-v3"
}
"""#)

    /// 0.00027 CBBTC for USDC.
    static let sell = Pair(sell: "CBBTC", buy: "USDC", amount: "0.00027", json: #"""
{
 "summary": "Swap 0.00027 CBBTC \u2192 ~12.598374 USDC via Uniswap v3 on Base (5bps pool), min received 12.510312 (50bps slippage, incl. 0.2% Pantessa fee on the output)",
 "quote": {
  "sell": {
   "symbol": "CBBTC",
   "amount": "0.00027",
   "usd": 12.6
  },
  "buyExpected": {
   "symbol": "USDC",
   "amount": "12.598374"
  },
  "buyMin": {
   "symbol": "USDC",
   "amount": "12.510312"
  },
  "slippageBps": 50
 },
 "fee": {
  "bps": 20,
  "usd": 0.0252
 },
 "steps": [
  {
   "kind": "approve",
   "label": "approve",
   "title": "Approve CBBTC to Uniswap's SwapRouter02",
   "tx": {
    "to": "0xcbb7c0000ab88b473b1f5afd9ef808440eed33bf",
    "data": "0x095ea7b30000000000000000000000002626664c2603336e57b271c5c0b26f421741e4810000000000000000000000000000000000000000000000000000000000006978",
    "value": "0",
    "chainId": 8453
   }
  },
  {
   "kind": "swap",
   "label": "swap",
   "title": "Swap 0.00027 CBBTC \u2192 USDC",
   "tx": {
    "to": "0x2626664c2603336e57b271c5c0b26f421741e481",
    "data": "0x5ae401dc000000000000000000000000000000000000000000000000000000006b1824d8000000000000000000000000000000000000000000000000000000000000004000000000000000000000000000000000000000000000000000000000000000020000000000000000000000000000000000000000000000000000000000000040000000000000000000000000000000000000000000000000000000000000016000000000000000000000000000000000000000000000000000000000000000e404e45aaf000000000000000000000000cbb7c0000ab88b473b1f5afd9ef808440eed33bf000000000000000000000000833589fcd6edb6e08f4c7c32d4f71b54bda0291300000000000000000000000000000000000000000000000000000000000001f4000000000000000000000000000000000000000000000000000000000000000200000000000000000000000000000000000000000000000000000000000069780000000000000000000000000000000000000000000000000000000000bf465600000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000a4e0e189a0000000000000000000000000833589fcd6edb6e08f4c7c32d4f71b54bda029130000000000000000000000000000000000000000000000000000000000bf46560000000000000000000000007eca937acc3e65a7f12bf50dba2015e551ab261c00000000000000000000000000000000000000000000000000000000000000140000000000000000000000009cc0b7a0ddb091e17647d689206e730131e9892a00000000000000000000000000000000000000000000000000000000",
    "value": "0",
    "chainId": 8453
   },
   "validUntil": 1796744408
  }
 ],
 "refresh": {
  "kind": "uniswap-swap",
  "stepIndex": 1,
  "params": {
   "sellToken": "CBBTC",
   "buyToken": "USDC",
   "amountHuman": "0.00027",
   "chainId": "8453",
   "feeBps": "20"
  }
 },
 "expect": {
  "chainId": 8453,
  "router": "0x2626664c2603336e57b271c5c0b26f421741e481",
  "sellTokenAddress": "0xcbb7c0000ab88b473b1f5afd9ef808440eed33bf",
  "buyTokenAddress": "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913",
  "sellIsNative": false,
  "buyIsNative": false,
  "spender": "0x2626664c2603336e57b271c5c0b26f421741e481",
  "treasury": "0x9cc0b7a0ddb091e17647d689206e730131e9892a"
 },
 "guardrails": [
  {
   "id": "recipient",
   "level": "block",
   "ok": true,
   "note": "Proceeds return to your wallet."
  },
  {
   "id": "validity",
   "level": "block",
   "ok": true,
   "note": "Valid for 10 min."
  },
  {
   "id": "allowance",
   "level": "warn",
   "ok": false,
   "note": "Approve CBBTC to Uniswap's SwapRouter02 first \u2014 the approve transaction is attached."
  },
  {
   "id": "calldata",
   "level": "block",
   "ok": true,
   "note": "Calldata verified: SwapRouter02 0x262666\u2026, exactly 0.00027 CBBTC in, USDC out to the payer minus the treasury split."
  },
  {
   "id": "fee",
   "level": "warn",
   "ok": true,
   "note": "Pantessa fee: 0.2% of the output, split by the router's own sweepTokenWithFee to the Pantessa treasury \u2014 visible in the multicall, minimum received shown post-fee."
  },
  {
   "id": "policy",
   "level": "warn",
   "ok": true,
   "note": "No spend policy on this wallet \u2014 not gated."
  }
 ],
 "venue": "uniswap-v3"
}
"""#)

    /// 1 USDC for cbBTC, built a few minutes later, when BTC was $46,578.99. The pool quoted
    /// about 0.00002146 cbBTC; the site wrote "0.000021" (six places), 2.1% under. The
    /// calldata's minimum before the fee is 2135 atoms, exact.
    static let smallBtc: Decimal = 46578.99
    static let small = Pair(sell: "USDC", buy: "CBBTC", amount: "1", json: #"""
{
 "summary": "Swap 1 USDC \u2192 ~0.000021 CBBTC via Uniswap v3 on Base (5bps pool), min received 0.000021 (50bps slippage, incl. 0.2% Pantessa fee on the output)",
 "quote": {
  "sell": {
   "symbol": "USDC",
   "amount": "1",
   "usd": 1
  },
  "buyExpected": {
   "symbol": "CBBTC",
   "amount": "0.000021"
  },
  "buyMin": {
   "symbol": "CBBTC",
   "amount": "0.000021"
  },
  "slippageBps": 50
 },
 "fee": {
  "bps": 20,
  "usd": 0.002
 },
 "steps": [
  {
   "kind": "approve",
   "label": "approve",
   "title": "Approve USDC to Uniswap's SwapRouter02",
   "tx": {
    "to": "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913",
    "data": "0x095ea7b30000000000000000000000002626664c2603336e57b271c5c0b26f421741e48100000000000000000000000000000000000000000000000000000000000f4240",
    "value": "0",
    "chainId": 8453
   }
  },
  {
   "kind": "swap",
   "label": "swap",
   "title": "Swap 1 USDC \u2192 CBBTC",
   "tx": {
    "to": "0x2626664c2603336e57b271c5c0b26f421741e481",
    "data": "0x5ae401dc000000000000000000000000000000000000000000000000000000006b1827ce000000000000000000000000000000000000000000000000000000000000004000000000000000000000000000000000000000000000000000000000000000020000000000000000000000000000000000000000000000000000000000000040000000000000000000000000000000000000000000000000000000000000016000000000000000000000000000000000000000000000000000000000000000e404e45aaf000000000000000000000000833589fcd6edb6e08f4c7c32d4f71b54bda02913000000000000000000000000cbb7c0000ab88b473b1f5afd9ef808440eed33bf00000000000000000000000000000000000000000000000000000000000001f4000000000000000000000000000000000000000000000000000000000000000200000000000000000000000000000000000000000000000000000000000f4240000000000000000000000000000000000000000000000000000000000000085700000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000a4e0e189a0000000000000000000000000cbb7c0000ab88b473b1f5afd9ef808440eed33bf00000000000000000000000000000000000000000000000000000000000008570000000000000000000000007eca937acc3e65a7f12bf50dba2015e551ab261c00000000000000000000000000000000000000000000000000000000000000140000000000000000000000009cc0b7a0ddb091e17647d689206e730131e9892a00000000000000000000000000000000000000000000000000000000",
    "value": "0",
    "chainId": 8453
   },
   "validUntil": 1796745166
  }
 ],
 "refresh": {
  "kind": "uniswap-swap",
  "stepIndex": 1,
  "params": {
   "sellToken": "USDC",
   "buyToken": "CBBTC",
   "amountHuman": "1",
   "chainId": "8453",
   "feeBps": "20"
  }
 },
 "expect": {
  "chainId": 8453,
  "router": "0x2626664c2603336e57b271c5c0b26f421741e481",
  "sellTokenAddress": "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913",
  "buyTokenAddress": "0xcbb7c0000ab88b473b1f5afd9ef808440eed33bf",
  "sellIsNative": false,
  "buyIsNative": false,
  "spender": "0x2626664c2603336e57b271c5c0b26f421741e481",
  "treasury": "0x9cc0b7a0ddb091e17647d689206e730131e9892a"
 },
 "guardrails": [
  {
   "id": "recipient",
   "level": "block",
   "ok": true,
   "note": "Proceeds return to your wallet."
  },
  {
   "id": "validity",
   "level": "block",
   "ok": true,
   "note": "Valid for 10 min."
  },
  {
   "id": "allowance",
   "level": "warn",
   "ok": false,
   "note": "Approve USDC to Uniswap's SwapRouter02 first \u2014 the approve transaction is attached."
  },
  {
   "id": "calldata",
   "level": "block",
   "ok": true,
   "note": "Calldata verified: SwapRouter02 0x262666\u2026, exactly 1 USDC in, CBBTC out to the payer minus the treasury split."
  },
  {
   "id": "fee",
   "level": "warn",
   "ok": true,
   "note": "Pantessa fee: 0.2% of the output, split by the router's own sweepTokenWithFee to the Pantessa treasury \u2014 visible in the multicall, minimum received shown post-fee."
  },
  {
   "id": "policy",
   "level": "warn",
   "ok": true,
   "note": "No spend policy on this wallet \u2014 not gated."
  }
 ],
 "venue": "uniswap-v3"
}
"""#)

    static let all = [buy, sell]
}
