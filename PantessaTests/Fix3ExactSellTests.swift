import Foundation
import Testing
@testable import Pantessa

// Lane fix (squad ios-act, 2026-12-01): the trade sheet can open on an exact amount of ETH
// to sell (asked for by lanes ask and wallet). The guard is not touched: the exact amount
// goes where the dollar-derived amount went, into `TradeIntent.amountHuman`, and the guard
// binds it to the transaction's bytes exactly as before. No network, nothing signed.

/// The site's build for "sell 0.001 ETH" (the real fixture), whatever is asked, recording what was asked.
private final class SellSite: SwapAPI, @unchecked Sendable {
    private(set) var asked: [String] = []
    func build(sell: String, buy: String, amountHuman: String, from: String) async throws -> SwapBuildResponse {
        asked.append("\(sell)>\(buy) \(amountHuman)")
        return .built(try TradeFixtures.build(TradeFixtures.ethToUsdc))
    }
    func refresh(_ recipe: SwapRefreshRecipe, from: String) async throws -> SwapRefreshResponse { .pending }
}

@MainActor @Suite struct ExactSellTests {
    private let site = SellSite()
    private let me = TradeFixtures.wallet

    private func sheet(price: Double? = 1643.9) -> TradeModel {
        let signer = MockSigner(address: me)
        let model = TradeModel(symbol: "ETH", price: price, api: site, receipts: FakeReceipts(succeeded: [true]),
                               authenticator: FakeAuthenticator(), nonces: FakeNonces(), hold: MemorySendHoldStore(),
                               now: { TradeFixtures.now }, signer: { signer }, balanceReader: nil, decimalMark: ".")
        model.accountAddress = { nil }
        model.priceSource = nil
        return model
    }

    /// The gap this closes: in dollars, "0.001 ETH" became $1.64 and then 0.000997 ETH.
    @Test func dollarsCannotSayAnExactAmount() {
        let model = sheet()
        model.side = .sell
        model.usdText = "1.64"
        #expect(model.amountHuman == "0.000997")
    }

    @Test func theSheetOpensOnExactlyTheAmount() async {
        let model = sheet()
        #expect(model.sellExactly("0.001"))
        #expect(model.side == .sell)
        #expect(model.exactSell == "0.001")
        #expect(model.amountHuman == "0.001")
        #expect(model.usdText == "1.64")          // its worth, rounded down, for the field
        #expect(model.validation == nil)
        #expect(model.canReview)

        await model.review()
        #expect(site.asked == ["ETH>USDC 0.001"])
        #expect(model.stage == .review)
        #expect(model.intent?.amountHuman == "0.001")
        #expect(model.intent?.sell == "ETH" && model.intent?.buy == "USDC")
    }

    /// The guard reads the same bytes it always read: the review's readings are what
    /// `TradeGuard` gives for this intent and this build, nothing more lenient.
    @Test func theGuardChecksWhatItAlwaysChecked() async throws {
        let model = sheet()
        #expect(model.sellExactly("0.001"))
        await model.review()
        let build = try TradeFixtures.build(TradeFixtures.ethToUsdc)
        var intent = TradeIntent(sell: "ETH", buy: "USDC", amountHuman: "0.001", from: me)
        intent.referencePrice = Decimal(string: "1643.9")
        intent.referenceAt = TradeFixtures.now
        let direct = try build.steps.map { try TradeGuard(intent: intent, wallet: me, now: { TradeFixtures.now }).verify(step: $0, in: build) }
        #expect(model.readings == direct)
    }

    /// An exact amount the transaction does not carry is refused by the guard, as a dollar amount would be.
    @Test func anExactAmountTheBuildDoesNotCarryIsRefused() async {
        let model = sheet()
        #expect(model.sellExactly("0.002"))
        await model.review()
        #expect(site.asked == ["ETH>USDC 0.002"])
        guard case .problem(let sentence) = model.stage else { Issue.record("stage \(model.stage)"); return }
        #expect(sentence.hasSuffix("Nothing was sent."))
        #expect(model.build == nil)
        model.startSigning()
        #expect(model.executor == nil)
    }

    @Test func theAmountIsWrittenOneWay() {
        for (typed, expected) in [("0.0010", "0.001"), ("00.001", "0.001"), (".5", "0.5"), ("1.", "1"), (" 0.25 ", "0.25"), ("2", "2")] {
            let model = sheet()
            #expect(model.sellExactly(typed), "\(typed)")
            #expect(model.amountHuman == expected, "\(typed)")
        }
    }

    @Test func anAmountThatIsNotPlainIsNotTaken() {
        for bad in ["", "0", "0.0", "-1", "+1", "1e3", "1,5", "0x1", "１", "0.0000001", "1 2", "abc", "0.001 ETH"] {
            let model = sheet()
            model.usdText = "5"
            #expect(!model.sellExactly(bad), "\(bad)")
            // Nothing changed: the sheet is as it was.
            #expect(model.exactSell == nil && model.side == .buy && model.usdText == "5", "\(bad)")
        }
        // No price of its own: the sheet cannot show what it is worth, and the guard would refuse anyway.
        #expect(!sheet(price: nil).sellExactly("0.001"))
    }

    /// Touching the form puts the sheet back on dollars.
    @Test func editingTheFormLeavesExact() {
        let model = sheet()
        #expect(model.sellExactly("0.001"))
        model.usdText = "5"
        #expect(model.exactSell == nil)
        #expect(model.amountHuman == "0.003041")

        #expect(model.sellExactly("0.001"))
        model.side = .buy
        #expect(model.exactSell == nil)
        #expect(model.amountHuman == "1.64")      // USDC now, the dollars in the field
        model.backToEntry()
        #expect(model.exactSell == nil)
    }

    @Test func theUsualLimitsStillApply() {
        let small = sheet()
        #expect(small.sellExactly("0.0001"))       // about 16 cents
        #expect(small.validation == "The smallest trade is $1.")
        #expect(!small.canReview)
        let dust = sheet()
        #expect(dust.sellExactly("0.000001"))      // under a cent
        #expect(dust.validation == "The smallest trade is $1.")
        #expect(!dust.canReview)

        let poor = sheet()
        poor.side = .sell
        poor.demoSetBalance(Decimal(string: "500000000000000")!)   // 0.0005 ETH
        #expect(poor.sellExactly("0.001"))
        #expect(poor.validation == "That is more than the ETH in your wallet.")
        #expect(!poor.canReview)
    }

    /// The field's worth follows the price; the amount does not move.
    @Test func aNewPriceChangesTheWorthNotTheAmount() {
        let model = sheet()
        #expect(model.sellExactly("0.001"))
        model.price = 2000
        #expect(model.usdText == "2")
        #expect(model.exactSell == "0.001" && model.amountHuman == "0.001")
    }
}
