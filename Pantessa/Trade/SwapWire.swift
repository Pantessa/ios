import Foundation

// Lane trade (squad app-transact, 2026-11-30): wire C as JSON, decoded from the
// real examples in squad-app-transact-2026-11-30/server.md.

struct SwapAmount: Codable, Equatable, Sendable {
    let symbol: String
    let amount: String
    let usd: Double?
}

struct SwapQuote: Codable, Equatable, Sendable {
    let sell: SwapAmount
    let buyExpected: SwapAmount
    let buyMin: SwapAmount
    let slippageBps: Int
}

struct SwapFee: Codable, Equatable, Sendable {
    let bps: Int
    let usd: Double?
    let creator: String?
    let creatorBps: Int?
}

struct SwapStep: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case approve, swap }
    let kind: Kind
    let label: String?
    let title: String?
    let tx: EvmTx
    /// Unix seconds. Present on the swap step.
    let validUntil: Int?
}

struct SwapExpect: Codable, Equatable, Sendable {
    let chainId: Int
    let router: String
    let sellTokenAddress: String
    let buyTokenAddress: String
    let sellIsNative: Bool
    let buyIsNative: Bool
    let spender: String
    let treasury: String
}

struct SwapRefreshRecipe: Codable, Equatable, Sendable {
    let kind: String
    let stepIndex: Int
    let params: [String: String]
}

struct Guardrail: Codable, Equatable, Sendable {
    let id: String
    let level: String?
    let ok: Bool?
    let note: String
}

struct SwapBuild: Codable, Equatable, Sendable {
    let summary: String
    let quote: SwapQuote
    let fee: SwapFee
    let steps: [SwapStep]
    let refresh: SwapRefreshRecipe?
    let expect: SwapExpect
    let guardrails: [Guardrail]
    let venue: String

    enum CodingKeys: String, CodingKey { case summary, quote, fee, steps, refresh, expect, guardrails, venue }

    init(summary: String, quote: SwapQuote, fee: SwapFee, steps: [SwapStep], refresh: SwapRefreshRecipe?,
         expect: SwapExpect, guardrails: [Guardrail], venue: String) {
        self.summary = summary; self.quote = quote; self.fee = fee; self.steps = steps
        self.refresh = refresh; self.expect = expect; self.guardrails = guardrails; self.venue = venue
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        summary = try c.decode(String.self, forKey: .summary)
        quote = try c.decode(SwapQuote.self, forKey: .quote)
        fee = try c.decode(SwapFee.self, forKey: .fee)
        steps = try c.decode([SwapStep].self, forKey: .steps)
        refresh = try c.decodeIfPresent(SwapRefreshRecipe.self, forKey: .refresh)
        expect = try c.decode(SwapExpect.self, forKey: .expect)
        // Guardrails are display only: read the well-formed ones, skip the rest.
        guardrails = ((try? c.decode([LenientGuardrail].self, forKey: .guardrails)) ?? []).compactMap(\.value)
        venue = try c.decode(String.self, forKey: .venue)
    }

    func replacingSwap(with step: SwapStep, quote newQuote: SwapQuote? = nil) -> SwapBuild {
        SwapBuild(summary: summary, quote: newQuote ?? quote, fee: fee,
                  steps: steps.map { $0.kind == .swap ? step : $0 },
                  refresh: refresh, expect: expect, guardrails: guardrails, venue: venue)
    }
}

private struct LenientGuardrail: Decodable {
    let value: Guardrail?
    init(from decoder: Decoder) throws { value = try? Guardrail(from: decoder) }
}

/// `{ blocked: true, blockKind, reasons }`. `reasons` is an array on the build
/// route and one string on the refresh route; both read as an array here.
struct SwapBlocked: Equatable, Sendable {
    let kind: String
    let reasons: [String]

    var isFunds: Bool { kind == "funds" }
}

enum SwapBuildResponse: Equatable, Sendable {
    case built(SwapBuild)
    case blocked(SwapBlocked)
}

enum SwapRefreshResponse: Equatable, Sendable {
    /// The allowance is not visible on-chain yet: wait and ask again.
    case pending
    /// The re-quoted swap, plus the structured quote/fee when the server sends them
    /// (security-web.md #4; optional until fix-web lands).
    case swap(SwapStep, quote: SwapQuote? = nil, fee: SwapFee? = nil)
    case blocked(SwapBlocked)
}

enum SwapWire {
    private struct BlockedBody: Decodable {
        let blocked: Bool?
        let blockKind: String?
        let reasons: [String]?
        let reason: String?
        enum CodingKeys: String, CodingKey { case blocked, blockKind, reasons }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            blocked = try c.decodeIfPresent(Bool.self, forKey: .blocked)
            blockKind = try c.decodeIfPresent(String.self, forKey: .blockKind)
            if let many = try? c.decode([String].self, forKey: .reasons) {
                reasons = many; reason = nil
            } else {
                reasons = nil; reason = try? c.decode(String.self, forKey: .reasons)
            }
        }
        var asBlocked: SwapBlocked? {
            guard blocked == true else { return nil }
            return SwapBlocked(kind: blockKind ?? "execution", reasons: reasons ?? reason.map { [$0] } ?? [])
        }
    }

    static func build(_ data: Data) throws -> SwapBuildResponse {
        let d = JSONDecoder()
        if let b = try? d.decode(BlockedBody.self, from: data), let blocked = b.asBlocked { return .blocked(blocked) }
        return .built(try d.decode(SwapBuild.self, from: data))
    }

    private struct RefreshBody: Decodable {
        struct Tx: Decodable { let to: String; let data: String?; let value: String?; let chainId: Int }
        let pending: Bool?
        let tx: Tx?
        let validUntil: Int?
        let quote: SwapQuote?
        let fee: SwapFee?
    }

    static func refresh(_ data: Data) throws -> SwapRefreshResponse {
        let d = JSONDecoder()
        if let b = try? d.decode(BlockedBody.self, from: data), let blocked = b.asBlocked { return .blocked(blocked) }
        let body = try d.decode(RefreshBody.self, from: data)
        if body.pending == true { return .pending }
        guard let tx = body.tx else { throw APIError.badResponse }
        return .swap(SwapStep(kind: .swap, label: "swap", title: nil,
                              tx: EvmTx(to: tx.to, data: tx.data, value: tx.value, chainId: tx.chainId),
                              validUntil: body.validUntil), quote: body.quote, fee: body.fee)
    }
}

/// What the person asked for on the review screen. The guard binds every step to it.
struct TradeIntent: Equatable, Sendable {
    let sell: String
    let buy: String
    let amountHuman: String
    /// The wallet address the build was asked for.
    let from: String
    /// The minimum the review screen showed, in the buy token's atoms (the app's
    /// own reading of the calldata). Nil until the person has seen a review.
    var shownMinimum: Decimal?
    /// Sent to the build ONLY when the sheet was opened from that link (security-web.md #5).
    /// Without it the fee must be 20 bps; with it 20 or 50.
    var linkSlug: String? = nil
    /// fix-ios #4: the app's own ETH price in dollars (the site's quotes route, as the chart
    /// polls it) and when it was read. The guard refuses without a fresh one.
    var referencePrice: Decimal? = nil
    var referenceAt: Date? = nil
    /// The asset page's trade, slice 2: the market `referencePrice` is the price OF ("ETH",
    /// or "BTC" on bitcoin's sheet). The guard prices a token only at its own market's
    /// figure (`PinnedBase.market(of:)`), so ETH's price can never stand in for bitcoin's.
    var referenceMarket: String = "ETH"
}
