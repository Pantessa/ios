import Foundation
import Testing
@testable import Pantessa

// Lane fix2 (squad app-transact, 2026-11-30): the verify lane's proofs B1 and B3,
// turned into tests that fail on 486da44 and pass with the fix.

/// Records the transaction as broadcast, then loses the answer.
final class ThrowAfterBroadcastSigner: WalletSigner, @unchecked Sendable {
    var address: String? = TradeFixtures.wallet
    private(set) var broadcast: [EvmTx] = []
    private(set) var nonces: [Int?] = []
    func signMessage(_ text: String) async throws -> String { "0x" }
    func send(_ tx: EvmTx, permit: SendPermit?, nonce: Int?) async throws -> String {
        try SendFloor.check(tx, permit: permit)
        broadcast.append(tx)
        nonces.append(nonce)
        throw URLError(.timedOut)
    }
}

actor Fix2Gate {
    private var open = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    func wait() async { if open { return }; await withCheckedContinuation { waiters.append($0) } }
    func release() { open = true; waiters.forEach { $0.resume() }; waiters = [] }
}

@MainActor @Suite struct Fix2ExecutorTests {
    private func exec(_ build: SwapBuild, _ intent: TradeIntent, signer: WalletSigner, api: StubSwapAPI = StubSwapAPI(),
                      sleep: @escaping @Sendable (Duration) async throws -> Void = { _ in }) -> SwapExecutor {
        SwapExecutor(build: build, intent: intent, signer: signer, api: api, receipts: FakeReceipts(succeeded: [true]),
                     authenticator: FakeAuthenticator(), nonces: FakeNonces(), hold: MemorySendHoldStore(), now: { TradeFixtures.now }, sleep: sleep)
    }

    /// B1: the swap's send throws after it went out.
    @Test func swapSendThatThrowsIsUnknownAndTerminal() async throws {
        let e = try TradeFixtures.build(TradeFixtures.ethToUsdc)
        let signer = ThrowAfterBroadcastSigner()
        let x = exec(e, TradeFixtures.ethIntent, signer: signer)
        await x.confirm()
        #expect(signer.broadcast.count == 1)
        guard case .failed(let f) = x.phase else { Issue.record("phase \(x.phase)"); return }
        #expect(f.what == "We could not confirm whether your swap was sent.")
        #expect(f.money == "Check your wallet's activity before trying again.")
        #expect(!f.money.contains("Nothing was sent"))
        #expect(!f.what.contains("did not send"))
        #expect(f.canRetryRefresh == false)
        #expect(f.hash == nil)
        #expect(f.walletLink?.absoluteString == "https://basescan.org/address/\(TradeFixtures.wallet)")
        #expect(x.swapSent && x.outcomeUnknown)
        // Nothing more from this trade: confirm, refresh, accept, cancel all leave it as is.
        await x.confirm(); await x.refreshSwap(); x.acceptNewMinimum(); x.cancel()
        #expect(signer.broadcast.count == 1)
        #expect(x.phase == .failed(f))
    }

    /// B1 for a two-step trade: the approval's send throws. No retry, no swap after it.
    @Test func approveSendThatThrowsIsUnknownAndStops() async throws {
        let u = try TradeFixtures.build(TradeFixtures.usdcToEth)
        let signer = ThrowAfterBroadcastSigner()
        let api = StubSwapAPI()
        let x = exec(u, TradeFixtures.usdcIntent, signer: signer, api: api)
        await x.confirm()
        guard case .failed(let f) = x.phase else { Issue.record("phase \(x.phase)"); return }
        #expect(f.what == "We could not confirm whether your approval was sent.")
        #expect(!f.money.contains("Nothing was sent") && !f.money.contains("did not"))
        #expect(f.canRetryRefresh == false)
        await x.refreshSwap(); await x.confirm()
        #expect(api.refreshCalls == 0)
        #expect(signer.broadcast.count == 1)
    }

    /// A refusal before the signer reached the network still says "did not send".
    @Test func refusalBeforeTheBackendStillSaysNotSent() async throws {
        let e = try TradeFixtures.build(TradeFixtures.ethToUsdc)
        let signer = MockSigner(address: nil)  // SendRefusal.noAccount after the floor
        let x = SwapExecutor(build: e, intent: TradeFixtures.ethIntent, signer: signer, api: StubSwapAPI(),
                             receipts: FakeReceipts(), authenticator: FakeAuthenticator(), nonces: FakeNonces(), hold: MemorySendHoldStore(), now: { TradeFixtures.now }, sleep: { _ in })
        await x.confirm()
        #expect(x.outcomeUnknown == false)
    }

    /// B3: a double "Try again"; the lingering re-quote must not overwrite Done.
    @Test func doubleTryAgainCannotOverwriteDone() async throws {
        let u = try TradeFixtures.build(TradeFixtures.usdcToEth)
        let fresh = try SwapWire.refresh(Data(TradeFixtures.refreshSwap(data: u.steps[1].tx.data!).utf8))
        let api = StubSwapAPI()
        let signer = MockSigner(address: TradeFixtures.wallet)
        let gate = Fix2Gate()
        final class Flag: @unchecked Sendable { var gated = false }
        let flag = Flag()
        let x = exec(u, TradeFixtures.usdcIntent, signer: signer, api: api,
                     sleep: { _ in if flag.gated { await gate.wait() } })
        await x.confirm()   // approval ok, pendings run out: failed with "Try again"
        guard case .failed(let f) = x.phase, f.canRetryRefresh else { Issue.record("phase \(x.phase)"); return }
        let callsBefore = api.refreshCalls
        flag.gated = true
        let t1 = Task { await x.refreshSwap() }
        while api.refreshCalls < callsBefore + 1 { await Task.yield() }
        // Second tap while the first is parked on "pending": it must not start another re-quote.
        api.refreshes = [.success(fresh)]
        await x.refreshSwap()
        #expect(api.refreshCalls == callsBefore + 1)
        // Let the first finish (it now gets the swap), confirm it.
        await gate.release()
        await t1.value
        #expect(x.phase == .ready(1))
        await x.confirm()
        guard case .done = x.phase else { Issue.record("phase \(x.phase)"); return }
        // A late refresh or a cancel after Done changes nothing.
        await x.refreshSwap(); x.cancel()
        guard case .done = x.phase else { Issue.record("overwritten: \(x.phase)"); return }
        #expect(signer.sent.count == 2)
    }
}
