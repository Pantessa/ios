import Foundation
import Testing
@testable import Pantessa

// Lane fix (squad ios-act, 2026-12-01): security.md H1, M1, M2 and the cheap LOWs, each
// as a test that failed on 197b6de and passes with the fix. No network, no real key,
// nothing signed, no `UserDefaults.standard`.

// MARK: - Fakes

/// A signer whose answer does not come until the gate opens: the app "ended mid-send".
final class GatedSigner: WalletSigner, @unchecked Sendable {
    var address: String? = TradeFixtures.wallet
    let gate = Fix2Gate()
    private(set) var asked: [EvmTx] = []
    private(set) var nonces: [Int?] = []
    func signMessage(_ text: String) async throws -> String { "0x" }
    func send(_ tx: EvmTx, permit: SendPermit?, nonce: Int?) async throws -> String {
        try SendFloor.check(tx, permit: permit)
        asked.append(tx)
        nonces.append(nonce)
        await gate.wait()
        return "0x" + String(repeating: "ab", count: 32)
    }
}

/// A wallet that refuses before anything leaves the phone.
final class RefusingSigner: WalletSigner, @unchecked Sendable {
    var address: String? = TradeFixtures.wallet
    func signMessage(_ text: String) async throws -> String { "0x" }
    func send(_ tx: EvmTx, permit: SendPermit?, nonce: Int?) async throws -> String { throw SendRefusal.permitExpired }
}

/// Counts how often Face ID was asked for.
struct Fix3Authenticator: DeviceAuthenticator {
    final class Box: @unchecked Sendable { var asked = 0 }
    let box = Box()
    func authenticate(reason: String) async throws { box.asked += 1 }
}

private struct RichBalances: TransferBalanceSource {
    static let rich = TransferBalances(token: 12_500_000, eth: 4_213_000_000_000_000)
    func balances(of address: String, token: PinnedBase.Token) async throws -> TransferBalances { Self.rich }
}

private let me = TradeFixtures.wallet
private let friend = "0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed"
private let okHash = "0x" + String(repeating: "ab", count: 32)

@MainActor
private struct Bench {
    let hold = MemorySendHoldStore()
    let nonces = FakeNonces()
    let auth = Fix3Authenticator()

    func send(signer: WalletSigner, receipts: ReceiptSource = FakeReceipts(succeeded: [true])) throws -> SendExecutor {
        let intent = TransferIntent(token: "USDC", amountHuman: "5", to: friend, from: me)
        let reading = try TransferGuard(wallet: me).verify(intent, balances: RichBalances.rich)
        return SendExecutor(intent: intent, reading: reading, signer: signer, balances: RichBalances(), receipts: receipts,
                            authenticator: auth, nonces: nonces, hold: hold, now: { TradeFixtures.now })
    }

    func sendSheet(signer: WalletSigner = MockSigner(address: me)) -> SendModel {
        let model = SendModel(signer: { signer }, balances: RichBalances(), receipts: FakeReceipts(succeeded: [true]),
                              authenticator: auth, nonces: nonces, hold: hold, now: { TradeFixtures.now }, decimalMark: ".")
        model.accountAddress = { nil }
        model.amountText = "5"
        model.recipientText = friend
        return model
    }

    func swap(twoSteps: Bool = false, signer: WalletSigner, api: StubSwapAPI = StubSwapAPI(),
              receipts: ReceiptSource = FakeReceipts(succeeded: [true])) throws -> SwapExecutor {
        SwapExecutor(build: try TradeFixtures.build(twoSteps ? TradeFixtures.usdcToEth : TradeFixtures.ethToUsdc),
                     intent: twoSteps ? TradeFixtures.usdcIntent : TradeFixtures.ethIntent, signer: signer, api: api,
                     receipts: receipts, authenticator: auth, nonces: nonces, hold: hold,
                     now: { TradeFixtures.now }, sleep: { _ in })
    }

    func tradeSheet(signer: WalletSigner = MockSigner(address: me)) -> TradeModel {
        let model = TradeModel(symbol: "ETH", price: 1643.9, api: StubSwapAPI(), receipts: FakeReceipts(succeeded: [true]),
                               authenticator: auth, nonces: nonces, hold: hold, now: { TradeFixtures.now },
                               signer: { signer }, balanceReader: nil)
        model.accountAddress = { nil }
        model.priceSource = nil
        model.usdText = "5"
        return model
    }

    var marker: SendHoldMarker { SendHoldMarker(address: me, nonce: 7, at: TradeFixtures.now) }
}

// MARK: - H1: the marker is written before the wallet is asked

@MainActor @Suite struct InFlightMarkerTests {
    private let bench = Bench()

    /// The app can end at any moment after this point; the marker is already there.
    @Test func aSendInFlightHasLeftTheMarker() async throws {
        let signer = GatedSigner()
        let x = try bench.send(signer: signer)
        let confirm = Task { await x.confirm() }
        while signer.asked.isEmpty { await Task.yield() }
        #expect(bench.hold.marker == bench.marker)

        // "The app was ended and opened again": a new sheet on the same phone. Base knows
        // of one more transaction than is mined.
        bench.nonces.box.counts = NonceCounts(mined: 7, pending: 8)
        let again = bench.sendSheet()
        await again.review()
        #expect(again.stage == .entry)
        #expect(again.problem == SendHold.waitSentence)
        let trade = bench.tradeSheet()
        await trade.review()
        #expect(trade.stage == .problem(SendHold.waitSentence))

        // The outcome is seen after all: confirmed by two nodes, so the marker goes.
        await signer.gate.release()
        await confirm.value
        #expect(x.phase == .done(okHash))
        #expect(bench.hold.marker == nil)
    }

    @Test func aSwapInFlightHasLeftTheMarker() async throws {
        let signer = GatedSigner()
        let x = try bench.swap(signer: signer)
        let confirm = Task { await x.confirm() }
        while signer.asked.isEmpty { await Task.yield() }
        #expect(bench.hold.marker == bench.marker)

        bench.nonces.box.counts = NonceCounts(mined: 7, pending: 8)
        let again = bench.tradeSheet()
        await again.review()
        #expect(again.stage == .problem(SendHold.waitSentence))
        let send = bench.sendSheet()
        await send.review()
        #expect(send.problem == SendHold.waitSentence)

        await signer.gate.release()
        await confirm.value
        #expect(x.phase == .done([okHash]))
        #expect(bench.hold.marker == nil)
    }

    /// An approval in flight is a transaction in flight.
    @Test func anApprovalInFlightHasLeftTheMarker() async throws {
        let signer = GatedSigner()
        let x = try bench.swap(twoSteps: true, signer: signer)
        let confirm = Task { await x.confirm() }
        while signer.asked.isEmpty { await Task.yield() }
        #expect(bench.hold.marker == bench.marker)
        await signer.gate.release()
        await confirm.value
    }

    /// The wallet refused before anything left the phone: that is a seen outcome.
    @Test func aRefusalByTheWalletClearsTheMarker() async throws {
        let send = try bench.send(signer: RefusingSigner())
        await send.confirm()
        guard case .failed(let failure) = send.phase else { Issue.record("phase \(send.phase)"); return }
        #expect(failure.money == SendExecutor.nothingSent)
        #expect(bench.hold.marker == nil)

        let swap = try bench.swap(signer: RefusingSigner())
        await swap.confirm()
        guard case .failed(let trade) = swap.phase else { Issue.record("phase \(swap.phase)"); return }
        #expect(trade.money == "Nothing was sent.")
        #expect(bench.hold.marker == nil)
    }

    /// Base rejected it, and two nodes say so: seen, so nothing is held.
    @Test func aRejectedTransactionClearsTheMarker() async throws {
        let send = try bench.send(signer: MockSigner(address: me), receipts: FakeReceipts(succeeded: [false]))
        await send.confirm()
        #expect(bench.hold.marker == nil)
        let swap = try bench.swap(signer: MockSigner(address: me), receipts: FakeReceipts(succeeded: [false]))
        await swap.confirm()
        #expect(bench.hold.marker == nil)
    }

    /// An outcome nobody saw keeps the marker that was written before the send.
    @Test func anUnseenOutcomeKeepsTheMarker() async throws {
        let lost = try bench.send(signer: ThrowAfterBroadcastSigner())
        await lost.confirm()
        #expect(bench.hold.marker == bench.marker)
        bench.hold.marker = nil
        let unconfirmed = try bench.swap(signer: MockSigner(address: me), receipts: UnconfirmedReceipts())
        await unconfirmed.confirm()
        #expect(bench.hold.marker == bench.marker)
    }
}

// MARK: - M2: one number, and a hold that is not dropped on time alone

@MainActor @Suite struct OneNumberTests {
    private let bench = Bench()

    /// A marker that has a number is never dropped while no node can be asked.
    @Test func noNodeNeverClearsAMarkerThatHasANumber() {
        let marker = bench.marker
        for seconds: TimeInterval in [0, 599, 601, 86_400, 30 * 86_400] {
            #expect(SendHold.verdict(marker, counts: nil, now: marker.at + seconds) == .wait)
        }
        // A marker with no number (written by an older build) still runs on time: there is nothing to ask about.
        let blind = SendHoldMarker(address: me, nonce: nil, at: marker.at)
        #expect(SendHold.verdict(blind, counts: nil, now: marker.at + 599) == .wait)
        #expect(SendHold.verdict(blind, counts: nil, now: marker.at + 600) == .clear)
    }

    /// The number cannot be read: nothing is sent, Face ID is not asked, the person may try again.
    @Test func aSendWithNoNumberIsNotSent() async throws {
        bench.nonces.box.counts = nil
        let signer = MockSigner(address: me)
        let x = try bench.send(signer: signer)
        await x.confirm()
        guard case .failed(let failure) = x.phase else { Issue.record("phase \(x.phase)"); return }
        #expect(failure.money == SendExecutor.nothingSent)
        #expect(failure.canRetry)
        #expect(signer.sent.isEmpty)
        #expect(bench.auth.box.asked == 0)
        #expect(bench.hold.marker == nil)
        #expect(!x.handedToSigner)
        // A node answers: the same review can be confirmed.
        bench.nonces.box.counts = NonceCounts(mined: 7, pending: 7)
        x.tryAgain()
        await x.confirm()
        #expect(x.phase == .done(okHash))
    }

    @Test func aSwapWithNoNumberIsNotSent() async throws {
        bench.nonces.box.counts = nil
        let signer = MockSigner(address: me)
        let x = try bench.swap(signer: signer)
        await x.confirm()
        guard case .failed(let failure) = x.phase else { Issue.record("phase \(x.phase)"); return }
        #expect(failure.money == "Nothing was sent.")
        #expect(signer.sent.isEmpty)
        #expect(bench.auth.box.asked == 0)
        #expect(bench.hold.marker == nil)
        #expect(!x.swapSent && !x.outcomeUnknown)
    }
}

// MARK: - LOW

@MainActor @Suite struct Fix3LowTests {
    private let bench = Bench()

    /// L3: an approval that was sent and not seen to confirm is not "stopped" by Close.
    @Test func closeDoesNotRewriteAnApprovalNobodySawConfirm() async throws {
        let x = try bench.swap(twoSteps: true, signer: MockSigner(address: me), receipts: UnconfirmedReceipts())
        await x.confirm()
        let before = x.phase
        guard case .failed(let failure) = before else { Issue.record("phase \(before)"); return }
        #expect(failure.what == "We could not confirm what happened.")
        x.cancel()
        #expect(x.phase == before)
        #expect(x.outcomeUnknown)
        await x.confirm(); await x.refreshSwap()
        #expect(x.phase == before)
    }

    /// L2: a marker left by another flow since this review was shown stops Confirm.
    @Test func aMarkerLeftAfterTheSendReviewStopsConfirm() async throws {
        let signer = MockSigner(address: me)
        let x = try bench.send(signer: signer)
        bench.hold.marker = bench.marker
        #expect(!x.claim())
        await x.confirm()
        #expect(signer.sent.isEmpty)
        #expect(bench.auth.box.asked == 0)
        guard case .failed(let failure) = x.phase else { Issue.record("phase \(x.phase)"); return }
        #expect(failure.what == SendHold.waitSentence)
        #expect(!failure.canRetry)
        #expect(bench.hold.marker == bench.marker)
        // Another wallet's marker stops nothing.
        bench.hold.marker = SendHoldMarker(address: friend, nonce: 7, at: TradeFixtures.now)
        let other = try bench.send(signer: signer)
        #expect(other.claim())
    }

    /// L11: a count from a node is plain hex or it is nothing.
    @Test func aNodesNumberIsPlainHex() {
        #expect(EvmRPC.int("0x7") == 7)
        #expect(EvmRPC.int("0x1F") == 31)
        #expect(EvmRPC.int("0x") == 0)
        #expect(EvmRPC.int("0x-1") == nil)
        #expect(EvmRPC.int("0x+1") == nil)
        #expect(EvmRPC.int("-0x1") == nil)
        #expect(EvmRPC.int("0x １") == nil)
        #expect(EvmRPC.int("0x１") == nil)
        #expect(EvmRPC.int("0x" + String(repeating: "f", count: 40)) == nil)
    }
}

// MARK: - M2: the number in the marker is the number the transaction carries

@MainActor @Suite struct NumberCarriedTests {
    private let bench = Bench()

    @Test func theSignerIsHandedTheMarkersNumber() async throws {
        bench.nonces.box.counts = NonceCounts(mined: 11, pending: 12)
        let signer = GatedSigner()
        let send = try bench.send(signer: signer)
        let confirm = Task { await send.confirm() }
        while signer.asked.isEmpty { await Task.yield() }
        #expect(bench.hold.marker?.nonce == 12)
        #expect(signer.nonces == [12])
        await signer.gate.release()
        await confirm.value

        let lost = ThrowAfterBroadcastSigner()
        let swap = try bench.swap(signer: lost)
        await swap.confirm()
        #expect(lost.nonces == [12])
        #expect(bench.hold.marker?.nonce == 12)
    }

    /// Sequence 3: the approval was mined at 7 and the node's count is a block behind.
    /// The swap still carries 8, and 8 is what the marker says.
    @Test func afterAnApprovalTheSwapCarriesTheNextNumberEvenWhenTheNodeIsBehind() async throws {
        let api = StubSwapAPI()
        let swapData = try TradeFixtures.build(TradeFixtures.usdcToEth).steps[1].tx.data!
        api.refreshes = [.success(try SwapWire.refresh(Data(TradeFixtures.refreshSwap(data: swapData).utf8)))]
        let signer = MockSigner(address: me)
        let x = try bench.swap(twoSteps: true, signer: signer, api: api, receipts: FakeReceipts(succeeded: [true, true]))
        await x.confirm()
        #expect(x.phase == .ready(1))
        // The fake node still says 7.
        await x.confirm()
        #expect(signer.sentNonces == [7, 8])
        guard case .done = x.phase else { Issue.record("phase \(x.phase)"); return }
    }

    /// The real signer: the backend gets exactly the number named, and the permit's id as
    /// the idempotency key. Without a number it refuses before the backend is touched.
    @Test func theRealSignerNamesTheNumberAndNeverPicksOne() async throws {
        let backend = FakeBackend()
        let signer = BackendSigner(address: me, backend: backend, rpc: EvmRPC(endpoint: URL(string: "https://rpc.invalid.test")!))
        let intent = TransferIntent(token: "USDC", amountHuman: "5", to: friend, from: me)
        func permit() async throws -> SendPermit {
            try await SendGuard.issue(forTransfer: intent, verifier: TransferGuard(wallet: me), balances: RichBalances.rich,
                                      authenticator: FakeAuthenticator()).permit
        }
        let first = try await permit()
        _ = try await signer.send(first.tx, permit: first, nonce: 12)
        #expect(backend.sentNonces == [12])
        #expect(backend.sentKeys == [first.id.uuidString.lowercased()])

        let second = try await permit()
        await #expect(throws: SendRefusal.noNonce) { _ = try await signer.send(second.tx, permit: second, nonce: nil) }
        let third = try await permit()
        await #expect(throws: SendRefusal.noNonce) { _ = try await signer.send(third.tx, permit: third) }
        let fourth = try await permit()
        await #expect(throws: SendRefusal.noNonce) { _ = try await signer.send(fourth.tx, permit: fourth, nonce: -1) }
        #expect(backend.sends == 1)
    }
}

// MARK: - M2: a marker dropped as "never went out" pins the next transaction to its number

@MainActor @Suite struct ReleasedMarkerTests {
    private let bench = Bench()

    /// Sequence 1: the marker is dropped at two minutes ("unused, nothing pending"), the
    /// review sits on screen, the first transaction lands, then Confirm is pressed.
    @Test func aSendWhoseNumberMovedOnAfterTheHoldWasDroppedIsStopped() async throws {
        bench.hold.marker = bench.marker
        let sheet = bench.sendSheet()
        // Two minutes on, the number is unused and nothing is pending: Review opens.
        let later = TradeFixtures.now + SendHold.settle
        #expect(await SendHold.sentence(for: me, store: bench.hold, nonces: bench.nonces, now: { later }) == nil)
        #expect(bench.hold.marker == nil)
        #expect(bench.hold.released == bench.marker)
        await sheet.review()
        #expect(sheet.stage == .review)

        // The first transaction lands while the review is on screen.
        bench.nonces.box.counts = NonceCounts(mined: 8, pending: 8)
        let signer = try #require(sheet.signer as? MockSigner)
        await sheet.executor?.confirm()
        guard case .failed(let failure) = sheet.executor?.phase else { Issue.record("phase \(String(describing: sheet.executor?.phase))"); return }
        #expect(failure.what == SendHold.wentOutSentence)
        #expect(failure.money == SendHold.notNow)
        #expect(!failure.canRetry)
        #expect(signer.sent.isEmpty)
        #expect(bench.auth.box.asked == 0)
        // Said once: the next review is clear.
        #expect(bench.hold.released == nil)
    }

    @Test func aSwapWhoseNumberMovedOnAfterTheHoldWasDroppedIsStopped() async throws {
        bench.hold.released = bench.marker
        bench.nonces.box.counts = NonceCounts(mined: 7, pending: 8)   // it showed up after all
        let signer = MockSigner(address: me)
        let x = try bench.swap(signer: signer)
        await x.confirm()
        #expect(x.phase == .failed(TradeFailure(what: SendHold.waitSentence, money: SendHold.notNow)))
        #expect(signer.sent.isEmpty)
        #expect(bench.auth.box.asked == 0)
        #expect(bench.hold.released == bench.marker)

        bench.nonces.box.counts = NonceCounts(mined: 8, pending: 8)   // and was mined
        let y = try bench.swap(signer: signer)
        await y.confirm()
        #expect(y.phase == .failed(TradeFailure(what: SendHold.wentOutSentence, money: SendHold.notNow)))
        #expect(signer.sent.isEmpty)
        #expect(bench.hold.released == nil)
    }

    /// The number is still free: the next transaction takes exactly it, so the earlier
    /// one can never land after it. Once a receipt is seen the released marker goes.
    @Test func theNextTransactionTakesTheReleasedNumber() async throws {
        bench.hold.released = bench.marker
        let signer = MockSigner(address: me)
        let x = try bench.send(signer: signer)
        await x.confirm()
        #expect(x.phase == .done(okHash))
        #expect(signer.sentNonces == [7])
        #expect(bench.hold.marker == nil)
        #expect(bench.hold.released == nil)
    }

    /// The wallet refused: nothing took the number, so it stays pinned.
    @Test func aRefusalKeepsTheReleasedNumber() async throws {
        bench.hold.released = bench.marker
        let x = try bench.send(signer: RefusingSigner())
        await x.confirm()
        #expect(bench.hold.marker == nil)
        #expect(bench.hold.released == bench.marker)
    }

    /// Review says "did go out" once when the released number turns out used.
    @Test func reviewSaysAReleasedNumberWentOut() async {
        bench.hold.released = bench.marker
        bench.nonces.box.counts = NonceCounts(mined: 8, pending: 8)
        let sheet = bench.tradeSheet()
        await sheet.review()
        #expect(sheet.stage == .problem(SendHold.wentOutSentence))
        #expect(bench.hold.released == nil)
        sheet.backToEntry()
        await sheet.review()
        #expect(sheet.stage == .review)
    }

    @Test func releasedVerdicts() {
        let pin = bench.marker
        func verdict(_ mined: Int, _ pending: Int, after seconds: TimeInterval = 0) -> SendHold.Verdict {
            SendHold.verdict(released: pin, counts: NonceCounts(mined: mined, pending: pending), now: pin.at + seconds)
        }
        #expect(verdict(7, 7) == .clear)
        #expect(verdict(7, 7, after: 10 * 86_400) == .clear)
        #expect(verdict(8, 8) == .wentOut)
        #expect(verdict(7, 8) == .wait)
        #expect(verdict(6, 6) == .wait)                       // the count fell below it
        #expect(verdict(6, 6, after: SendHold.forget - 1) == .wait)
        #expect(verdict(6, 6, after: SendHold.forget) == .clear)
    }

    /// Another wallet's released marker pins nothing here.
    @Test func anotherWalletsReleasedMarkerPinsNothing() async throws {
        bench.hold.released = SendHoldMarker(address: friend, nonce: 3, at: TradeFixtures.now)
        let signer = MockSigner(address: me)
        let x = try bench.send(signer: signer)
        await x.confirm()
        #expect(x.phase == .done(okHash))
        #expect(bench.hold.released?.address == friend)
    }

    @Test func theReleasedMarkerSurvivesInUserDefaults() {
        let suite = "fix3.released.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        DefaultsSendHoldStore(defaults: defaults).released = bench.marker
        #expect(DefaultsSendHoldStore(defaults: defaults).released == bench.marker)
        #expect(DefaultsSendHoldStore(defaults: defaults).marker == nil)
        DefaultsSendHoldStore(defaults: defaults).released = nil
        #expect(DefaultsSendHoldStore(defaults: defaults).released == nil)
    }
}

// MARK: - M1: the swap executor says when it is busy

@MainActor @Suite struct SwapBusyTests {
    private let bench = Bench()

    @Test func busyFromConfirmUntilATerminalPhase() async throws {
        let signer = GatedSigner()
        let x = try bench.swap(signer: signer)
        #expect(!x.isBusy)
        #expect(x.claim())
        #expect(x.isBusy)                 // from the instant Confirm is pressed
        #expect(!x.claim())               // a second press in the same moment
        let run = Task { await x.run() }
        while signer.asked.isEmpty { await Task.yield() }
        #expect(x.isBusy)                 // handed to the wallet
        x.cancel()                        // Close, if it could be pressed, stops nothing now
        #expect(x.isBusy)
        await signer.gate.release()
        await run.value
        #expect(x.phase == .done([okHash]))
        #expect(!x.isBusy)
        #expect(signer.asked.count == 1)
    }

    @Test func notBusyWhileWaitingForThePerson() async throws {
        let x = try bench.swap(twoSteps: true, signer: MockSigner(address: me), receipts: UnconfirmedReceipts())
        #expect(!x.isBusy)                // ready: Close may leave
        await x.confirm()
        #expect(!x.isBusy)                // failed: Close may leave
    }

    /// The send sheet learns of a confirmed send from the model, not from a callback.
    @Test func theSendModelSaysWhenASendConfirmed() async throws {
        let sheet = bench.sendSheet()
        #expect(sheet.sentHash == nil)
        await sheet.review()
        #expect(sheet.sentHash == nil)
        await sheet.executor?.confirm()
        #expect(sheet.sentHash == okHash)

        let lost = bench.sendSheet(signer: ThrowAfterBroadcastSigner())
        bench.hold.marker = nil
        await lost.review()
        await lost.executor?.confirm()
        #expect(lost.sentHash == nil)
    }
}

// MARK: - L9: the trade sheet reads its amount strictly

@MainActor @Suite struct TradeAmountTests {
    private func model(_ text: String, mark: String = ".") -> TradeModel {
        let model = TradeModel(symbol: "ETH", price: 1643.9, api: StubSwapAPI(), receipts: FakeReceipts(succeeded: [true]),
                               authenticator: FakeAuthenticator(), nonces: FakeNonces(), hold: MemorySendHoldStore(),
                               now: { TradeFixtures.now }, signer: { MockSigner(address: me) }, balanceReader: nil, decimalMark: mark)
        model.priceSource = nil
        model.usdText = text
        return model
    }

    @Test func plainNumbersAreRead() {
        #expect(model("5").usd == 5)
        #expect(model("0.5").usd == Decimal(string: "0.5"))
        #expect(model(".5").usd == Decimal(string: "0.5"))
        #expect(model("5.").usd == 5)
        #expect(model(" 12.50 ").usd == Decimal(string: "12.5"))
    }

    /// Each of these was read as a number before: 1000, 5, 5, 2.
    @Test func looseNumbersAreRefused() {
        for text in ["1e3", "5abc", "+5", "-5", "2,50", "1,234", "5 0", "５", "٥", "0x5", "5..0", "."] {
            let m = model(text)
            #expect(m.usd == nil, "\(text)")
            #expect(!m.canReview, "\(text)")
            #expect(m.validation == "Enter an amount in dollars.", "\(text)")
        }
    }

    /// Where this iPhone's own decimal mark is a comma, one comma is the point.
    @Test func aCommaIsThePointOnlyWhereTheKeyboardTypesOne() {
        #expect(model("2,50", mark: ",").usd == Decimal(string: "2.5"))
        #expect(model("2,50", mark: ",").amountHuman == "2.5")
        #expect(model("1,234,5", mark: ",").usd == nil)
        #expect(model("1.234,5", mark: ",").usd == nil)
        #expect(model("2.50", mark: ",").usd == Decimal(string: "2.5"))
    }
}

// MARK: - N2: one answer to "is a send or a swap in flight?"

@MainActor @Suite struct WalletTrafficTests {
    private let bench = Bench()

    @Test func inFlightIsSaidForTheWholeApp() async throws {
        let signer = GatedSigner()
        let x = try bench.swap(signer: signer)
        let before = WalletTraffic.inFlight
        #expect(x.claim())
        #expect(WalletTraffic.isBusy)
        #expect(WalletTraffic.inFlight >= 1)
        let run = Task { await x.run() }
        while signer.asked.isEmpty { await Task.yield() }
        #expect(WalletTraffic.isBusy)
        await signer.gate.release()
        await run.value
        _ = before

        let sendSigner = GatedSigner()
        let send = try bench.send(signer: sendSigner)
        #expect(send.claim())
        #expect(WalletTraffic.isBusy)
        let sending = Task { await send.run() }
        while sendSigner.asked.isEmpty { await Task.yield() }
        #expect(WalletTraffic.isBusy)
        await sendSigner.gate.release()
        await sending.value
    }

    /// Begin and end balance: an executor that finishes gives back exactly what it took.
    @Test func theCountIsGivenBack() {
        let start = WalletTraffic.inFlight
        WalletTraffic.begin()
        #expect(WalletTraffic.inFlight == start + 1)
        WalletTraffic.end()
        #expect(WalletTraffic.inFlight == start)
    }
}

// MARK: - L11: a hash the wallet handed back is checked before it is linked or asked about

/// A wallet whose answer is not a transaction hash.
final class OddHashSigner: WalletSigner, @unchecked Sendable {
    var address: String? = TradeFixtures.wallet
    let answer: String
    private(set) var asked = 0
    init(_ answer: String) { self.answer = answer }
    func signMessage(_ text: String) async throws -> String { "0x" }
    func send(_ tx: EvmTx, permit: SendPermit?, nonce: Int?) async throws -> String {
        try SendFloor.check(tx, permit: permit)
        asked += 1
        return answer
    }
}

@MainActor @Suite struct HashShapeTests {
    private let bench = Bench()

    @Test func aHashIsZeroXAndSixtyFourHexDigits() {
        #expect(EvmRPC.isHash(okHash))
        #expect(EvmRPC.isHash("0x" + String(repeating: "AB", count: 32)))
        for bad in ["", "0x", "0xhash", String(repeating: "ab", count: 32), "0x" + String(repeating: "ab", count: 31),
                    "0x" + String(repeating: "ab", count: 33), "0x" + String(repeating: "zz", count: 32),
                    okHash + "/../../address/0x1", okHash + "?a=b", " " + okHash, "0x" + String(repeating: "ａｂ", count: 32)] {
            #expect(!EvmRPC.isHash(bad), "\(bad)")
        }
    }

    /// Something was handed to the wallet and what came back is not a hash: the outcome
    /// is unknown. No receipt is asked for it, no link is made from it, the marker stays.
    @Test func anAnswerThatIsNotAHashIsAnUnknownOutcome() async throws {
        let odd = OddHashSigner("0xhash/../../address/0x0000000000000000000000000000000000000001")
        let send = try bench.send(signer: odd, receipts: FakeReceipts(succeeded: [true]))
        await send.confirm()
        guard case .failed(let failure) = send.phase else { Issue.record("phase \(send.phase)"); return }
        #expect(failure.what == SendExecutor.unknownWhat)
        #expect(failure.hash == nil && failure.hashLink == nil)
        #expect(failure.walletLink?.absoluteString == "https://basescan.org/address/\(me)")
        #expect(bench.hold.marker == bench.marker)

        bench.hold.marker = nil
        let swap = try bench.swap(signer: OddHashSigner("not a hash"))
        await swap.confirm()
        guard case .failed(let trade) = swap.phase else { Issue.record("phase \(swap.phase)"); return }
        #expect(trade.what == SwapExecutor.unknownWhat)
        #expect(trade.hash == nil)
        #expect(swap.outcomeUnknown && swap.swapSent)
        #expect(swap.hashes.isEmpty)
        #expect(bench.hold.marker == bench.marker)
    }

    @Test func linksAreBuiltOnlyFromAHash() {
        #expect(EvmRPC.basescan(tx: okHash)?.absoluteString == "https://basescan.org/tx/\(okHash)")
        #expect(EvmRPC.basescan(tx: "0xhash") == nil)
        #expect(EvmRPC.basescan(tx: "x y") == nil)
        #expect(TradeFailure(what: "", money: "", hash: okHash).hashLink != nil)
        #expect(TradeFailure(what: "", money: "", hash: "nope").hashLink == nil)
    }
}

// MARK: - L12: a pasted payment code that names no network

@MainActor @Suite struct ScanNetworkTests {
    private let bench = Bench()

    @Test func whichCodesNameNoNetwork() {
        #expect(TransferGuard.scanNamesNoNetwork("ethereum:\(friend)"))
        #expect(TransferGuard.scanNamesNoNetwork("  ETHEREUM:\(friend)?value=1e18\n"))
        #expect(TransferGuard.scanNamesNoNetwork("ethereum:pay-\(friend)"))
        #expect(!TransferGuard.scanNamesNoNetwork("ethereum:\(friend)@8453"))
        #expect(!TransferGuard.scanNamesNoNetwork("ethereum:\(friend)@1"))
        #expect(!TransferGuard.scanNamesNoNetwork(friend))
        #expect(!TransferGuard.scanNamesNoNetwork(""))
        // An @ after the ? is not a network.
        #expect(TransferGuard.scanNamesNoNetwork("ethereum:\(friend)?label=a@8453"))
    }

    @Test func theFormSaysSoOnceAndForgetsOnAnEdit() {
        let sheet = bench.sendSheet()
        sheet.recipientText = ""
        sheet.takeRecipient("ethereum:\(friend)")
        #expect(sheet.recipientText == friend)
        #expect(sheet.note == "This code names no network. The app sends on Base.")
        #expect(sheet.problem == nil)
        // The same code pasted again still says it.
        sheet.takeRecipient("ethereum:\(friend)")
        #expect(sheet.note == TransferGuard.noNetworkNote)

        sheet.recipientText = friend + " "
        #expect(sheet.note == nil)

        // A code that names Base, or a bare address, says nothing.
        sheet.takeRecipient("ethereum:\(friend)@8453")
        #expect(sheet.recipientText == friend && sheet.note == nil)
        sheet.takeRecipient("ethereum:\(friend)")
        #expect(sheet.note != nil)
        sheet.takeRecipient(friend)
        #expect(sheet.note == nil)
        // A refused code leaves no note.
        sheet.takeRecipient("ethereum:\(friend)")
        sheet.takeRecipient("ethereum:\(friend)@1")
        #expect(sheet.problem == TransferRefusal.otherNetwork.sentence)
        #expect(sheet.note == nil)
    }
}
