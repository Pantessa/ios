import Foundation
import Testing
@testable import Pantessa

// Apps slice 2 (2026-12-08): REAL answers of the site's own builder for the pairs the app
// now swaps. Made on 2026-12-08 by calling website `lib/app-swap.ts` `buildAppSwap` (main
// at f5e28009) on this Mac with its test seams: a stand-in balance reader and a stand-in
// dry run, live Base quotes over RPC, the TEST database, the throwaway address below.
// Nothing was funded, signed or sent. ETH was about $1,447.80 on the site's quotes route.
enum PairFixtures {
    static let wallet = TradeFixtures.wallet
    /// The app's own ETH price at the minute these were built (`GET /api/quotes?symbols=ETH`).
    static let eth: Decimal = 1447.8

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
                TradeIntent(sell: sell, buy: buy, amountHuman: amount, from: PairFixtures.wallet, shownMinimum: nil,
                            referencePrice: PairFixtures.eth, referenceAt: try now)
            }
        }
    }

    static let all: [Pair] = [
        Pair(sell: "DAI", buy: "USDC", amount: "5", json: #"""
{
 "summary": "Swap 5 DAI \u2192 ~4.993831 USDC via Uniswap v3 on Base (1bps pool), min received 4.958924 (50bps slippage, incl. 0.2% Pantessa fee on the output)",
 "quote": {
  "sell": {
   "symbol": "DAI",
   "amount": "5",
   "usd": 5
  },
  "buyExpected": {
   "symbol": "USDC",
   "amount": "4.993831"
  },
  "buyMin": {
   "symbol": "USDC",
   "amount": "4.958924"
  },
  "slippageBps": 50
 },
 "fee": {
  "bps": 20,
  "usd": 0.01
 },
 "steps": [
  {
   "kind": "approve",
   "label": "approve",
   "title": "Approve DAI to Uniswap's SwapRouter02",
   "tx": {
    "to": "0x50c5725949a6f0c72e6c4a641f24049a917db0cb",
    "data": "0x095ea7b30000000000000000000000002626664c2603336e57b271c5c0b26f421741e4810000000000000000000000000000000000000000000000004563918244f40000",
    "value": "0",
    "chainId": 8453
   }
  },
  {
   "kind": "swap",
   "label": "swap",
   "title": "Swap 5 DAI \u2192 USDC",
   "tx": {
    "to": "0x2626664c2603336e57b271c5c0b26f421741e481",
    "data": "0x5ae401dc000000000000000000000000000000000000000000000000000000006b1803f2000000000000000000000000000000000000000000000000000000000000004000000000000000000000000000000000000000000000000000000000000000020000000000000000000000000000000000000000000000000000000000000040000000000000000000000000000000000000000000000000000000000000016000000000000000000000000000000000000000000000000000000000000000e404e45aaf00000000000000000000000050c5725949a6f0c72e6c4a641f24049a917db0cb000000000000000000000000833589fcd6edb6e08f4c7c32d4f71b54bda02913000000000000000000000000000000000000000000000000000000000000006400000000000000000000000000000000000000000000000000000000000000020000000000000000000000000000000000000000000000004563918244f4000000000000000000000000000000000000000000000000000000000000004bd19d00000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000a4e0e189a0000000000000000000000000833589fcd6edb6e08f4c7c32d4f71b54bda0291300000000000000000000000000000000000000000000000000000000004bd19d0000000000000000000000007eca937acc3e65a7f12bf50dba2015e551ab261c00000000000000000000000000000000000000000000000000000000000000140000000000000000000000009cc0b7a0ddb091e17647d689206e730131e9892a00000000000000000000000000000000000000000000000000000000",
    "value": "0",
    "chainId": 8453
   },
   "validUntil": 1796735986
  }
 ],
 "refresh": {
  "kind": "uniswap-swap",
  "stepIndex": 1,
  "params": {
   "sellToken": "DAI",
   "buyToken": "USDC",
   "amountHuman": "5",
   "chainId": "8453",
   "feeBps": "20"
  }
 },
 "expect": {
  "chainId": 8453,
  "router": "0x2626664c2603336e57b271c5c0b26f421741e481",
  "sellTokenAddress": "0x50c5725949a6f0c72e6c4a641f24049a917db0cb",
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
   "note": "Approve DAI to Uniswap's SwapRouter02 first \u2014 the approve transaction is attached."
  },
  {
   "id": "calldata",
   "level": "block",
   "ok": true,
   "note": "Calldata verified: SwapRouter02 0x262666\u2026, exactly 5 DAI in, USDC out to the payer minus the treasury split."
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
"""#),
        Pair(sell: "USDC", buy: "DAI", amount: "5", json: #"""
{
 "summary": "Swap 5 USDC \u2192 ~5.005173 DAI via Uniswap v3 on Base (1bps pool), min received 4.970187 (50bps slippage, incl. 0.2% Pantessa fee on the output)",
 "quote": {
  "sell": {
   "symbol": "USDC",
   "amount": "5",
   "usd": 5
  },
  "buyExpected": {
   "symbol": "DAI",
   "amount": "5.005173"
  },
  "buyMin": {
   "symbol": "DAI",
   "amount": "4.970187"
  },
  "slippageBps": 50
 },
 "fee": {
  "bps": 20,
  "usd": 0.01
 },
 "steps": [
  {
   "kind": "approve",
   "label": "approve",
   "title": "Approve USDC to Uniswap's SwapRouter02",
   "tx": {
    "to": "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913",
    "data": "0x095ea7b30000000000000000000000002626664c2603336e57b271c5c0b26f421741e48100000000000000000000000000000000000000000000000000000000004c4b40",
    "value": "0",
    "chainId": 8453
   }
  },
  {
   "kind": "swap",
   "label": "swap",
   "title": "Swap 5 USDC \u2192 DAI",
   "tx": {
    "to": "0x2626664c2603336e57b271c5c0b26f421741e481",
    "data": "0x5ae401dc000000000000000000000000000000000000000000000000000000006b1803f3000000000000000000000000000000000000000000000000000000000000004000000000000000000000000000000000000000000000000000000000000000020000000000000000000000000000000000000000000000000000000000000040000000000000000000000000000000000000000000000000000000000000016000000000000000000000000000000000000000000000000000000000000000e404e45aaf000000000000000000000000833589fcd6edb6e08f4c7c32d4f71b54bda0291300000000000000000000000050c5725949a6f0c72e6c4a641f24049a917db0cb0000000000000000000000000000000000000000000000000000000000000064000000000000000000000000000000000000000000000000000000000000000200000000000000000000000000000000000000000000000000000000004c4b40000000000000000000000000000000000000000000000000451d09b1c8a3b94a00000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000a4e0e189a000000000000000000000000050c5725949a6f0c72e6c4a641f24049a917db0cb000000000000000000000000000000000000000000000000451d09b1c8a3b94a0000000000000000000000007eca937acc3e65a7f12bf50dba2015e551ab261c00000000000000000000000000000000000000000000000000000000000000140000000000000000000000009cc0b7a0ddb091e17647d689206e730131e9892a00000000000000000000000000000000000000000000000000000000",
    "value": "0",
    "chainId": 8453
   },
   "validUntil": 1796735987
  }
 ],
 "refresh": {
  "kind": "uniswap-swap",
  "stepIndex": 1,
  "params": {
   "sellToken": "USDC",
   "buyToken": "DAI",
   "amountHuman": "5",
   "chainId": "8453",
   "feeBps": "20"
  }
 },
 "expect": {
  "chainId": 8453,
  "router": "0x2626664c2603336e57b271c5c0b26f421741e481",
  "sellTokenAddress": "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913",
  "buyTokenAddress": "0x50c5725949a6f0c72e6c4a641f24049a917db0cb",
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
   "note": "Calldata verified: SwapRouter02 0x262666\u2026, exactly 5 USDC in, DAI out to the payer minus the treasury split."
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
"""#),
        Pair(sell: "WETH", buy: "USDC", amount: "0.002", json: #"""
{
 "summary": "Swap 0.002 WETH \u2192 ~2.897298 USDC via Uniswap v3 on Base (1bps pool), min received 2.877046 (50bps slippage, incl. 0.2% Pantessa fee on the output)",
 "quote": {
  "sell": {
   "symbol": "WETH",
   "amount": "0.002",
   "usd": 2.9
  },
  "buyExpected": {
   "symbol": "USDC",
   "amount": "2.897298"
  },
  "buyMin": {
   "symbol": "USDC",
   "amount": "2.877046"
  },
  "slippageBps": 50
 },
 "fee": {
  "bps": 20,
  "usd": 0.0058
 },
 "steps": [
  {
   "kind": "approve",
   "label": "approve",
   "title": "Approve WETH to Uniswap's SwapRouter02",
   "tx": {
    "to": "0x4200000000000000000000000000000000000006",
    "data": "0x095ea7b30000000000000000000000002626664c2603336e57b271c5c0b26f421741e48100000000000000000000000000000000000000000000000000071afd498d0000",
    "value": "0",
    "chainId": 8453
   }
  },
  {
   "kind": "swap",
   "label": "swap",
   "title": "Swap 0.002 WETH \u2192 USDC",
   "tx": {
    "to": "0x2626664c2603336e57b271c5c0b26f421741e481",
    "data": "0x5ae401dc000000000000000000000000000000000000000000000000000000006b1803f3000000000000000000000000000000000000000000000000000000000000004000000000000000000000000000000000000000000000000000000000000000020000000000000000000000000000000000000000000000000000000000000040000000000000000000000000000000000000000000000000000000000000016000000000000000000000000000000000000000000000000000000000000000e404e45aaf0000000000000000000000004200000000000000000000000000000000000006000000000000000000000000833589fcd6edb6e08f4c7c32d4f71b54bda029130000000000000000000000000000000000000000000000000000000000000064000000000000000000000000000000000000000000000000000000000000000200000000000000000000000000000000000000000000000000071afd498d000000000000000000000000000000000000000000000000000000000000002bfcfb00000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000a4e0e189a0000000000000000000000000833589fcd6edb6e08f4c7c32d4f71b54bda0291300000000000000000000000000000000000000000000000000000000002bfcfb0000000000000000000000007eca937acc3e65a7f12bf50dba2015e551ab261c00000000000000000000000000000000000000000000000000000000000000140000000000000000000000009cc0b7a0ddb091e17647d689206e730131e9892a00000000000000000000000000000000000000000000000000000000",
    "value": "0",
    "chainId": 8453
   },
   "validUntil": 1796735987
  }
 ],
 "refresh": {
  "kind": "uniswap-swap",
  "stepIndex": 1,
  "params": {
   "sellToken": "WETH",
   "buyToken": "USDC",
   "amountHuman": "0.002",
   "chainId": "8453",
   "feeBps": "20"
  }
 },
 "expect": {
  "chainId": 8453,
  "router": "0x2626664c2603336e57b271c5c0b26f421741e481",
  "sellTokenAddress": "0x4200000000000000000000000000000000000006",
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
   "note": "Approve WETH to Uniswap's SwapRouter02 first \u2014 the approve transaction is attached."
  },
  {
   "id": "calldata",
   "level": "block",
   "ok": true,
   "note": "Calldata verified: SwapRouter02 0x262666\u2026, exactly 0.002 WETH in, USDC out to the payer minus the treasury split."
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
"""#),
        Pair(sell: "USDC", buy: "WETH", amount: "5", json: #"""
{
 "summary": "Swap 5 USDC \u2192 ~0.00345 WETH via Uniswap v3 on Base (1bps pool), min received 0.003426 (50bps slippage, incl. 0.2% Pantessa fee on the output)",
 "quote": {
  "sell": {
   "symbol": "USDC",
   "amount": "5",
   "usd": 5
  },
  "buyExpected": {
   "symbol": "WETH",
   "amount": "0.00345"
  },
  "buyMin": {
   "symbol": "WETH",
   "amount": "0.003426"
  },
  "slippageBps": 50
 },
 "fee": {
  "bps": 20,
  "usd": 0.01
 },
 "steps": [
  {
   "kind": "approve",
   "label": "approve",
   "title": "Approve USDC to Uniswap's SwapRouter02",
   "tx": {
    "to": "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913",
    "data": "0x095ea7b30000000000000000000000002626664c2603336e57b271c5c0b26f421741e48100000000000000000000000000000000000000000000000000000000004c4b40",
    "value": "0",
    "chainId": 8453
   }
  },
  {
   "kind": "swap",
   "label": "swap",
   "title": "Swap 5 USDC \u2192 WETH",
   "tx": {
    "to": "0x2626664c2603336e57b271c5c0b26f421741e481",
    "data": "0x5ae401dc000000000000000000000000000000000000000000000000000000006b1803f3000000000000000000000000000000000000000000000000000000000000004000000000000000000000000000000000000000000000000000000000000000020000000000000000000000000000000000000000000000000000000000000040000000000000000000000000000000000000000000000000000000000000016000000000000000000000000000000000000000000000000000000000000000e404e45aaf000000000000000000000000833589fcd6edb6e08f4c7c32d4f71b54bda0291300000000000000000000000042000000000000000000000000000000000000060000000000000000000000000000000000000000000000000000000000000064000000000000000000000000000000000000000000000000000000000000000200000000000000000000000000000000000000000000000000000000004c4b40000000000000000000000000000000000000000000000000000c329beff76c0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000a4e0e189a00000000000000000000000004200000000000000000000000000000000000006000000000000000000000000000000000000000000000000000c329beff76c000000000000000000000000007eca937acc3e65a7f12bf50dba2015e551ab261c00000000000000000000000000000000000000000000000000000000000000140000000000000000000000009cc0b7a0ddb091e17647d689206e730131e9892a00000000000000000000000000000000000000000000000000000000",
    "value": "0",
    "chainId": 8453
   },
   "validUntil": 1796735987
  }
 ],
 "refresh": {
  "kind": "uniswap-swap",
  "stepIndex": 1,
  "params": {
   "sellToken": "USDC",
   "buyToken": "WETH",
   "amountHuman": "5",
   "chainId": "8453",
   "feeBps": "20"
  }
 },
 "expect": {
  "chainId": 8453,
  "router": "0x2626664c2603336e57b271c5c0b26f421741e481",
  "sellTokenAddress": "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913",
  "buyTokenAddress": "0x4200000000000000000000000000000000000006",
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
   "note": "Calldata verified: SwapRouter02 0x262666\u2026, exactly 5 USDC in, WETH out to the payer minus the treasury split."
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
"""#),
        Pair(sell: "ETH", buy: "DAI", amount: "0.002", json: #"""
{
 "summary": "Swap 0.002 ETH \u2192 ~2.849341 DAI via Uniswap v3 on Base (5bps pool), min received 2.829424 (50bps slippage, incl. 0.2% Pantessa fee on the output)",
 "quote": {
  "sell": {
   "symbol": "ETH",
   "amount": "0.002",
   "usd": 2.85
  },
  "buyExpected": {
   "symbol": "DAI",
   "amount": "2.849341"
  },
  "buyMin": {
   "symbol": "DAI",
   "amount": "2.829424"
  },
  "slippageBps": 50
 },
 "fee": {
  "bps": 20,
  "usd": 0.0057
 },
 "steps": [
  {
   "kind": "swap",
   "label": "swap",
   "title": "Swap 0.002 ETH \u2192 DAI",
   "tx": {
    "to": "0x2626664c2603336e57b271c5c0b26f421741e481",
    "data": "0x5ae401dc000000000000000000000000000000000000000000000000000000006b1803f3000000000000000000000000000000000000000000000000000000000000004000000000000000000000000000000000000000000000000000000000000000020000000000000000000000000000000000000000000000000000000000000040000000000000000000000000000000000000000000000000000000000000016000000000000000000000000000000000000000000000000000000000000000e404e45aaf000000000000000000000000420000000000000000000000000000000000000600000000000000000000000050c5725949a6f0c72e6c4a641f24049a917db0cb00000000000000000000000000000000000000000000000000000000000001f4000000000000000000000000000000000000000000000000000000000000000200000000000000000000000000000000000000000000000000071afd498d0000000000000000000000000000000000000000000000000000275847d78a1729a600000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000a4e0e189a000000000000000000000000050c5725949a6f0c72e6c4a641f24049a917db0cb000000000000000000000000000000000000000000000000275847d78a1729a60000000000000000000000007eca937acc3e65a7f12bf50dba2015e551ab261c00000000000000000000000000000000000000000000000000000000000000140000000000000000000000009cc0b7a0ddb091e17647d689206e730131e9892a00000000000000000000000000000000000000000000000000000000",
    "value": "2000000000000000",
    "chainId": 8453
   },
   "validUntil": 1796735987
  }
 ],
 "refresh": {
  "kind": "uniswap-swap",
  "stepIndex": 0,
  "params": {
   "sellToken": "ETH",
   "buyToken": "DAI",
   "amountHuman": "0.002",
   "chainId": "8453",
   "feeBps": "20"
  }
 },
 "expect": {
  "chainId": 8453,
  "router": "0x2626664c2603336e57b271c5c0b26f421741e481",
  "sellTokenAddress": "0x4200000000000000000000000000000000000006",
  "buyTokenAddress": "0x50c5725949a6f0c72e6c4a641f24049a917db0cb",
  "sellIsNative": true,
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
   "ok": true,
   "note": "No approval needed (native ETH in)."
  },
  {
   "id": "calldata",
   "level": "block",
   "ok": true,
   "note": "Calldata verified: SwapRouter02 0x262666\u2026, exactly 0.002 ETH in, DAI out to the payer minus the treasury split."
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
"""#),
        Pair(sell: "USDBC", buy: "USDC", amount: "5", json: #"""
{
 "summary": "Swap 5 USDBC \u2192 ~4.998547 USDC via Uniswap v3 on Base (1bps pool), min received 4.963607 (50bps slippage, incl. 0.2% Pantessa fee on the output)",
 "quote": {
  "sell": {
   "symbol": "USDBC",
   "amount": "5",
   "usd": 5
  },
  "buyExpected": {
   "symbol": "USDC",
   "amount": "4.998547"
  },
  "buyMin": {
   "symbol": "USDC",
   "amount": "4.963607"
  },
  "slippageBps": 50
 },
 "fee": {
  "bps": 20,
  "usd": 0.01
 },
 "steps": [
  {
   "kind": "approve",
   "label": "approve",
   "title": "Approve USDBC to Uniswap's SwapRouter02",
   "tx": {
    "to": "0xd9aaec86b65d86f6a7b5b1b0c42ffa531710b6ca",
    "data": "0x095ea7b30000000000000000000000002626664c2603336e57b271c5c0b26f421741e48100000000000000000000000000000000000000000000000000000000004c4b40",
    "value": "0",
    "chainId": 8453
   }
  },
  {
   "kind": "swap",
   "label": "swap",
   "title": "Swap 5 USDBC \u2192 USDC",
   "tx": {
    "to": "0x2626664c2603336e57b271c5c0b26f421741e481",
    "data": "0x5ae401dc000000000000000000000000000000000000000000000000000000006b1803f3000000000000000000000000000000000000000000000000000000000000004000000000000000000000000000000000000000000000000000000000000000020000000000000000000000000000000000000000000000000000000000000040000000000000000000000000000000000000000000000000000000000000016000000000000000000000000000000000000000000000000000000000000000e404e45aaf000000000000000000000000d9aaec86b65d86f6a7b5b1b0c42ffa531710b6ca000000000000000000000000833589fcd6edb6e08f4c7c32d4f71b54bda029130000000000000000000000000000000000000000000000000000000000000064000000000000000000000000000000000000000000000000000000000000000200000000000000000000000000000000000000000000000000000000004c4b4000000000000000000000000000000000000000000000000000000000004be3f200000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000a4e0e189a0000000000000000000000000833589fcd6edb6e08f4c7c32d4f71b54bda0291300000000000000000000000000000000000000000000000000000000004be3f20000000000000000000000007eca937acc3e65a7f12bf50dba2015e551ab261c00000000000000000000000000000000000000000000000000000000000000140000000000000000000000009cc0b7a0ddb091e17647d689206e730131e9892a00000000000000000000000000000000000000000000000000000000",
    "value": "0",
    "chainId": 8453
   },
   "validUntil": 1796735987
  }
 ],
 "refresh": {
  "kind": "uniswap-swap",
  "stepIndex": 1,
  "params": {
   "sellToken": "USDBC",
   "buyToken": "USDC",
   "amountHuman": "5",
   "chainId": "8453",
   "feeBps": "20"
  }
 },
 "expect": {
  "chainId": 8453,
  "router": "0x2626664c2603336e57b271c5c0b26f421741e481",
  "sellTokenAddress": "0xd9aaec86b65d86f6a7b5b1b0c42ffa531710b6ca",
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
   "note": "Approve USDBC to Uniswap's SwapRouter02 first \u2014 the approve transaction is attached."
  },
  {
   "id": "calldata",
   "level": "block",
   "ok": true,
   "note": "Calldata verified: SwapRouter02 0x262666\u2026, exactly 5 USDBC in, USDC out to the payer minus the treasury split."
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
"""#),
        Pair(sell: "USDC", buy: "USDBC", amount: "5", json: #"""
{
 "summary": "Swap 5 USDC \u2192 ~5.00045 USDBC via Uniswap v3 on Base (1bps pool), min received 4.965497 (50bps slippage, incl. 0.2% Pantessa fee on the output)",
 "quote": {
  "sell": {
   "symbol": "USDC",
   "amount": "5",
   "usd": 5
  },
  "buyExpected": {
   "symbol": "USDBC",
   "amount": "5.00045"
  },
  "buyMin": {
   "symbol": "USDBC",
   "amount": "4.965497"
  },
  "slippageBps": 50
 },
 "fee": {
  "bps": 20,
  "usd": 0.01
 },
 "steps": [
  {
   "kind": "approve",
   "label": "approve",
   "title": "Approve USDC to Uniswap's SwapRouter02",
   "tx": {
    "to": "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913",
    "data": "0x095ea7b30000000000000000000000002626664c2603336e57b271c5c0b26f421741e48100000000000000000000000000000000000000000000000000000000004c4b40",
    "value": "0",
    "chainId": 8453
   }
  },
  {
   "kind": "swap",
   "label": "swap",
   "title": "Swap 5 USDC \u2192 USDBC",
   "tx": {
    "to": "0x2626664c2603336e57b271c5c0b26f421741e481",
    "data": "0x5ae401dc000000000000000000000000000000000000000000000000000000006b1803f4000000000000000000000000000000000000000000000000000000000000004000000000000000000000000000000000000000000000000000000000000000020000000000000000000000000000000000000000000000000000000000000040000000000000000000000000000000000000000000000000000000000000016000000000000000000000000000000000000000000000000000000000000000e404e45aaf000000000000000000000000833589fcd6edb6e08f4c7c32d4f71b54bda02913000000000000000000000000d9aaec86b65d86f6a7b5b1b0c42ffa531710b6ca0000000000000000000000000000000000000000000000000000000000000064000000000000000000000000000000000000000000000000000000000000000200000000000000000000000000000000000000000000000000000000004c4b4000000000000000000000000000000000000000000000000000000000004beb5700000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000a4e0e189a0000000000000000000000000d9aaec86b65d86f6a7b5b1b0c42ffa531710b6ca00000000000000000000000000000000000000000000000000000000004beb570000000000000000000000007eca937acc3e65a7f12bf50dba2015e551ab261c00000000000000000000000000000000000000000000000000000000000000140000000000000000000000009cc0b7a0ddb091e17647d689206e730131e9892a00000000000000000000000000000000000000000000000000000000",
    "value": "0",
    "chainId": 8453
   },
   "validUntil": 1796735988
  }
 ],
 "refresh": {
  "kind": "uniswap-swap",
  "stepIndex": 1,
  "params": {
   "sellToken": "USDC",
   "buyToken": "USDBC",
   "amountHuman": "5",
   "chainId": "8453",
   "feeBps": "20"
  }
 },
 "expect": {
  "chainId": 8453,
  "router": "0x2626664c2603336e57b271c5c0b26f421741e481",
  "sellTokenAddress": "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913",
  "buyTokenAddress": "0xd9aaec86b65d86f6a7b5b1b0c42ffa531710b6ca",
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
   "note": "Calldata verified: SwapRouter02 0x262666\u2026, exactly 5 USDC in, USDBC out to the payer minus the treasury split."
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
"""#),
        Pair(sell: "DAI", buy: "ETH", amount: "5", json: #"""
{
 "summary": "Swap 5 DAI \u2192 ~0.003344 ETH via Uniswap v3 on Base (5bps pool), min received 0.003321 (50bps slippage, incl. 0.2% Pantessa fee on the output)",
 "quote": {
  "sell": {
   "symbol": "DAI",
   "amount": "5",
   "usd": 5
  },
  "buyExpected": {
   "symbol": "ETH",
   "amount": "0.003344"
  },
  "buyMin": {
   "symbol": "ETH",
   "amount": "0.003321"
  },
  "slippageBps": 50
 },
 "fee": {
  "bps": 20,
  "usd": 0.01
 },
 "steps": [
  {
   "kind": "approve",
   "label": "approve",
   "title": "Approve DAI to Uniswap's SwapRouter02",
   "tx": {
    "to": "0x50c5725949a6f0c72e6c4a641f24049a917db0cb",
    "data": "0x095ea7b30000000000000000000000002626664c2603336e57b271c5c0b26f421741e4810000000000000000000000000000000000000000000000004563918244f40000",
    "value": "0",
    "chainId": 8453
   }
  },
  {
   "kind": "swap",
   "label": "swap",
   "title": "Swap 5 DAI \u2192 ETH",
   "tx": {
    "to": "0x2626664c2603336e57b271c5c0b26f421741e481",
    "data": "0x5ae401dc000000000000000000000000000000000000000000000000000000006b1803f4000000000000000000000000000000000000000000000000000000000000004000000000000000000000000000000000000000000000000000000000000000020000000000000000000000000000000000000000000000000000000000000040000000000000000000000000000000000000000000000000000000000000016000000000000000000000000000000000000000000000000000000000000000e404e45aaf00000000000000000000000050c5725949a6f0c72e6c4a641f24049a917db0cb000000000000000000000000420000000000000000000000000000000000000600000000000000000000000000000000000000000000000000000000000001f400000000000000000000000000000000000000000000000000000000000000020000000000000000000000000000000000000000000000004563918244f40000000000000000000000000000000000000000000000000000000bd2b94d1a2b2100000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000849b2c0a37000000000000000000000000000000000000000000000000000bd2b94d1a2b210000000000000000000000007eca937acc3e65a7f12bf50dba2015e551ab261c00000000000000000000000000000000000000000000000000000000000000140000000000000000000000009cc0b7a0ddb091e17647d689206e730131e9892a00000000000000000000000000000000000000000000000000000000",
    "value": "0",
    "chainId": 8453
   },
   "validUntil": 1796735988
  }
 ],
 "refresh": {
  "kind": "uniswap-swap",
  "stepIndex": 1,
  "params": {
   "sellToken": "DAI",
   "buyToken": "ETH",
   "amountHuman": "5",
   "chainId": "8453",
   "feeBps": "20"
  }
 },
 "expect": {
  "chainId": 8453,
  "router": "0x2626664c2603336e57b271c5c0b26f421741e481",
  "sellTokenAddress": "0x50c5725949a6f0c72e6c4a641f24049a917db0cb",
  "buyTokenAddress": "0x4200000000000000000000000000000000000006",
  "sellIsNative": false,
  "buyIsNative": true,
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
   "note": "Approve DAI to Uniswap's SwapRouter02 first \u2014 the approve transaction is attached."
  },
  {
   "id": "calldata",
   "level": "block",
   "ok": true,
   "note": "Calldata verified: SwapRouter02 0x262666\u2026, exactly 5 DAI in, native ETH (unwrapped by the router) out to the payer minus the treasury split."
  },
  {
   "id": "fee",
   "level": "warn",
   "ok": true,
   "note": "Pantessa fee: 0.2% of the output, split by the router's own unwrapWETH9WithFee to the Pantessa treasury \u2014 visible in the multicall, minimum received shown post-fee."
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
"""#),
    ]

    static func pair(_ sell: String, _ buy: String) -> Pair { all.first { $0.sell == sell && $0.buy == buy }! }
}
