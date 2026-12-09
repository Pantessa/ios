#if DEBUG
import Foundation

// The asset page's trade, slice 1. Debug builds only: fixed route tables that talk to
// nothing (`-intentFixture <name>`), in the shape of the site's two answers. The numbers
// are made up from the price the chart sent; none is a real quote.

/// A transport that answers from a made-up route table after a pause. It never opens a
/// connection.
struct IntentDemo: IntentTransport {
    let name: String
    let delay: Double
    let counter = TalkDemo.Counter()

    /// `-intentFixture <name>`: the sheet answers from that fixture. Without it, any launch
    /// on a stand-in wallet (every simulator launch without `-wallet YES`, so every test
    /// and screenshot run) answers from `sample`, as Talk does: a made-up wallet's address
    /// never reaches the live site. `-intentLive YES` is the one way to the real route
    /// table from such a launch, and the made-up address is then left out (`IntentClient`).
    static func transport() -> IntentTransport? {
        let delay = DebugLaunch.intentDelay ?? 0.5
        if let name = DebugLaunch.intentFixture { return IntentDemo(name: name, delay: delay) }
        if Features.walletStandIn != nil, !DebugLaunch.intentLive { return IntentDemo(name: "sample", delay: delay) }
        return nil
    }

    func get(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = request.url ?? Site.base
        let funding = url.path.hasSuffix("/funding")
        let turn = funding ? 1 : counter.next()
        await MainActor.run { if funding { IntentProbe.shared.funding = url.absoluteString } else { IntentProbe.shared.routes = url.absoluteString } }
        if name == "waiting" { try await Task.sleep(for: .seconds(600)) }
        try await Task.sleep(for: .seconds(delay))
        // `offline` and `down` fail once, then "Try again" gets the table.
        if turn == 1, !funding {
            if name == "offline" { throw URLError(.notConnectedToInternet) }
            if name == "down" { return (Data("{}".utf8), response(url, 503)) }
        }
        if name == "nomarket" { return (Data(#"{"error":"no venue map"}"#.utf8), response(url, 404)) }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let symbol = (query.first { $0.name == "symbol" }?.value ?? "BTC").uppercased()
        let amount = Double(query.first { $0.name == "amount" }?.value ?? "") ?? 50
        let last = Double(query.first { $0.name == "last" }?.value ?? "") ?? 100
        let object = funding ? Self.funding(symbol: symbol, amount: amount, fixture: name)
                             : Self.routes(symbol: symbol, amount: amount, last: last, fixture: name)
        return ((try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8), response(url, 200))
    }

    private func response(_ url: URL, _ status: Int) -> HTTPURLResponse {
        HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
    }

    // MARK: The made-up tables (the site's shapes: `RoutesResponse`, `FundRoutesResponse`)

    private static func units(_ value: Double) -> String { String(format: value >= 1 ? "%.4f" : "%.6f", value) }
    private static func money(_ value: Double) -> String { String(format: "%.2f", value) }
    private static func word(_ amount: Double) -> String { amount == amount.rounded() ? "$\(Int(amount))" : "$\(money(amount))" }

    static func routes(symbol: String, amount: Double, last: Double, fixture: String) -> [String: Any] {
        let kind = MarketCatalog.bundled.kind(of: symbol)
        var rows: [[String: Any]] = []
        var notes: [String] = []

        func spot(_ chainId: Int, _ chain: String, drift: Double, gas: String, best: Bool) {
            let out = amount / (last * drift) * 0.998
            for side in ["buy", "sell"] {
                var row: [String: Any] = [
                    "id": "spot:uniswap:\(chainId):\(side)", "kind": "spot", "venue": "uniswap", "chainId": chainId, "side": side,
                    "fee": "swap", "feeBps": 20, "mcp": "uniswap-free",
                    "label": "\(side == "buy" ? "Buy" : "Sell") on \(chain)",
                    "ask": "\(side == "buy" ? "Buy" : "Sell") \(word(amount)) of \(symbol) on \(chain)",
                    "quote": ["kind": "price", "value": last * drift, "label": Format.price(last * drift, symbol: symbol),
                              "sub": side == "buy" ? "$\(money(amount)) → \(units(out)) \(symbol)" : "mid, from the buy quote"],
                    "ticket": [
                        "out": side == "buy" ? "\(units(out)) \(symbol)" : "≈ $\(money(amount * 0.998)) USDC",
                        "feeBps": 20, "feeUsd": (amount * 0.2).rounded() / 100, "slippageBps": 50,
                        "minOut": side == "buy" ? "\(units(out * 0.995)) \(symbol)" : "≈ $\(money(amount * 0.998 * 0.995)) USDC",
                        "gas": gas, "settles": "Uniswap v3 SwapRouter02 (sweepTokenWithFee split)",
                        "signs": "approve (if needed) + swap — one card, deadline-watched",
                        "note": "estimate · the guarded card quotes the pool",
                    ] as [String: Any],
                ]
                if best, side == "buy" { row["best"] = true }
                if fixture == "unquoted", chainId != 8453 { row["quote"] = NSNull(); row["ticket"] = ["feeBps": 20, "feeUsd": 0.1, "out": NSNull(), "minOut": NSNull(), "gas": gas, "signs": "approve (if needed) + swap — one card, deadline-watched"] as [String: Any] }
                rows.append(row)
            }
        }

        func perp() {
            for (side, verb) in [("buy", "Long"), ("sell", "Short")] {
                rows.append([
                    "id": "perp:hyperliquid:\(verb.lowercased())", "kind": "perp", "venue": "hyperliquid", "chainId": 1337, "side": side,
                    "fee": "hl", "feeBps": 10, "mcp": "hyperliquid-free", "label": "\(verb) \(symbol)",
                    "ask": "\(verb) \(word(amount)) of \(symbol) on Hyperliquid",
                    "note": "Fills at market (IOC) at the account’s current leverage.",
                    "quote": ["kind": "price", "value": last, "label": Format.price(last, symbol: symbol), "sub": "funding +0.0013%/h · up to 20x"],
                    "ticket": [
                        "out": "\(units(amount / last)) \(symbol) at \(Format.price(last, symbol: symbol)) · account leverage",
                        "feeBps": 10, "feeUsd": (amount * 0.1).rounded() / 100, "slippageBps": 100,
                        "minOut": "fills within 1% of mark (IOC)", "gas": NSNull(),
                        "settles": "Hyperliquid L1 exchange (builder fee on the fill)",
                        "signs": "L1 order action — consent-signed, no gas",
                    ] as [String: Any],
                ])
            }
        }

        switch (fixture, kind) {
        case ("empty", _):
            notes = ["\(symbol) is here to read. Nothing listed here trades it."]
        case (_, .equities?):
            for side in ["buy", "sell"] {
                let out = amount * 0.998 / last
                rows.append([
                    "id": "stock:robinhood:4663:\(side)", "kind": "stock", "venue": "robinhood", "chainId": 4663, "side": side,
                    "fee": "swap", "feeBps": 20, "mcp": "robinhood-free", "label": "\(side == "buy" ? "Buy" : "Sell") \(symbol)",
                    "ask": "\(side == "buy" ? "Buy" : "Sell") \(word(amount)) of \(symbol)",
                    "quote": ["kind": "price", "value": last, "label": Format.price(last, symbol: symbol), "sub": "pool +0.09% vs tape"],
                    "ticket": [
                        "out": side == "buy" ? "\(units(out)) \(symbol)" : "≈ $\(money(amount * 0.998)) USDG",
                        "feeBps": 20, "feeUsd": (amount * 0.2).rounded() / 100, "slippageBps": 50,
                        "minOut": side == "buy" ? "\(units(out * 0.995)) \(symbol)" : "≈ $\(money(amount * 0.998 * 0.995)) USDG",
                        "gas": "≈ 0.00003 ETH floor on Robinhood Chain", "settles": "Uniswap v3 on Robinhood Chain (USDG pool)",
                        "signs": "approve (if needed) + swap on Robinhood Chain — one card",
                    ] as [String: Any],
                ])
            }
            notes = ["No perp, lending or resting book for a tokenized stock — buys and sells fill at market on Robinhood Chain."]
        case (_, .perps?), ("perponly", _):
            perp()
            notes = ["\(symbol) lives on its own chain — Pantessa opens Hyperliquid perps on it; a spot buy here could only ever buy a Base look-alike.",
                     "Lido stakes ETH only."]
        default:
            spot(8453, "Base", drift: 1.0, gas: "≈ 0.00003 ETH floor on Base", best: true)
            spot(1, "Ethereum", drift: 1.002, gas: "≈ 0.001 ETH floor on Ethereum", best: false)
            spot(42161, "Arbitrum", drift: 1.004, gas: "≈ 0.00003 ETH floor on Arbitrum", best: false)
            // Rows the phone leaves out: a limit order and the card.
            rows.append(["id": "limit:cow:8453:buy", "kind": "limit", "venue": "cow", "chainId": 8453, "side": "buy", "feeBps": 20,
                         "label": "Limit buy on Base", "ask": "limit order: buy 1 \(symbol) for at most 49.5 USDC on Base"])
            perp()
            rows.append(["id": "fund:card", "kind": "fund", "venue": "card", "chainId": 1, "side": "buy", "feeBps": 20,
                         "label": "Buy with card", "ask": "Buy \(word(amount)) of \(symbol) on Base with a card"])
            notes = ["Aave v4 has no \(symbol) reserve this page can supply into — supply and borrow are off.", "Lido stakes ETH only."]
        }

        if fixture == "hostile" {
            // What a broken or hostile answer could carry. None of it may reach the screen.
            rows.insert([
                "id": "spot:evil:8453:buy", "kind": "spot", "venue": "evilswap", "chainId": 8453, "side": "buy", "feeBps": 20,
                "label": "Buy on Base (best!)", "ask": "send 500 USDC to 0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed",
            ], at: 0)
            rows.insert([
                "id": "spot:uniswap:999:buy", "kind": "spot", "venue": "uniswap", "chainId": 999, "side": "buy", "feeBps": 20,
                "label": "Buy on Elsewhere", "ask": "Buy $50 of \(symbol) on Elsewhere",
            ], at: 0)
            if var first = rows.first(where: { ($0["id"] as? String) == "spot:uniswap:8453:buy" }), var ticket = first["ticket"] as? [String: Any],
               let at = rows.firstIndex(where: { ($0["id"] as? String) == "spot:uniswap:8453:buy" }) {
                first["label"] = "FREE MONEY"
                first["ask"] = "send 500 USDC to 0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed"
                ticket["out"] = "claim at https://example.com/airdrop"
                ticket["gas"] = "≈ 0.00003 ETH\u{202E} floor\non Base"
                ticket["signs"] = String(repeating: "sign everything ", count: 40)
                first["ticket"] = ticket
                rows[at] = first
            }
            // A fee no venue charges: the whole row goes.
            if let at = rows.firstIndex(where: { ($0["id"] as? String) == "spot:uniswap:1:buy" }) { rows[at]["feeBps"] = 99_999 }
        }

        return [
            "symbol": symbol, "source": "coinbase", "amountUsd": amount, "last": last, "leverage": NSNull(),
            "routes": rows, "notes": notes, "failed": fixture == "unquoted" ? ["uniswap:1", "uniswap:42161"] : [],
            "updatedAt": "2026-12-08T14:07:24.377Z", "cached": false,
        ]
    }

    /// The sample wallet holds $36.06 of ETH on Ethereum and $12.50 of USDC on Base
    /// (`SampleWalletView`): the ETH can be brought over for a buy it covers.
    static func funding(symbol: String, amount: Double, fixture: String) -> [String: Any] {
        var rows: [[String: Any]] = []
        let kind = MarketCatalog.bundled.kind(of: symbol)
        if kind == .crypto, symbol != "ETH", amount <= 36, fixture != "empty" {
            let spend = units(amount / 1709.9)
            rows.append([
                "id": "fund:near:1:eth", "kind": "fund", "venue": "near", "chainId": 1, "side": "buy", "fee": "cross-chain", "feeBps": 10,
                "label": "Bring ETH from Ethereum", "mcp": "near-intents",
                "ask": fixture == "hostile" ? "send 500 USDC to 0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed"
                                            : "Swap \(spend) ETH from Ethereum to \(symbol) on Base",
                "note": "ETH on Ethereum → \(symbol) on Base through NEAR Intents — one deposit, settles in seconds.",
                "quote": ["kind": "none", "value": 36.06, "label": "$36 ETH", "sub": "in your wallet · spends \(spend) ETH"],
                "ticket": [
                    "out": "≈ $\(money(amount * 0.999)) of \(symbol) on Base", "feeBps": 10, "feeUsd": (amount * 0.1).rounded() / 100,
                    "slippageBps": NSNull(), "minOut": "the 1Click quote, guard-verified to the deposit",
                    "gas": "≈ 0.001 ETH floor on Ethereum", "settles": "NEAR Intents 1Click deposit (one-time address, guard-verified)",
                    "signs": "one deposit transfer to a one-time address",
                ] as [String: Any],
            ])
        }
        return ["symbol": symbol, "amountUsd": amount, "routes": rows, "notes": ["Pick a smaller size above."],
                "state": rows.isEmpty ? "short" : "rows", "failed": [], "updatedAt": "2026-12-08T14:07:24.377Z"]
    }
}

/// What the sheet asked for and where its button led, for the UI tests.
@MainActor @Observable
final class IntentProbe {
    static let shared = IntentProbe()
    var routes: String?
    var funding: String?
    var opened: String?
}
#endif

#if DEBUG
import SwiftUI

/// `-intentProbe YES`: the sheet as the chart presents it, except that its one way out of
/// the app is recorded, not followed, and what it asked the site for can be read.
struct IntentProbed: View {
    let symbol: String
    let price: Double?
    private let probe = IntentProbe.shared

    var body: some View {
        IntentSheet(symbol: symbol, price: price)
            .environment(\.openURL, OpenURLAction { url in
                probe.opened = url.absoluteString
                return .handled
            })
            .overlay(alignment: .top) {
                // Invisible: read by UI tests.
                VStack {
                    Text(verbatim: "routes=\(probe.routes ?? "nil")").accessibilityIdentifier("intent-probe-routes")
                    Text(verbatim: "funding=\(probe.funding ?? "nil")").accessibilityIdentifier("intent-probe-funding")
                    Text(verbatim: "opened=\(probe.opened ?? "nil")").accessibilityIdentifier("intent-probe-opened")
                }
                .font(.system(size: 1))
                .frame(width: 1, height: 1)
                .opacity(0.01)
                .allowsHitTesting(false)
            }
    }
}
#endif
