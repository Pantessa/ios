#if DEBUG
import Foundation

// Lane trade (2026-11-30), DEBUG ONLY, compiled out of Release: the trade sheet in
// each state from the real server.md fixtures, with `MockSigner`, a stub site and a
// demo authenticator. A "Demo, nothing is sent" band sits on top of every state.
//
//   xcrun simctl launch booted com.pantessa.app -wallet YES -chart ETH -tradeDemo review
//   states: entry | review | signing | done | blocked | failed | reconfirm
//           | unconfirmed | noprice | shape | mismatch | unknown   (lane qa: the fix-ios refusals)
//           | held   (an earlier transaction from this wallet may still be on its way: no review)
//           | sellexact   (the form opened on exactly 0.001 ETH to sell)
//           | waiting   (step 1 was confirmed and Base has not answered: Close and the swipe are off)

enum TradeDemo {
    static let wallet = "0x7eCA937acC3E65a7f12bF50dBA2015E551Ab261c"
    static let validUntil = 1_796_061_022

    private struct Site: SwapAPI {
        let refreshAnswer: SwapRefreshResponse
        func build(sell: String, buy: String, amountHuman: String, from: String) async throws -> SwapBuildResponse {
            try SwapWire.build(Data((sell == "ETH" ? ethToUsdc : usdcToEth).utf8))
        }
        func refresh(_ recipe: SwapRefreshRecipe, from: String) async throws -> SwapRefreshResponse { refreshAnswer }
    }

    private struct Receipts: ReceiptSource {
        var unconfirmed = false
        /// `waiting`: Base does not answer while the demo is on screen.
        var never = false
        func receipt(for hash: String, timeout: Duration) async throws -> EvmReceipt {
            if never { try? await Task.sleep(for: .seconds(3600)) }
            if unconfirmed { throw TwoSourceReceipts.Check.unconfirmed }
            return EvmReceipt(transactionHash: hash, succeeded: true, blockNumber: 1)
        }
    }

    /// Demo only (`unknown`): a send that throws after the signer was called, so the
    /// app cannot tell whether it went out. No key, nothing sent.
    private final class LostAnswerSigner: WalletSigner {
        let address: String? = TradeDemo.wallet
        func signMessage(_ text: String) async throws -> String { throw URLError(.timedOut) }
        func send(_ tx: EvmTx, permit: SendPermit?, nonce: Int?) async throws -> String { throw URLError(.timedOut) }
    }

    /// Demo only: the wallet's transaction counts, without a node. `pending` above `mined`
    /// is one transaction still on its way (`held`).
    private struct Nonces: NonceSource {
        var onItsWay = false
        func counts(_ address: String) async throws -> NonceCounts { NonceCounts(mined: 7, pending: onItsWay ? 8 : 7) }
    }

    /// Demo only: there is no real key behind `MockSigner`, so there is nothing to protect.
    private struct DemoAuthenticator: DeviceAuthenticator {
        func authenticate(reason: String) async throws {}
    }

    @MainActor
    static func model(_ state: String) async -> TradeModel {
        let start = Date()
        let now: @Sendable () -> Date = { Date(timeIntervalSince1970: TimeInterval(validUntil - 252) + Date().timeIntervalSince(start)) }
        let usdc = try! SwapWire.build(Data(usdcToEth.utf8))
        guard case .built(let build) = usdc else { fatalError() }
        let swap = build.steps[1]
        var answer = SwapRefreshResponse.swap(SwapStep(kind: .swap, label: "swap", title: nil, tx: swap.tx, validUntil: validUntil))
        if state == "failed" { answer = .blocked(SwapBlocked(kind: "execution", reasons: ["The dry-run says this swap would revert."])) }
        if state == "reconfirm" {
            let worse = swap.tx.data!.replacingOccurrences(of: "000abfdee9c08c71", with: "000aa00000000000")
            answer = .swap(SwapStep(kind: .swap, label: "swap", title: nil,
                                    tx: EvmTx(to: swap.tx.to, data: worse, value: "0", chainId: 8453), validUntil: validUntil))
        }
        let signer: WalletSigner = state == "unknown" ? LostAnswerSigner() : MockSigner(address: wallet)
        // The marker lives in memory: a demo never writes the phone's real hold.
        let hold = MemorySendHoldStore(state == "held" ? SendHoldMarker(address: wallet, nonce: 7, at: now()) : nil)
        let model = TradeModel(symbol: "ETH", price: state == "noprice" ? nil : 1643.9, canPickToken: true, isDemo: true, api: Site(refreshAnswer: answer),
                               receipts: Receipts(unconfirmed: state == "unconfirmed", never: state == "waiting"), authenticator: DemoAuthenticator(),
                               nonces: Nonces(onItsWay: state == "held"), hold: hold, now: now,
                               signer: { signer }, balanceReader: nil)
        if state == "mismatch" { model.accountAddress = { "0x1111111111111111111111111111111111111111" } }
        model.demoSetBalance(Decimal(12_500_000))
        if state == "entry" || state == "mismatch" { model.usdText = "5"; return model }
        if state == "sellexact" {
            model.side = .sell
            model.demoSetBalance(Decimal(4_213_000_000_000_000))
            model.sellExactly("0.001")
            return model
        }
        if state == "shape" {
            // The same sentence `review()` shows for a build that is not [swap] or [approve, swap].
            model.demoSet(stage: .problem(GuardRefusal.buildShape.sentence + " Nothing was sent."), usd: "5")
            return model
        }
        if state == "blocked" {
            model.demoSet(stage: .blocked(SwapBlocked(kind: "funds", reasons: [
                "🔄 Nothing to sign yet: this would spend 5 USDC on Base and the wallet holds 0 USDC there. Send USDC to this wallet on Base, then ask again — nothing was built."])), usd: "5")
            return model
        }
        model.usdText = "5"
        await model.review()
        if state == "review" || state == "noprice" || state == "held" { return model }
        model.startSigning()
        guard let executor = model.executor else { return model }
        if state == "waiting" {
            // Left in flight on purpose: the sheet opens on "Waiting for Base to confirm".
            Task { await executor.confirm() }
            while !executor.isBusy { await Task.yield() }
            return model
        }
        await executor.confirm()
        if state == "done" { await executor.confirm() }
        return model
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
}
#endif
