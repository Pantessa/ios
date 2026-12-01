#if DEBUG
import Foundation
import Testing
@testable import Pantessa

// Lane fix2 (verify 4c / B4, R5): the trade sheet keeps its own reference price fresh,
// stamped with the time of each successful read. The guard's 5-minute rule is unchanged.

@MainActor @Suite struct Fix2PriceFreshnessTests {
    final class Clock: @unchecked Sendable { var now: Date; init(_ d: Date) { now = d } }
    final class Source: @unchecked Sendable { var works = true; var reads = 0 }
    struct Stop: Error {}

    /// A sheet opened `minutes` before the fixtures' "now" (their quote is valid then).
    private func sheet(openFor minutes: Double, source: Source) -> (TradeModel, Clock) {
        let clock = Clock(TradeFixtures.now.addingTimeInterval(-minutes * 60))
        let signer = MockSigner(address: TradeFixtures.wallet)
        let model = TradeModel(symbol: "ETH", price: 1643.9, api: StubSwapAPI(), receipts: FakeReceipts(),
                               authenticator: FakeAuthenticator(), nonces: FakeNonces(), hold: MemorySendHoldStore(), now: { clock.now },
                               signer: { signer }, balanceReader: nil)
        model.accountAddress = { nil }
        model.priceSource = { _ in
            source.reads += 1
            return source.works ? 1643.9 : nil
        }
        model.usdText = "5"
        return (model, clock)
    }

    /// Runs the sheet's poll loop with the clock moving 20 s per tick until the fixtures' "now".
    private func keepOpen(_ model: TradeModel, _ clock: Clock) async {
        await model.keepPriceFresh(sleep: { d in
            let next = clock.now.addingTimeInterval(TimeInterval(d.components.seconds))
            if next > TradeFixtures.now { clock.now = TradeFixtures.now; throw Stop() }
            clock.now = next
        }, isActive: { true })
    }

    @Test(arguments: [6.0, 12.0])
    func aSheetOpenLongWithAWorkingSourcePassesTheFreshnessCheck(minutes: Double) async {
        let source = Source()
        let (model, clock) = sheet(openFor: minutes, source: source)
        await keepOpen(model, clock)
        #expect(source.reads >= Int(minutes * 3))
        #expect(model.priceAt.map { clock.now.timeIntervalSince($0) <= 20 } == true)
        await model.review()
        #expect(model.stage == .review, "stage \(model.stage)")
    }

    /// What 486da44 did: no poll, the stamp is the sheet's opening, so the guard refuses.
    @Test func withoutThePollTheSameSheetRefuses() async {
        let source = Source()
        let (model, clock) = sheet(openFor: 6, source: source)
        clock.now = TradeFixtures.now
        await model.review()
        #expect(model.needsFreshPrice)
    }

    @Test func aFailingSourceRefusesWithTheMessageAndRecoversInOneAction() async {
        let source = Source()
        source.works = false
        let (model, clock) = sheet(openFor: 12, source: source)
        await keepOpen(model, clock)
        await model.review()
        #expect(model.needsFreshPrice)
        guard case .problem(let sentence) = model.stage else { Issue.record("stage \(model.stage)"); return }
        #expect(sentence.hasPrefix(GuardRefusal.noFreshPrice.sentence))
        // The source is back; one tap re-reads and re-quotes with the amount as typed.
        source.works = true
        await model.getFreshPriceAndReview()
        #expect(model.stage == .review, "stage \(model.stage)")
        #expect(model.usdText == "5")
    }

    @Test func theDemoNeverReadsALivePrice() {
        let model = TradeModel(symbol: "ETH", price: 1643.9, isDemo: true, nonces: FakeNonces(), hold: MemorySendHoldStore(),
                               balanceReader: nil)
        #expect(model.priceSource == nil)
    }
}
#endif
