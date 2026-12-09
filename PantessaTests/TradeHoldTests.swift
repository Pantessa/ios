import Foundation
import Testing
@testable import Pantessa

// 2026-12-01: the trade sheet's hold after an unseen outcome, shared with Send
// (`Wallet/Guard/SendHold.swift`). No network, no real key, nothing signed, and no
// `UserDefaults.standard`: `FakeNonces` and a `MemorySendHoldStore` everywhere.

// MARK: - Fakes, shared with the Send tests (WalletTabTests.swift)

/// The wallet's transaction counts without a node. `counts = nil`: no node answers.
struct FakeNonces: NonceSource {
    final class Box: @unchecked Sendable { var counts: NonceCounts? = NonceCounts(mined: 7, pending: 7); var reads = 0 }
    let box = Box()
    func counts(_ address: String) async throws -> NonceCounts {
        box.reads += 1
        guard let counts = box.counts else { throw EvmRPCError.offline }
        return counts
    }
}

struct UnconfirmedReceipts: ReceiptSource {
    func receipt(for hash: String, timeout: Duration) async throws -> EvmReceipt { throw TwoSourceReceipts.Check.unconfirmed }
}

/// One answer per receipt asked for, in order; the last one repeats.
private struct ScriptedReceipts: ReceiptSource {
    enum Answer { case ok, unconfirmed }
    final class Box: @unchecked Sendable { var asked = 0 }
    let answers: [Answer]
    let box = Box()
    func receipt(for hash: String, timeout: Duration) async throws -> EvmReceipt {
        let answer = answers[min(box.asked, answers.count - 1)]
        box.asked += 1
        if answer == .unconfirmed { throw TwoSourceReceipts.Check.unconfirmed }
        return EvmReceipt(transactionHash: hash, succeeded: true, blockNumber: 1)
    }
}

/// A node that does not answer until the gate opens.
private struct GatedNonces: NonceSource {
    final class Box: @unchecked Sendable { var reads = 0 }
    let gate = Fix2Gate()
    let box = Box()
    var answer = NonceCounts(mined: 7, pending: 7)
    func counts(_ address: String) async throws -> NonceCounts {
        box.reads += 1
        await gate.wait()
        return answer
    }
}

private struct HoldBalances: TransferBalanceSource {
    static let rich = TransferBalances(token: 12_500_000, eth: 4_213_000_000_000_000)
    func balances(of address: String, token: PinnedBase.Token) async throws -> TransferBalances { Self.rich }
}

private let me = TradeFixtures.wallet
private let friend = "0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed"

private func freshSwap() throws -> SwapRefreshResponse {
    let swap = try TradeFixtures.build(TradeFixtures.usdcToEth).steps[1].tx.data!
    return try SwapWire.refresh(Data(TradeFixtures.refreshSwap(data: swap).utf8))
}

// MARK: - The executor leaves the marker

@MainActor @Suite struct SwapHoldTests {
    private let hold = MemorySendHoldStore()
    private let nonces = FakeNonces()

    /// One step (sell ETH) by default; `twoSteps` is approve, then swap (buy ETH with USDC).
    private func executor(twoSteps: Bool = false, signer: WalletSigner = MockSigner(address: me), api: StubSwapAPI = StubSwapAPI(),
                          receipts: ReceiptSource = FakeReceipts(succeeded: [true]), auth: FakeAuthenticator = FakeAuthenticator(),
                          nonces other: NonceSource? = nil) throws -> SwapExecutor {
        SwapExecutor(build: try TradeFixtures.build(twoSteps ? TradeFixtures.usdcToEth : TradeFixtures.ethToUsdc),
                     intent: twoSteps ? TradeFixtures.usdcIntent : TradeFixtures.ethIntent, signer: signer, api: api,
                     receipts: receipts, authenticator: auth, nonces: other ?? nonces, hold: hold,
                     now: { TradeFixtures.now }, sleep: { _ in })
    }

    private func failure(_ x: SwapExecutor) -> TradeFailure? {
        if case .failed(let failure) = x.phase { return failure }
        return nil
    }

    @Test func aCleanSwapLeavesNoMarker() async throws {
        let one = try executor()
        await one.confirm()
        guard case .done = one.phase else { Issue.record("phase \(one.phase)"); return }
        #expect(hold.marker == nil)

        let api = StubSwapAPI()
        api.refreshes = [.success(try freshSwap())]
        let two = try executor(twoSteps: true, api: api)
        await two.confirm()
        await two.confirm()
        guard case .done = two.phase else { Issue.record("phase \(two.phase)"); return }
        #expect(hold.marker == nil)
        // The wallet's number was read once before each of the three sends.
        #expect(nonces.box.reads == 3)
    }

    /// A swap Base rejected is seen: the money sentence is certain, so nothing is held.
    @Test func aRevertedSwapLeavesNoMarker() async throws {
        let x = try executor(receipts: FakeReceipts(succeeded: [false]))
        await x.confirm()
        #expect(failure(x)?.what == "The network rejected the swap.")
        #expect(hold.marker == nil)
    }

    @Test func nothingSentLeavesNoMarker() async throws {
        let closed = MockSigner(address: me)
        let a = try executor(signer: closed, auth: FakeAuthenticator(result: .cancelled))
        await a.confirm()
        #expect(a.phase == .ready(0))
        let noPasscode = MockSigner(address: me)
        let b = try executor(signer: noPasscode, auth: FakeAuthenticator(result: .unavailable))
        await b.confirm()
        #expect(failure(b)?.money == "Nothing was sent.")
        #expect(closed.sent.isEmpty && noPasscode.sent.isEmpty)
        #expect(hold.marker == nil)
    }

    /// `outcomeUnknown`: the signer was called and then threw.
    @Test func aSwapWhoseAnswerIsLostLeavesTheMarker() async throws {
        let x = try executor(signer: ThrowAfterBroadcastSigner())
        await x.confirm()
        #expect(x.outcomeUnknown)
        #expect(failure(x)?.what == SwapExecutor.unknownWhat)
        #expect(hold.marker == SendHoldMarker(address: me, nonce: 7, at: TradeFixtures.now))
    }

    /// An approval is a transaction too: lost, it holds the next one the same way.
    @Test func anApprovalWhoseAnswerIsLostLeavesTheMarker() async throws {
        let x = try executor(twoSteps: true, signer: ThrowAfterBroadcastSigner())
        await x.confirm()
        #expect(failure(x)?.what == "We could not confirm whether your approval was sent.")
        #expect(hold.marker == SendHoldMarker(address: me, nonce: 7, at: TradeFixtures.now))
    }

    /// The two nodes disagree, or the second never answers.
    @Test func anUnconfirmedReceiptLeavesTheMarker() async throws {
        let x = try executor(receipts: UnconfirmedReceipts())
        await x.confirm()
        #expect(failure(x)?.what == "We could not confirm what happened.")
        #expect(failure(x)?.hash != nil)
        #expect(hold.marker == SendHoldMarker(address: me, nonce: 7, at: TradeFixtures.now))
    }

    /// Sent, but no receipt in time.
    @Test func aReceiptTheAppCouldNotSeeLeavesTheMarker() async throws {
        var late = FakeReceipts(succeeded: [true])
        late.timeout = true
        let x = try executor(receipts: late)
        await x.confirm()
        #expect(failure(x)?.what == "The swap was sent but the app could not see it confirm.")
        #expect(hold.marker == SendHoldMarker(address: me, nonce: 7, at: TradeFixtures.now))
    }

    /// Changed on purpose 2026-12-01 (security.md M2; was `withNoNodeToAskTheMarkerHasNoNumber`,
    /// which expected the swap to go out with a marker that had no number): with no node
    /// to ask, the transaction has no number, so nothing is sent and nothing is held.
    @Test func withNoNodeToAskNothingIsSent() async throws {
        nonces.box.counts = nil
        let signer = ThrowAfterBroadcastSigner()
        let x = try executor(signer: signer)
        await x.confirm()
        #expect(signer.broadcast.isEmpty)
        #expect(failure(x) == TradeFailure(what: SendHold.noNumberSentence, money: "Nothing was sent."))
        #expect(hold.marker == nil)
    }

    /// The marker carries the number of the transaction that was lost, not the first one's.
    @Test func theNumberIsReadAgainBeforeTheSwap() async throws {
        let api = StubSwapAPI()
        api.refreshes = [.success(try freshSwap())]
        let x = try executor(twoSteps: true, api: api, receipts: ScriptedReceipts(answers: [.ok, .unconfirmed]))
        await x.confirm()                       // the approval, number 7, confirmed
        #expect(x.phase == .ready(1))
        #expect(hold.marker == nil)
        nonces.box.counts = NonceCounts(mined: 8, pending: 8)
        await x.confirm()                       // the swap, number 8, not confirmed
        #expect(nonces.box.reads == 2)
        #expect(hold.marker == SendHoldMarker(address: me, nonce: 8, at: TradeFixtures.now))
    }

    /// Close pressed while Base is being asked: the trade stops there and nothing is sent.
    @Test func stoppingWhileBaseIsAskedSendsNothing() async throws {
        let gated = GatedNonces()
        let signer = MockSigner(address: me)
        let x = try executor(signer: signer, nonces: gated)
        let confirm = Task { await x.confirm() }
        while gated.box.reads < 1 { await Task.yield() }
        #expect(x.phase == .working(0, .checking))
        x.cancel()
        await gated.gate.release()
        await confirm.value
        #expect(x.phase == .failed(TradeFailure(what: "You stopped the trade.", money: "Nothing was sent.")))
        #expect(signer.sent.isEmpty)
        #expect(hold.marker == nil)
    }
}

// MARK: - The sheet reads the marker

@MainActor @Suite struct TradeSheetHoldTests {
    final class Clock: @unchecked Sendable { var now = TradeFixtures.now }
    private let clock = Clock()
    private let hold = MemorySendHoldStore()
    private let nonces = FakeNonces()

    /// A new sheet on the same phone: its own model, the same marker and the same nodes.
    private func sheet(signer: WalletSigner = MockSigner(address: me), api: StubSwapAPI = StubSwapAPI()) -> TradeModel {
        let model = TradeModel(symbol: "ETH", price: 1643.9, api: api, receipts: FakeReceipts(succeeded: [true]),
                               authenticator: FakeAuthenticator(), nonces: nonces, hold: hold, now: { [clock] in clock.now },
                               signer: { signer }, balanceReader: nil)
        model.accountAddress = { nil }
        model.priceSource = nil
        model.usdText = "5"
        return model
    }

    private var marker: SendHoldMarker { SendHoldMarker(address: me, nonce: 7, at: TradeFixtures.now) }

    /// The wording both sheets show. It names neither a send nor a swap: it may have been either.
    @Test func theSentencesReadForASendAndASwap() {
        #expect(SendHold.waitSentence == "Your last transaction from this wallet may still be on its way. Wait a minute, then try again.")
        #expect(SendHold.wentOutSentence == "Your last transaction from this wallet did go out. Look at Activity on the Wallet tab before you send or trade again.")
    }

    @Test func reviewIsHeldWhileTheLastTransactionIsPending() async {
        let model = sheet()
        hold.marker = marker
        nonces.box.counts = NonceCounts(mined: 7, pending: 8)
        await model.review()
        #expect(model.stage == .problem(SendHold.waitSentence))
        #expect(model.build == nil)
        #expect(hold.marker == marker)
        // Back and Review again: still held, however long it stays pending.
        model.backToEntry()
        clock.now += 250
        await model.review()
        #expect(model.stage == .problem(SendHold.waitSentence))
        // Nothing can be signed from here.
        model.startSigning()
        #expect(model.executor == nil)
    }

    @Test func aMinedTransactionIsSaidOnceThenReviewOpens() async {
        let model = sheet()
        hold.marker = marker
        nonces.box.counts = NonceCounts(mined: 8, pending: 8)
        await model.review()
        guard case .problem(let sentence) = model.stage else { Issue.record("stage \(model.stage)"); return }
        #expect(sentence == SendHold.wentOutSentence)
        #expect(sentence.contains("did go out"))
        #expect(hold.marker == nil)
        model.backToEntry()
        await model.review()
        #expect(model.stage == .review)
    }

    @Test func theHoldClearsAfterTheSettleTime() async {
        let model = sheet()
        hold.marker = marker
        // The number is unused and nothing is pending: too soon to say it never went out.
        clock.now = TradeFixtures.now + 30
        await model.review()
        #expect(model.stage == .problem(SendHold.waitSentence))
        #expect(hold.marker == marker)
        model.backToEntry()
        clock.now = TradeFixtures.now + SendHold.settle
        await model.review()
        #expect(model.stage == .review)
        #expect(hold.marker == nil)
    }

    /// Changed on purpose 2026-12-01 (security.md M2; was `withNoNodeTheHoldRunsOnTime`,
    /// which expected a marker WITH a number to be dropped after ten minutes without
    /// asking Base): such a marker now holds until a node answers. Only a marker with no
    /// number (an older build's) still runs on time.
    @Test func withNoNodeAMarkerWithANumberHolds() async {
        let model = sheet()
        hold.marker = marker
        nonces.box.counts = nil
        clock.now = TradeFixtures.now + SendHold.blind - 1
        await model.review()
        #expect(model.stage == .problem(SendHold.waitSentence))
        #expect(hold.marker == marker)
        clock.now = TradeFixtures.now + SendHold.blind
        await model.review()
        #expect(model.stage == .problem(SendHold.waitSentence))
        #expect(hold.marker == marker)

        let blind = SendHoldMarker(address: me, nonce: nil, at: TradeFixtures.now)
        hold.marker = blind
        clock.now = TradeFixtures.now + SendHold.blind - 1
        await model.review()
        #expect(model.stage == .problem(SendHold.waitSentence))
        clock.now = TradeFixtures.now + SendHold.blind
        await model.review()
        #expect(hold.marker == nil)
        #expect(model.stage != .problem(SendHold.waitSentence))
    }

    @Test func anotherWalletsMarkerHoldsNothing() async {
        let model = sheet()
        let other = SendHoldMarker(address: friend, nonce: 7, at: TradeFixtures.now)
        hold.marker = other
        nonces.box.counts = NonceCounts(mined: 7, pending: 8)
        await model.review()
        #expect(model.stage == .review)
        #expect(hold.marker == other)
        #expect(nonces.box.reads == 0)
    }

    /// A marker that appears after the review was shown stops Continue; no executor is made.
    @Test func aMarkerLeftAfterTheReviewStopsContinue() async {
        let model = sheet()
        await model.review()
        #expect(model.stage == .review)
        hold.marker = marker
        model.startSigning()
        #expect(model.stage == .problem(SendHold.waitSentence))
        #expect(model.executor == nil)
        #expect(hold.marker == marker)
    }

    /// The gap this closes: the answer is lost, the sheet is closed, a new one is opened.
    @Test func aLostSwapHoldsTheNextTradeSheet() async {
        let lost = ThrowAfterBroadcastSigner()
        let first = sheet(signer: lost)
        await first.review()
        first.startSigning()
        await first.executor?.confirm()
        #expect(lost.broadcast.count == 1)
        #expect(hold.marker == marker)

        // Base now knows of one more transaction than is mined.
        nonces.box.counts = NonceCounts(mined: 7, pending: 8)
        let signer = MockSigner(address: me)
        let second = sheet(signer: signer)
        await second.review()
        #expect(second.stage == .problem(SendHold.waitSentence))
        second.startSigning()
        #expect(second.executor == nil)
        #expect(signer.sent.isEmpty)
    }

    /// One marker for the phone: a held swap also holds Send.
    @Test func aHeldSwapAlsoHoldsSend() async {
        let first = sheet(signer: ThrowAfterBroadcastSigner())
        await first.review()
        first.startSigning()
        await first.executor?.confirm()
        nonces.box.counts = NonceCounts(mined: 7, pending: 8)

        let signer = MockSigner(address: me)
        let send = SendModel(signer: { signer }, balances: HoldBalances(), receipts: FakeReceipts(succeeded: [true]),
                             authenticator: FakeAuthenticator(), nonces: nonces, hold: hold, now: { [clock] in clock.now },
                             decimalMark: ".")
        send.accountAddress = { nil }
        send.amountText = "5"
        send.recipientText = friend
        await send.review()
        #expect(send.stage == .entry)
        #expect(send.problem == SendHold.waitSentence)
        #expect(send.executor == nil)
    }

    /// And the reverse: a send whose answer was lost holds the trade sheet.
    @Test func aHeldSendAlsoHoldsATrade() async throws {
        let intent = TransferIntent(token: "USDC", amountHuman: "5", to: friend, from: me)
        let reading = try TransferGuard(wallet: me).verify(intent, balances: HoldBalances.rich)
        let send = SendExecutor(intent: intent, reading: reading, signer: ThrowAfterBroadcastSigner(), balances: HoldBalances(),
                                receipts: FakeReceipts(succeeded: [true]), authenticator: FakeAuthenticator(),
                                nonces: nonces, hold: hold, now: { TradeFixtures.now })
        await send.confirm()
        #expect(hold.marker == marker)

        nonces.box.counts = NonceCounts(mined: 7, pending: 8)
        let signer = MockSigner(address: me)
        let model = sheet(signer: signer)
        await model.review()
        #expect(model.stage == .problem(SendHold.waitSentence))
        #expect(signer.sent.isEmpty)
    }

    /// A marker replaced while Base was being asked is not judged by the old answer.
    @Test func aNewerMarkerIsNotClearedByAnOlderAnswer() async {
        let older = SendHoldMarker(address: me, nonce: 6, at: TradeFixtures.now)   // 7 mined: it went out
        let newer = SendHoldMarker(address: me, nonce: 7, at: TradeFixtures.now + 5)
        hold.marker = older
        let gated = GatedNonces()
        let store = hold
        let asking = Task { await SendHold.sentence(for: me, store: store, nonces: gated, now: { TradeFixtures.now + 6 }) }
        while gated.box.reads < 1 { await Task.yield() }
        hold.marker = newer
        await gated.gate.release()
        #expect(await asking.value == SendHold.waitSentence)
        #expect(hold.marker == newer)
    }
}
