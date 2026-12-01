import Foundation
@testable import Pantessa

// Lane trade (2026-11-30): REAL wire C responses, copied verbatim from
// squad-app-transact-2026-11-30/server.md (captured 17:40 WET against next start,
// throwaway address, nothing signed).
enum TradeFixtures {
    static let wallet = "0x7eCA937acC3E65a7f12bF50dBA2015E551Ab261c"
    /// Five minutes before the fixtures' validUntil (1796061022).
    static let now = Date(timeIntervalSince1970: 1_796_061_022 - 300)

    static var ethIntent: TradeIntent { TradeIntent(sell: "ETH", buy: "USDC", amountHuman: "0.001", from: wallet, shownMinimum: nil, referencePrice: 1643.9, referenceAt: now) }
    static var usdcIntent: TradeIntent { TradeIntent(sell: "USDC", buy: "ETH", amountHuman: "5", from: wallet, shownMinimum: nil, referencePrice: 1643.9, referenceAt: now) }

    static func build(_ json: String) throws -> SwapBuild {
        guard case .built(let b) = try SwapWire.build(Data(json.utf8)) else { throw APIError.badResponse }
        return b
    }

    static let ethToUsdc = #"""
{
  "summary": "Swap 0.001 ETH → ~1.643909 USDC via Uniswap v3 on Base (1bps pool), min received 1.632418 (50bps slippage, incl. 0.2% Pantessa fee on the output)",
  "quote": { "sell": { "symbol": "ETH", "amount": "0.001", "usd": 1.64 },
             "buyExpected": { "symbol": "USDC", "amount": "1.643909" },
             "buyMin": { "symbol": "USDC", "amount": "1.632418" }, "slippageBps": 50 },
  "fee": { "bps": 20, "usd": 0.0033 },
  "steps": [ { "kind": "swap", "label": "swap", "title": "Swap 0.001 ETH → USDC",
               "tx": { "to": "0x2626664c2603336e57b271c5c0b26f421741e481",
                       "data": "0x5ae401dc000000000000000000000000000000000000000000000000000000006b0db75e000000000000000000000000000000000000000000000000000000000000004000000000000000000000000000000000000000000000000000000000000000020000000000000000000000000000000000000000000000000000000000000040000000000000000000000000000000000000000000000000000000000000016000000000000000000000000000000000000000000000000000000000000000e404e45aaf0000000000000000000000004200000000000000000000000000000000000006000000000000000000000000833589fcd6edb6e08f4c7c32d4f71b54bda029130000000000000000000000000000000000000000000000000000000000000064000000000000000000000000000000000000000000000000000000000000000200000000000000000000000000000000000000000000000000038d7ea4c68000000000000000000000000000000000000000000000000000000000000018f56900000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000a4e0e189a0000000000000000000000000833589fcd6edb6e08f4c7c32d4f71b54bda02913000000000000000000000000000000000000000000000000000000000018f5690000000000000000000000007eca937acc3e65a7f12bf50dba2015e551ab261c00000000000000000000000000000000000000000000000000000000000000140000000000000000000000009cc0b7a0ddb091e17647d689206e730131e9892a00000000000000000000000000000000000000000000000000000000",
                       "value": "1000000000000000", "chainId": 8453 },
               "validUntil": 1796061022 } ],
  "refresh": { "kind": "uniswap-swap", "stepIndex": 0,
               "params": { "sellToken": "ETH", "buyToken": "USDC", "amountHuman": "0.001", "chainId": "8453", "feeBps": "20" } },
  "expect": { "chainId": 8453, "router": "0x2626664c2603336e57b271c5c0b26f421741e481",
              "sellTokenAddress": "0x4200000000000000000000000000000000000006",
              "buyTokenAddress": "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913",
              "sellIsNative": true, "buyIsNative": false,
              "spender": "0x2626664c2603336e57b271c5c0b26f421741e481",
              "treasury": "0x9cc0b7a0ddb091e17647d689206e730131e9892a" },
  "guardrails": [
    { "id": "recipient", "level": "block", "ok": true, "note": "Proceeds return to your wallet." },
    { "id": "validity", "level": "block", "ok": true, "note": "Valid for 10 min." },
    { "id": "allowance", "level": "warn", "ok": true, "note": "No approval needed (native ETH in)." },
    { "id": "calldata", "level": "block", "ok": true, "note": "Calldata verified: SwapRouter02 0x262666…, exactly 0.001 ETH in, USDC out to the payer minus the treasury split." },
    { "id": "fee", "level": "warn", "ok": true, "note": "Pantessa fee: 0.2% of the output, split by the router's own sweepTokenWithFee to the Pantessa treasury — visible in the multicall, minimum received shown post-fee." },
    { "id": "policy", "level": "warn", "ok": true, "note": "No spend policy on this wallet — not gated." } ],
  "venue": "uniswap-v3"
}
"""#

    static let usdcToEth = #"""
{
  "summary": "Swap 5 USDC → ~0.00304 ETH via Uniswap v3 on Base (1bps pool), min received 0.003019 (50bps slippage, incl. 0.2% Pantessa fee on the output)",
  "quote": { "sell": { "symbol": "USDC", "amount": "5", "usd": 5 }, "buyExpected": { "symbol": "ETH", "amount": "0.00304" },
             "buyMin": { "symbol": "ETH", "amount": "0.003019" }, "slippageBps": 50 },
  "fee": { "bps": 20, "usd": 0.01 },
  "steps": [
    { "kind": "approve", "label": "approve", "title": "Approve USDC to Uniswap's SwapRouter02",
      "tx": { "to": "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913",
              "data": "0x095ea7b30000000000000000000000002626664c2603336e57b271c5c0b26f421741e48100000000000000000000000000000000000000000000000000000000004c4b40",
              "value": "0", "chainId": 8453 } },
    { "kind": "swap", "label": "swap", "title": "Swap 5 USDC → ETH",
      "tx": { "to": "0x2626664c2603336e57b271c5c0b26f421741e481",
              "data": "0x5ae401dc000000000000000000000000000000000000000000000000000000006b0db75e000000000000000000000000000000000000000000000000000000000000004000000000000000000000000000000000000000000000000000000000000000020000000000000000000000000000000000000000000000000000000000000040000000000000000000000000000000000000000000000000000000000000016000000000000000000000000000000000000000000000000000000000000000e404e45aaf000000000000000000000000833589fcd6edb6e08f4c7c32d4f71b54bda0291300000000000000000000000042000000000000000000000000000000000000060000000000000000000000000000000000000000000000000000000000000064000000000000000000000000000000000000000000000000000000000000000200000000000000000000000000000000000000000000000000000000004c4b40000000000000000000000000000000000000000000000000000abfdee9c08c7100000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000849b2c0a37000000000000000000000000000000000000000000000000000abfdee9c08c710000000000000000000000007eca937acc3e65a7f12bf50dba2015e551ab261c00000000000000000000000000000000000000000000000000000000000000140000000000000000000000009cc0b7a0ddb091e17647d689206e730131e9892a00000000000000000000000000000000000000000000000000000000",
              "value": "0", "chainId": 8453 },
      "validUntil": 1796061022 } ],
  "refresh": { "kind": "uniswap-swap", "stepIndex": 1,
               "params": { "sellToken": "USDC", "buyToken": "ETH", "amountHuman": "5", "chainId": "8453", "feeBps": "20" } },
  "expect": { "chainId": 8453, "router": "0x2626664c2603336e57b271c5c0b26f421741e481",
              "sellTokenAddress": "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913",
              "buyTokenAddress": "0x4200000000000000000000000000000000000006",
              "sellIsNative": false, "buyIsNative": true,
              "spender": "0x2626664c2603336e57b271c5c0b26f421741e481",
              "treasury": "0x9cc0b7a0ddb091e17647d689206e730131e9892a" },
  "guardrails": [ "… same six ids; allowance is ok:false with the note 'Approve USDC to Uniswap's SwapRouter02 first — the approve transaction is attached.'" ],
  "venue": "uniswap-v3"
}
"""#

    static let blockedFunds = #"""
{ "blocked": true, "blockKind": "funds",
  "reasons": ["🔄 Nothing to sign yet: this would spend 0.001 ETH on Base and the wallet holds 0 ETH there. Send ETH to this wallet on Base (or USDC/ETH on Base, Ethereum, Arbitrum, or Optimism), then ask again — nothing was built."],
  "short": { "chainId": 8453, "token": "ETH", "symbol": "ETH", "held": "0", "needs": "1000000000000000", "gas": false } }
"""#

    static let refreshPending = #"{ "pending": true, "note": "allowance not visible on-chain yet" }"#
    static let refreshBlocked = #"{ "blocked": true, "blockKind": "execution", "reasons": "The dry-run says this swap would revert." }"#

    /// The USDC→ETH swap step as /api/tx/refresh returns it once the allowance is visible.
    static func refreshSwap(data: String, validUntil: Int = 1_796_061_022) -> String {
        #"{ "tx": { "to": "0x2626664c2603336e57b271c5c0b26f421741e481", "data": "\#(data)", "value": "0", "chainId": 8453, "action": "swap" }, "summary": "Swap 5 USDC", "guardrails": { "ok": true }, "validUntil": \#(validUntil) }"#
    }
}
