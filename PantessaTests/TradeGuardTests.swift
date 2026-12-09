import Foundation
import Testing
@testable import Pantessa

// Lane trade (2026-11-30): the guard and the executor. No network, no real key,
// nothing signed: `MockSigner`, a fake authenticator, a stubbed site.

struct FakeAuthenticator: DeviceAuthenticator {
    var result: DeviceAuthProblem?
    func authenticate(reason: String) async throws {
        if let result { throw result }
    }
}

// MARK: - Mutation helpers

private extension SwapBuild {
    func with(step i: Int, to: String? = nil, data: String? = nil, value: String? = nil,
              chainId: Int? = nil, validUntil: Int? = nil) -> SwapBuild {
        var steps = self.steps
        let s = steps[i]
        steps[i] = SwapStep(kind: s.kind, label: s.label, title: s.title,
                            tx: EvmTx(to: to ?? s.tx.to, data: data ?? s.tx.data, value: value ?? s.tx.value,
                                      chainId: chainId ?? s.tx.chainId),
                            validUntil: validUntil ?? s.validUntil)
        return SwapBuild(summary: summary, quote: quote, fee: fee, steps: steps, refresh: refresh,
                         expect: expect, guardrails: guardrails, venue: venue)
    }

    func replacing(in i: Int, _ old: String, _ new: String) -> SwapBuild {
        let d = steps[i].tx.data!
        precondition(d.contains(old), "fixture does not contain \(old)")
        return with(step: i, data: d.replacingOccurrences(of: old, with: new))
    }

    func withExpect(router: String? = nil) -> SwapBuild {
        let e = expect
        return SwapBuild(summary: summary, quote: quote, fee: fee, steps: steps, refresh: refresh,
                         expect: SwapExpect(chainId: e.chainId, router: router ?? e.router, sellTokenAddress: e.sellTokenAddress,
                                            buyTokenAddress: e.buyTokenAddress, sellIsNative: e.sellIsNative,
                                            buyIsNative: e.buyIsNative, spender: e.spender, treasury: e.treasury),
                         guardrails: guardrails, venue: venue)
    }

    func withCreator() -> SwapBuild {
        SwapBuild(summary: summary, quote: quote, fee: SwapFee(bps: 50, usd: nil, creator: "0xc0ffee", creatorBps: 25),
                  steps: steps, refresh: refresh, expect: expect, guardrails: guardrails, venue: venue)
    }
}

private let other = "1111111111111111111111111111111111111111"
private let walletHex = "7eca937acc3e65a7f12bf50dba2015e551ab261c"
private let treasuryHex = "9cc0b7a0ddb091e17647d689206e730131e9892a"
private let routerHex = "2626664c2603336e57b271c5c0b26f421741e481"

private func approveData(spender: String = routerHex, amount: String) -> String {
    "0x095ea7b3" + String(repeating: "0", count: 24) + spender + String(repeating: "0", count: 64 - amount.count) + amount
}

// MARK: - Guard

@Suite struct TradeGuardTests {
    private func guardFor(_ intent: TradeIntent, wallet: String = TradeFixtures.wallet,
                          now: Date = TradeFixtures.now) -> TradeGuard {
        TradeGuard(intent: intent, wallet: wallet, now: { now })
    }

    @Test func decodesBothRealBuilds() throws {
        let eth = try TradeFixtures.build(TradeFixtures.ethToUsdc)
        #expect(eth.steps.map(\.kind) == [.swap])
        #expect(eth.expect.sellIsNative)
        #expect(eth.guardrails.count == 6)
        let usdc = try TradeFixtures.build(TradeFixtures.usdcToEth)
        #expect(usdc.steps.map(\.kind) == [.approve, .swap])
        #expect(usdc.refresh?.stepIndex == 1)
        #expect(usdc.guardrails.isEmpty) // server.md abbreviates them: skipped, not fatal
    }

    @Test func decodesBlockedPendingAndRefresh() throws {
        guard case .blocked(let b) = try SwapWire.build(Data(TradeFixtures.blockedFunds.utf8)) else { Issue.record("not blocked"); return }
        #expect(b.isFunds && b.reasons.count == 1)
        #expect(try SwapWire.refresh(Data(TradeFixtures.refreshPending.utf8)) == .pending)
        guard case .blocked(let rb) = try SwapWire.refresh(Data(TradeFixtures.refreshBlocked.utf8)) else { Issue.record("not blocked"); return }
        #expect(rb.reasons == ["The dry-run says this swap would revert."])
    }

    @Test func happyNativeSell() throws {
        let build = try TradeFixtures.build(TradeFixtures.ethToUsdc)
        let reading = try guardFor(TradeFixtures.ethIntent).verify(step: build.steps[0], in: build)
        #expect(reading.line == "Swap 0.001 ETH for at least 1.632417 USDC, to your wallet")
        #expect(reading.minimumAtoms == Decimal(1_632_417))
        #expect(reading.validUntil == 1_796_061_022)
        #expect(reading.notVerified.isEmpty)
    }

    @Test func happyApproveThenSwap() throws {
        let build = try TradeFixtures.build(TradeFixtures.usdcToEth)
        let g = guardFor(TradeFixtures.usdcIntent)
        let approve = try g.verify(step: build.steps[0], in: build)
        #expect(approve.line == "Allow the Uniswap router to take exactly 5 USDC")
        #expect(approve.notVerified.isEmpty)
        let swap = try g.verify(step: build.steps[1], in: build)
        #expect(swap.line == "Swap 5 USDC for at least 0.003019 ETH, to your wallet")
        #expect(swap.minimumAtoms == Decimal(string: "3019662464676757"))
    }

    struct Mutation: CustomTestStringConvertible, Sendable {
        let name: String
        let native: Bool
        let step: Int
        let mutate: @Sendable (SwapBuild) -> SwapBuild
        var intent: @Sendable (TradeIntent) -> TradeIntent = { $0 }
        var wallet: String = TradeFixtures.wallet
        var now: Date = TradeFixtures.now
        let expected: GuardRefusal
        var testDescription: String { name }
    }

    static let mutations: [Mutation] = [
        Mutation(name: "wrong chain on the swap", native: true, step: 0, mutate: { $0.with(step: 0, chainId: 1) }, expected: .wrongChain),
        Mutation(name: "wrong chain on the approve", native: false, step: 0, mutate: { $0.with(step: 0, chainId: 84532) }, expected: .wrongChain),
        Mutation(name: "swap to another contract", native: true, step: 0, mutate: { $0.with(step: 0, to: "0x" + other) }, expected: .swapTarget),
        Mutation(name: "approve on another token", native: false, step: 0, mutate: { $0.with(step: 0, to: "0x50c5725949a6f0c72e6c4a641f24049a917db0cb") }, expected: .approveTarget),
        Mutation(name: "approve to another spender", native: false, step: 0, mutate: { $0.with(step: 0, data: approveData(spender: other, amount: "4c4b40")) }, expected: .approveSpender),
        Mutation(name: "larger approval", native: false, step: 0, mutate: { $0.with(step: 0, data: approveData(amount: "4c4b41")) }, expected: .approveTooLarge),
        Mutation(name: "unlimited approval", native: false, step: 0, mutate: { $0.with(step: 0, data: approveData(amount: String(repeating: "f", count: 64))) }, expected: .approveUnlimited),
        Mutation(name: "smaller approval", native: false, step: 0, mutate: { $0.with(step: 0, data: approveData(amount: "4c4b3f")) }, expected: .approveAmount),
        Mutation(name: "not an approve selector", native: false, step: 0, mutate: { $0.with(step: 0, data: approveData(amount: "4c4b40").replacingOccurrences(of: "095ea7b3", with: "a9059cbb")) }, expected: .approveNotApprove),
        Mutation(name: "non-zero value on an approve", native: false, step: 0, mutate: { $0.with(step: 0, value: "1") }, expected: .approveValue),
        Mutation(name: "value mismatch on a native sell", native: true, step: 0, mutate: { $0.with(step: 0, value: "1000000000000001") }, expected: .nativeValue),
        Mutation(name: "value on a token sell", native: false, step: 1, mutate: { $0.with(step: 1, value: "1") }, expected: .swapValue),
        Mutation(name: "empty calldata", native: false, step: 1, mutate: { $0.with(step: 1, data: "0x") }, expected: .emptyCalldata),
        Mutation(name: "unknown selector", native: true, step: 0, mutate: { $0.replacing(in: 0, "0x5ae401dc", "0xac9650d8") }, expected: .unknownSelector),
        Mutation(name: "unknown inner call", native: true, step: 0, mutate: { $0.replacing(in: 0, "e0e189a0", "12345678") }, expected: .unknownSelector),
        Mutation(name: "recipient not the wallet", native: true, step: 0, mutate: { $0.replacing(in: 0, walletHex, other) }, expected: .recipientNotWallet),
        Mutation(name: "unwrap recipient not the wallet", native: false, step: 1, mutate: { $0.replacing(in: 1, walletHex, other) }, expected: .recipientNotWallet),
        Mutation(name: "fee recipient not the treasury", native: true, step: 0, mutate: { $0.replacing(in: 0, treasuryHex, other) }, expected: .feeRecipient),
        Mutation(name: "fee bips not the shown fee", native: true, step: 0, mutate: { $0.replacing(in: 0, "0000000000000000000000000000000000000000000000000000000000000014000000000000000000000000" + treasuryHex, "0000000000000000000000000000000000000000000000000000000000000064000000000000000000000000" + treasuryHex) }, expected: .feeBps),
        Mutation(name: "swap amountIn changed", native: true, step: 0, mutate: { $0.replacing(in: 0, "00038d7ea4c68000", "00038d7ea4c68001") }, expected: .amountInMismatch),
        Mutation(name: "expired", native: true, step: 0, mutate: { $0 }, now: Date(timeIntervalSince1970: 1_796_061_022 - 10), expected: .expired),
        Mutation(name: "build for another address", native: true, step: 0, mutate: { $0 }, wallet: "0x" + other, expected: .otherAddress),
        Mutation(name: "lower minimum than shown", native: true, step: 0, mutate: { $0 }, intent: { var i = $0; i.shownMinimum = Decimal(1_632_418); return i }, expected: .minimumLower),
        Mutation(name: "server expect names another router", native: true, step: 0, mutate: { $0.withExpect(router: "0x" + other) }, expected: .expectMismatch("router")),
        Mutation(name: "intent sells a different amount", native: true, step: 0, mutate: { $0 }, intent: { TradeIntent(sell: $0.sell, buy: $0.buy, amountHuman: "0.002", from: $0.from) }, expected: .intentMismatch("amount")),
        Mutation(name: "intent sells a different token", native: true, step: 0, mutate: { $0 }, intent: { TradeIntent(sell: "USDC", buy: "ETH", amountHuman: $0.amountHuman, from: $0.from) }, expected: .expectMismatch("token to sell")),
        Mutation(name: "50 bps with no link slug sent", native: true, step: 0, mutate: { b in SwapBuild(summary: b.summary, quote: b.quote, fee: SwapFee(bps: 50, usd: nil, creator: nil, creatorBps: nil), steps: b.steps, refresh: b.refresh, expect: b.expect, guardrails: b.guardrails, venue: b.venue) }, expected: .feeBps),
        Mutation(name: "a creator share", native: true, step: 0, mutate: { $0.withCreator() }, intent: { var i = $0; i.linkSlug = "buy-eth"; return i }, expected: .creatorShare),
                Mutation(name: "unsupported pair", native: true, step: 0, mutate: { $0 }, intent: { TradeIntent(sell: "CBETH", buy: "USDC", amountHuman: $0.amountHuman, from: $0.from) }, expected: .unsupportedPair),
    ]

    @Test(arguments: mutations)
    func everyCorruptionIsRefused(_ m: Mutation) throws {
        let base = try TradeFixtures.build(m.native ? TradeFixtures.ethToUsdc : TradeFixtures.usdcToEth)
        let build = m.mutate(base)
        let intent = m.intent(m.native ? TradeFixtures.ethIntent : TradeFixtures.usdcIntent)
        let g = TradeGuard(intent: intent, wallet: m.wallet, now: { m.now })
        #expect(throws: m.expected) { _ = try g.verify(step: build.steps[m.step], in: build) }
    }

    @Test func everyRefusalHasItsOwnSentence() {
        let sentences = Self.mutations.map(\.expected.sentence)
        #expect(Set(sentences).count == Set(Self.mutations.map(\.expected)).count)
    }

    @Test func atomsAreExact() {
        #expect(Atoms.fromHuman("0.001", decimals: 18) == Decimal(string: "1000000000000000"))
        #expect(Atoms.fromHuman("5", decimals: 6) == Decimal(5_000_000))
        #expect(Atoms.fromHuman("0.0000001", decimals: 6) == nil)
        #expect(Atoms.parse(String(repeating: "9", count: 39)) == nil)
        #expect(Atoms.human(Decimal(1_632_417), decimals: 6) == "1.632417")
    }

    @Test func theSimulatorRefusesAuthenticationRatherThanSkipping() async {
        #if targetEnvironment(simulator)
        await #expect(throws: DeviceAuthProblem.unavailable) { try await LocalDeviceAuthenticator().authenticate(reason: "x") }
        #endif
    }

    @Test func aPermitIsBoundToTheVerifiedTransaction() async throws {
        let build = try TradeFixtures.build(TradeFixtures.ethToUsdc)
        let g = guardFor(TradeFixtures.ethIntent)
        let (permit, _) = try await SendGuard.issue(for: build.steps[0], in: build, verifier: g, authenticator: FakeAuthenticator())
        #expect(permit.tx == build.steps[0].tx)
        let signer = MockSigner(address: TradeFixtures.wallet)
        let other = EvmTx(to: build.steps[0].tx.to, data: build.steps[0].tx.data, value: "2", chainId: 8453)
        await #expect(throws: SendRefusal.noPermit) { _ = try await signer.send(other, permit: permit) }
        #expect(signer.sent.isEmpty)
    }

    @Test func failedAuthenticationGivesNoPermit() async throws {
        let build = try TradeFixtures.build(TradeFixtures.ethToUsdc)
        await #expect(throws: SendGuardError.notAuthenticated(.failed)) {
            _ = try await SendGuard.issue(for: build.steps[0], in: build, verifier: guardFor(TradeFixtures.ethIntent),
                                          authenticator: FakeAuthenticator(result: .failed))
        }
    }
}

// MARK: - Executor

final class StubSwapAPI: SwapAPI, @unchecked Sendable {
    var refreshes: [Result<SwapRefreshResponse, Error>] = []
    private(set) var refreshCalls = 0
    func build(sell: String, buy: String, amountHuman: String, from: String) async throws -> SwapBuildResponse {
        .built(try TradeFixtures.build(TradeFixtures.usdcToEth))
    }
    func refresh(_ recipe: SwapRefreshRecipe, from: String) async throws -> SwapRefreshResponse {
        refreshCalls += 1
        guard !refreshes.isEmpty else { return .pending }
        return try refreshes.removeFirst().get()
    }
}

struct FakeReceipts: ReceiptSource {
    var succeeded: [Bool] = [true, true]
    var timeout = false
    final class Counter: @unchecked Sendable { var n = 0 }
    let counter = Counter()
    func receipt(for hash: String, timeout: Duration) async throws -> EvmReceipt {
        if self.timeout { throw EvmRPCError.timedOut }
        let ok = succeeded[min(counter.n, succeeded.count - 1)]
        counter.n += 1
        return EvmReceipt(transactionHash: hash, succeeded: ok, blockNumber: 1)
    }
}

@MainActor @Suite struct SwapExecutorTests {
    private func executor(_ json: String, intent: TradeIntent, api: StubSwapAPI = StubSwapAPI(),
                          receipts: FakeReceipts = FakeReceipts(), auth: FakeAuthenticator = FakeAuthenticator(),
                          now: Date = TradeFixtures.now) throws -> (SwapExecutor, MockSigner) {
        let signer = MockSigner(address: TradeFixtures.wallet)
        let e = SwapExecutor(build: try TradeFixtures.build(json), intent: intent, signer: signer, api: api,
                             receipts: receipts, authenticator: auth, nonces: FakeNonces(), hold: MemorySendHoldStore(), now: { now }, sleep: { _ in })
        return (e, signer)
    }

    private var swapData: String { try! TradeFixtures.build(TradeFixtures.usdcToEth).steps[1].tx.data! }

    private func refreshed(_ data: String) throws -> SwapRefreshResponse {
        try SwapWire.refresh(Data(TradeFixtures.refreshSwap(data: data).utf8))
    }

    @Test func nativeSellIsOneStep() async throws {
        let (e, signer) = try executor(TradeFixtures.ethToUsdc, intent: TradeFixtures.ethIntent)
        #expect(e.phase == .ready(0))
        await e.confirm()
        #expect(e.phase == .done([String(repeating: "ab", count: 32).withPrefix]))
        #expect(signer.sent.count == 1)
    }

    @Test func approveWaitRefreshThenSwap() async throws {
        let api = StubSwapAPI()
        api.refreshes = [.success(.pending), .success(.pending), .success(try refreshed(swapData))]
        let (e, signer) = try executor(TradeFixtures.usdcToEth, intent: TradeFixtures.usdcIntent, api: api)
        await e.confirm()
        #expect(e.phase == .ready(1))
        #expect(api.refreshCalls == 3)
        #expect(signer.sent.count == 1)
        await e.confirm()
        guard case .done(let hashes) = e.phase else { Issue.record("not done: \(e.phase)"); return }
        #expect(hashes.count == 2)
        #expect(signer.sent.count == 2)
    }

    @Test func aFailedApprovalNeverProceeds() async throws {
        let api = StubSwapAPI()
        let (e, signer) = try executor(TradeFixtures.usdcToEth, intent: TradeFixtures.usdcIntent, api: api,
                                       receipts: FakeReceipts(succeeded: [false]))
        await e.confirm()
        guard case .failed(let f) = e.phase else { Issue.record("not failed"); return }
        #expect(f.money == "Your USDC is still in your wallet; only the network fee was spent.")
        #expect(api.refreshCalls == 0)
        #expect(signer.sent.count == 1)
    }

    @Test func refreshBlockedStopsWithTheMoneyLine() async throws {
        let api = StubSwapAPI()
        api.refreshes = [.success(try SwapWire.refresh(Data(TradeFixtures.refreshBlocked.utf8)))]
        let (e, signer) = try executor(TradeFixtures.usdcToEth, intent: TradeFixtures.usdcIntent, api: api)
        await e.confirm()
        guard case .failed(let f) = e.phase else { Issue.record("not failed"); return }
        #expect(f.money == "The approval went through; the swap did not. Your USDC is still in your wallet.")
        #expect(signer.sent.count == 1)
    }

    @Test(arguments: [APIError.rateLimited, APIError.http(502)])
    func refreshErrorsCanBeRetried(_ error: APIError) async throws {
        let api = StubSwapAPI()
        api.refreshes = [.failure(error)]
        let (e, _) = try executor(TradeFixtures.usdcToEth, intent: TradeFixtures.usdcIntent, api: api)
        await e.confirm()
        guard case .failed(let f) = e.phase else { Issue.record("not failed"); return }
        #expect(f.canRetryRefresh)
        api.refreshes = [.success(try refreshed(swapData))]
        await e.refreshSwap()
        #expect(e.phase == .ready(1))
    }

    @Test func pendingGivesUpAfterTheWebsitesCadence() async throws {
        let api = StubSwapAPI()
        let (e, _) = try executor(TradeFixtures.usdcToEth, intent: TradeFixtures.usdcIntent, api: api)
        await e.confirm()
        #expect(api.refreshCalls == SwapExecutor.pendingRetries + 1)
        guard case .failed(let f) = e.phase else { Issue.record("not failed"); return }
        #expect(f.canRetryRefresh)
    }

    @Test func aWorseRequoteAsksAgain() async throws {
        let api = StubSwapAPI()
        // amountOutMinimum and the unwrap minimum both lowered by one wei.
        let worse = swapData.replacingOccurrences(of: "000abfdee9c08c71", with: "000abfdee9c08c70")
        api.refreshes = [.success(try refreshed(worse))]
        let (e, signer) = try executor(TradeFixtures.usdcToEth, intent: TradeFixtures.usdcIntent, api: api)
        await e.confirm()
        guard case .reconfirm(let reading) = e.phase else { Issue.record("not reconfirm: \(e.phase)"); return }
        #expect(reading.minimumAtoms! < Decimal(string: "3019662464676757")!)
        e.acceptNewMinimum()
        #expect(e.phase == .ready(1))
        await e.confirm()
        #expect(signer.sent.count == 2)
    }

    @Test func aLowerStructuredMinimumAsksAgainEvenIfCalldataLooksTheSame() async throws {
        let api = StubSwapAPI()
        guard case .swap(let step, _, _) = try refreshed(swapData) else { Issue.record("no swap"); return }
        let lower = SwapQuote(sell: SwapAmount(symbol: "USDC", amount: "5", usd: nil), buyExpected: SwapAmount(symbol: "ETH", amount: "0.00304", usd: nil),
                              buyMin: SwapAmount(symbol: "ETH", amount: "0.003018", usd: nil), slippageBps: 50)
        api.refreshes = [.success(.swap(step, quote: lower, fee: nil))]
        let (e, signer) = try executor(TradeFixtures.usdcToEth, intent: TradeFixtures.usdcIntent, api: api)
        await e.confirm()
        guard case .reconfirm = e.phase else { Issue.record("not reconfirm: \(e.phase)"); return }
        #expect(signer.sent.count == 1)
    }

    @Test func aDifferentStructuredFeeIsRefused() async throws {
        let api = StubSwapAPI()
        guard case .swap(let step, _, _) = try refreshed(swapData) else { Issue.record("no swap"); return }
        api.refreshes = [.success(.swap(step, quote: nil, fee: SwapFee(bps: 50, usd: nil, creator: nil, creatorBps: nil)))]
        let (e, signer) = try executor(TradeFixtures.usdcToEth, intent: TradeFixtures.usdcIntent, api: api)
        await e.confirm()
        #expect(e.phase == .failed(TradeFailure(what: GuardRefusal.feeBps.sentence, money: "The approval went through; the swap did not. Your USDC is still in your wallet.")))
        #expect(signer.sent.count == 1)
    }

    @Test func aTamperedRequoteIsNeverSent() async throws {
        let api = StubSwapAPI()
        api.refreshes = [.success(try refreshed(swapData.replacingOccurrences(of: walletHex, with: other)))]
        let (e, signer) = try executor(TradeFixtures.usdcToEth, intent: TradeFixtures.usdcIntent, api: api)
        await e.confirm()
        guard case .failed(let f) = e.phase else { Issue.record("not failed"); return }
        #expect(f.what == GuardRefusal.recipientNotWallet.sentence)
        #expect(signer.sent.count == 1)
    }

    @Test func cancelledFaceIDStaysReadyAndSendsNothing() async throws {
        let (e, signer) = try executor(TradeFixtures.ethToUsdc, intent: TradeFixtures.ethIntent, auth: FakeAuthenticator(result: .cancelled))
        await e.confirm()
        #expect(e.phase == .ready(0))
        #expect(signer.sent.isEmpty)
    }

    @Test func noPasscodeRefuses() async throws {
        let (e, signer) = try executor(TradeFixtures.ethToUsdc, intent: TradeFixtures.ethIntent, auth: FakeAuthenticator(result: .unavailable))
        await e.confirm()
        #expect(e.phase == .failed(TradeFailure(what: DeviceAuthProblem.unavailable.sentence, money: "Nothing was sent.")))
        #expect(signer.sent.isEmpty)
    }

    @Test func expiredBeforeAnySendAsksForANewQuote() async throws {
        let (e, signer) = try executor(TradeFixtures.ethToUsdc, intent: TradeFixtures.ethIntent,
                                       now: Date(timeIntervalSince1970: 1_796_061_022 + 1))
        #expect(e.phase == .expired)
        await e.confirm()
        #expect(signer.sent.isEmpty)
    }

    @Test func cancelBetweenStepsSendsNothingMore() async throws {
        let api = StubSwapAPI()
        api.refreshes = [.success(try refreshed(swapData))]
        let (e, signer) = try executor(TradeFixtures.usdcToEth, intent: TradeFixtures.usdcIntent, api: api)
        e.cancel()
        #expect(e.phase == .failed(TradeFailure(what: "You stopped the trade.", money: "Nothing was sent.")))
        await e.confirm()
        #expect(signer.sent.isEmpty)
    }

    @Test func aReceiptTimeoutSaysCheckBasescan() async throws {
        var r = FakeReceipts(); r.timeout = true
        let (e, _) = try executor(TradeFixtures.ethToUsdc, intent: TradeFixtures.ethIntent, receipts: r)
        await e.confirm()
        guard case .failed(let f) = e.phase else { Issue.record("not failed"); return }
        #expect(f.money == "Check it on basescan before trying again.")
        #expect(f.hash != nil)
    }
}

private extension String {
    var withPrefix: String { "0x" + self }
}

// MARK: - fix-ios #1: one shape, and a confirmed swap ends the trade

private extension SwapBuild {
    func withSteps(_ steps: [SwapStep]) -> SwapBuild {
        SwapBuild(summary: summary, quote: quote, fee: fee, steps: steps, refresh: refresh,
                  expect: expect, guardrails: guardrails, venue: venue)
    }
}

@MainActor @Suite struct BuildShapeTests {
    /// The reviewer's proof (security-ios.md #1): [swap, swap] for "sell 0.001 ETH".
    @Test func twoSwapsAreRefusedBeforeReview() throws {
        let eth = try TradeFixtures.build(TradeFixtures.ethToUsdc)
        let twice = eth.withSteps([eth.steps[0], eth.steps[0]])
        let g = TradeGuard(intent: TradeFixtures.ethIntent, wallet: TradeFixtures.wallet, now: { TradeFixtures.now })
        #expect(throws: GuardRefusal.buildShape) { _ = try g.verify(step: twice.steps[0], in: twice) }
        let signer = MockSigner(address: TradeFixtures.wallet)
        let e = SwapExecutor(build: twice, intent: TradeFixtures.ethIntent, signer: signer, api: StubSwapAPI(),
                             receipts: FakeReceipts(), authenticator: FakeAuthenticator(), nonces: FakeNonces(), hold: MemorySendHoldStore(), now: { TradeFixtures.now }, sleep: { _ in })
        #expect(e.phase == .failed(TradeFailure(what: GuardRefusal.buildShape.sentence, money: "Nothing was sent.")))
        #expect(e.readings.isEmpty)
    }

    @Test func everyOtherShapeIsRefused() throws {
        let eth = try TradeFixtures.build(TradeFixtures.ethToUsdc)
        let usdc = try TradeFixtures.build(TradeFixtures.usdcToEth)
        let (approve, swap) = (usdc.steps[0], usdc.steps[1])
        let ethGuard = TradeGuard(intent: TradeFixtures.ethIntent, wallet: TradeFixtures.wallet, now: { TradeFixtures.now })
        let usdcGuard = TradeGuard(intent: TradeFixtures.usdcIntent, wallet: TradeFixtures.wallet, now: { TradeFixtures.now })
        // Selling ETH: only [swap].
        for steps in [[], [eth.steps[0], eth.steps[0], eth.steps[0]], [approve, eth.steps[0]]] {
            #expect(throws: GuardRefusal.buildShape) { try ethGuard.checkBuild(eth.withSteps(steps)) }
        }
        // Selling USDC: [swap] or [approve, swap] only.
        for steps in [[], [swap, approve], [approve, approve, swap], [approve, swap, swap], [approve], [swap, swap]] {
            #expect(throws: GuardRefusal.buildShape) { try usdcGuard.checkBuild(usdc.withSteps(steps)) }
        }
        try usdcGuard.checkBuild(usdc.withSteps([swap]))
        try usdcGuard.checkBuild(usdc)
        try ethGuard.checkBuild(eth)
    }

    /// Property: after any confirmed swap, no further `send` is possible, whatever the
    /// person taps and whatever the server says next.
    @Test(arguments: 0..<40)
    func afterAConfirmedSwapNothingElseIsSent(_ seed: Int) async throws {
        var rng = SeededRandom(seed: UInt64(seed + 1))
        let native = seed % 2 == 0
        let api = StubSwapAPI()
        let usdcSwap = try TradeFixtures.build(TradeFixtures.usdcToEth).steps[1].tx.data!
        let fresh = try SwapWire.refresh(Data(TradeFixtures.refreshSwap(data: usdcSwap).utf8))
        api.refreshes = Array(repeating: .success(fresh), count: 30)
        let signer = MockSigner(address: TradeFixtures.wallet)
        let e = SwapExecutor(build: try TradeFixtures.build(native ? TradeFixtures.ethToUsdc : TradeFixtures.usdcToEth),
                             intent: native ? TradeFixtures.ethIntent : TradeFixtures.usdcIntent, signer: signer, api: api,
                             receipts: FakeReceipts(succeeded: [true]), authenticator: FakeAuthenticator(),
                             nonces: FakeNonces(), hold: MemorySendHoldStore(), now: { TradeFixtures.now }, sleep: { _ in })
        var swapsSeen = 0
        for _ in 0..<12 {
            switch Int.random(in: 0..<3, using: &rng) {
            case 0: await e.confirm()
            case 1: await e.refreshSwap()
            default: e.acceptNewMinimum()
            }
            let swaps = signer.sent.filter { $0.to.lowercased() == PinnedBase.router }.count
            if swapsSeen > 0 {
                #expect(swaps == swapsSeen, "a second swap went out")
                guard case .done = e.phase else { Issue.record("left done: \(e.phase)"); return }
            }
            swapsSeen = swaps
        }
        #expect(swapsSeen <= 1)
    }
}

/// Deterministic PRNG for property tests (SplitMix64).
struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE5_E9B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

// MARK: - fix-ios #2: what is signed is what the guard read

@Suite struct StrictASCIITests {
    private func refuses(_ build: SwapBuild, step: Int, native: Bool) -> Bool {
        let g = TradeGuard(intent: native ? TradeFixtures.ethIntent : TradeFixtures.usdcIntent,
                           wallet: TradeFixtures.wallet, now: { TradeFixtures.now })
        do { _ = try g.verify(step: build.steps[step], in: build); return false } catch { return true }
    }

    /// The reviewer's proofs (security-ios.md #2) and the listed leading-zero / "0x" / "00" values.
    @Test func theReviewersProofsAreRefused() throws {
        let eth = try TradeFixtures.build(TradeFixtures.ethToUsdc)
        let usdc = try TradeFixtures.build(TradeFixtures.usdcToEth)
        let arabic = "1000000000000000" + "\u{0660}\u{0660}\u{0660}"
        #expect(throws: GuardRefusal.nativeValue) {
            _ = try TradeGuard(intent: TradeFixtures.ethIntent, wallet: TradeFixtures.wallet, now: { TradeFixtures.now })
                .verify(step: eth.with(step: 0, value: arabic).steps[0], in: eth.with(step: 0, value: arabic))
        }
        // Fullwidth hex digits inside a calldata word the guard does not compare (the deadline).
        let data = eth.steps[0].tx.data!
        let fullwidth = String(data.prefix(20)) + "\u{FF10}\u{FF16}\u{FF14}" + String(data.dropFirst(23))
        #expect(refuses(eth.with(step: 0, data: fullwidth), step: 0, native: true))
        #expect(refuses(eth.with(step: 0, value: "0001000000000000000"), step: 0, native: true))
        #expect(refuses(eth.with(step: 0, value: "\u{FF11}000000000000000"), step: 0, native: true))
        #expect(refuses(eth.with(step: 0, value: "1000000000000000 "), step: 0, native: true))
        #expect(refuses(eth.with(step: 0, value: "+1000000000000000"), step: 0, native: true))
        #expect(refuses(eth.with(step: 0, value: "1,000000000000000"), step: 0, native: true))
        for v in ["0x", "00", "", "-0", "0x0\u{0660}", "\u{0660}"] {
            #expect(refuses(usdc.with(step: 0, value: v), step: 0, native: false), "approve value \(v)")
        }
        // Data with no ASCII 0x prefix, or a fullwidth x.
        #expect(refuses(eth.with(step: 0, data: String(data.dropFirst(2))), step: 0, native: true))
        #expect(refuses(eth.with(step: 0, data: "0\u{FF58}" + data.dropFirst(2)), step: 0, native: true))
        #expect(Atoms.parse("1\u{0661}") == nil)
        #expect(Atoms.fromHuman("\u{0661}", decimals: 6) == nil)
    }

    /// The transaction handed to the signer is rebuilt from the parse: canonical text, same meaning.
    @Test func theSignedTransactionIsTheCanonicalParse() async throws {
        let eth = try TradeFixtures.build(TradeFixtures.ethToUsdc)
        let raw = eth.steps[0].tx
        let shouty = eth.with(step: 0, to: "0x" + raw.to.dropFirst(2).uppercased(),
                              data: "0X" + raw.data!.dropFirst(2).uppercased(), value: "0x38D7EA4C68000")
        let g = TradeGuard(intent: TradeFixtures.ethIntent, wallet: TradeFixtures.wallet, now: { TradeFixtures.now })
        let reading = try g.verify(step: shouty.steps[0], in: shouty)
        #expect(reading.tx == EvmTx(to: PinnedBase.router, data: raw.data!.lowercased(), value: "1000000000000000", chainId: 8453))
        #expect(reading.tx != shouty.steps[0].tx)
        // Re-reading the canonical transaction gives the same meaning and the same text.
        let canon = eth.with(step: 0, to: reading.tx.to, data: reading.tx.data, value: reading.tx.value)
        #expect(try g.verify(step: canon.steps[0], in: canon) == reading)
        let (permit, _) = try await SendGuard.issue(for: shouty.steps[0], in: shouty, verifier: g, authenticator: FakeAuthenticator())
        #expect(permit.tx == reading.tx)
        // The executor sends the canonical one, never the server's text.
        let signer = MockSigner(address: TradeFixtures.wallet)
        let e = await SwapExecutor(build: shouty, intent: TradeFixtures.ethIntent, signer: signer, api: StubSwapAPI(),
                                   receipts: FakeReceipts(), authenticator: FakeAuthenticator(), nonces: FakeNonces(), hold: MemorySendHoldStore(), now: { TradeFixtures.now }, sleep: { _ in })
        await e.confirm()
        #expect(signer.sent == [reading.tx])
    }

    private static let tricky: [Unicode.Scalar] = [
        "\u{0660}", "\u{0661}", "\u{06F0}", "\u{0966}", "\u{FF10}", "\u{FF41}", "\u{FF58}", "\u{00A0}", "\u{2007}",
        "\u{200B}", "\u{FEFF}", "\u{0301}", "\u{2212}", "\u{FE63}", "\u{1D7CE}", "\u{1D7D8}", "\u{24EA}", "\u{00B2}",
        "\u{0430}", "\u{212A}", "\u{0131}", "\u{FF21}", "\u{2160}", "\u{3007}", " ", "+", "-", ",", "_", "\t", "\n",
    ]

    private static func randomScalar(_ rng: inout SeededRandom) -> Unicode.Scalar {
        if Bool.random(using: &rng) { return tricky.randomElement(using: &rng)! }
        while true {
            if let u = Unicode.Scalar(UInt32.random(in: 0x80...0x10FFFF, using: &rng)) { return u }
        }
    }

    private static func inserting(_ u: Unicode.Scalar, into text: String, _ rng: inout SeededRandom) -> String {
        var scalars = Array(text.unicodeScalars)
        scalars.insert(u, at: Int.random(in: 0...scalars.count, using: &rng))
        return String(String.UnicodeScalarView(scalars))
    }

    /// Fuzz: a few hundred random non-ASCII (and ASCII separator) insertions into each field are all refused.
    @Test(arguments: ["to", "data", "value"])
    func everyNonASCIIInsertionIsRefused(_ field: String) throws {
        var rng = SeededRandom(seed: UInt64(field.utf8.reduce(0) { $0 &* 31 &+ UInt64($1) }))
        let fixtures = [(try TradeFixtures.build(TradeFixtures.ethToUsdc), 0, true),
                        (try TradeFixtures.build(TradeFixtures.usdcToEth), 0, false),
                        (try TradeFixtures.build(TradeFixtures.usdcToEth), 1, false)]
        for i in 0..<300 {
            let (build, step, native) = fixtures[i % fixtures.count]
            let tx = build.steps[step].tx
            let u = Self.randomScalar(&rng)
            let mutated: SwapBuild
            switch field {
            case "to": mutated = build.with(step: step, to: Self.inserting(u, into: tx.to, &rng))
            case "data": mutated = build.with(step: step, data: Self.inserting(u, into: tx.data!, &rng))
            default: mutated = build.with(step: step, value: Self.inserting(u, into: tx.value ?? "0", &rng))
            }
            #expect(refuses(mutated, step: step, native: native), "accepted U+\(String(u.value, radix: 16)) in \(field)")
        }
    }
}

// MARK: - fix-ios #4: a price floor the app enforces itself

@Suite struct PriceFloorTests {
    private func verify(_ build: SwapBuild, step: Int = 0, intent: TradeIntent = TradeFixtures.ethIntent,
                        now: Date = TradeFixtures.now) throws -> StepReading {
        try TradeGuard(intent: intent, wallet: TradeFixtures.wallet, now: { now }).verify(step: build.steps[step], in: build)
    }

    private func quoting(_ b: SwapBuild, expected: String? = nil, slippage: Int? = nil) -> SwapBuild {
        let q = b.quote
        return SwapBuild(summary: b.summary,
                         quote: SwapQuote(sell: q.sell, buyExpected: SwapAmount(symbol: q.buyExpected.symbol, amount: expected ?? q.buyExpected.amount, usd: nil),
                                          buyMin: q.buyMin, slippageBps: slippage ?? q.slippageBps),
                         fee: b.fee, steps: b.steps, refresh: b.refresh, expect: b.expect, guardrails: b.guardrails, venue: b.venue)
    }

    @Test func bothRealBuildsPass() throws {
        _ = try verify(try TradeFixtures.build(TradeFixtures.ethToUsdc))
        _ = try verify(try TradeFixtures.build(TradeFixtures.usdcToEth), step: 1, intent: TradeFixtures.usdcIntent)
    }

    /// The reviewer's proof: minimum of 1 atom. Expected 1.643909 USDC, minimum 1 atom → refused.
    @Test func aMinimumOfOneAtomIsRefused() throws {
        let eth = try TradeFixtures.build(TradeFixtures.ethToUsdc)
        let data = eth.steps[0].tx.data!
        // The payout minimum (before the fee) appears in the swap and the payout call.
        let payoutMinWord = try #require((1_630_000...1_640_000).lazy.map { v -> String in
            let h = String(v, radix: 16); return String(repeating: "0", count: 64 - h.count) + h
        }.first { data.contains($0) })
        let one = String(repeating: "0", count: 63) + "1"
        let cheap = eth.with(step: 0, data: data.replacingOccurrences(of: payoutMinWord, with: one))
        #expect(throws: GuardRefusal.minimumTooLow) { _ = try verify(cheap) }
    }

    @Test func anExpectedFigureFarFromTheAppsOwnPriceIsRefused() throws {
        let eth = try TradeFixtures.build(TradeFixtures.ethToUsdc)
        // Server claims the same minimum but a much better "about": the floor catches it.
        #expect(throws: GuardRefusal.minimumTooLow) { _ = try verify(quoting(eth, expected: "1.7")) }
        // The app's own price says ETH is $1,500: the build's 1,644 is 9.6% off.
        var cheapRef = TradeFixtures.ethIntent
        cheapRef.referencePrice = 1500
        #expect(throws: GuardRefusal.priceOff) { _ = try verify(eth, intent: cheapRef) }
        var close = TradeFixtures.ethIntent
        close.referencePrice = 1620 // 1.5% away: fine
        _ = try verify(eth, intent: close)
    }

    @Test func noFreshPriceRefusesRatherThanGuessing() throws {
        let eth = try TradeFixtures.build(TradeFixtures.ethToUsdc)
        var none = TradeFixtures.ethIntent
        none.referencePrice = nil
        #expect(throws: GuardRefusal.noFreshPrice) { _ = try verify(eth, intent: none) }
        var stale = TradeFixtures.ethIntent
        stale.referenceAt = TradeFixtures.now.addingTimeInterval(-TradeGuard.referenceMaxAge - 1)
        #expect(throws: GuardRefusal.noFreshPrice) { _ = try verify(eth, intent: stale) }
    }

    @Test func slippageDeadlineAndValidUntilArePinned() throws {
        let eth = try TradeFixtures.build(TradeFixtures.ethToUsdc)
        #expect(throws: GuardRefusal.slippageTooWide) { _ = try verify(quoting(eth, slippage: 100)) }
        let s = eth.steps[0]
        let noUntil = SwapBuild(summary: eth.summary, quote: eth.quote, fee: eth.fee,
                                steps: [SwapStep(kind: s.kind, label: s.label, title: s.title, tx: s.tx, validUntil: nil)],
                                refresh: eth.refresh, expect: eth.expect, guardrails: eth.guardrails, venue: eth.venue)
        #expect(throws: GuardRefusal.noValidUntil) { _ = try verify(noUntil) }
        // The fixture's deadline is 300 s ahead of `now`; seen from 31 minutes earlier it is too far.
        #expect(throws: GuardRefusal.deadlineTooFar) { _ = try verify(eth, now: TradeFixtures.now.addingTimeInterval(-31 * 60 + 300)) }
    }

    @Test func theReviewShowsHowFarAtLeastIsBelowAbout() {
        let pct = TradeGuard.percentBelow(minimum: 1_632_417, expectedHuman: "1.643909", decimals: 6)!
        #expect(abs(NSDecimalNumber(decimal: pct).doubleValue - 0.699) < 0.01)
    }
}

// MARK: - fix-ios #6: a permit is single use and short lived

@Suite struct PermitTests {
    private func permit() async throws -> (SendPermit, EvmTx) {
        let build = try TradeFixtures.build(TradeFixtures.ethToUsdc)
        let g = TradeGuard(intent: TradeFixtures.ethIntent, wallet: TradeFixtures.wallet, now: { TradeFixtures.now })
        let (p, r) = try await SendGuard.issue(for: build.steps[0], in: build, verifier: g, authenticator: FakeAuthenticator())
        return (p, r.tx)
    }

    /// The reviewer's proof: "one permit, one Face ID: sends accepted = 2". Now 1.
    @Test func onePermitSendsOnce() async throws {
        let (p, tx) = try await permit()
        let signer = MockSigner(address: TradeFixtures.wallet)
        _ = try await signer.send(tx, permit: p)
        await #expect(throws: SendRefusal.permitUsed) { _ = try await signer.send(tx, permit: p) }
        #expect(signer.sent.count == 1)
    }

    @Test func aFailedSendStillUsesThePermit() async throws {
        let (p, tx) = try await permit()
        let signer = MockSigner(address: nil) // floor passes, then "not signed in"
        await #expect(throws: SendRefusal.noAccount) { _ = try await signer.send(tx, permit: p) }
        signer.address = TradeFixtures.wallet
        await #expect(throws: SendRefusal.permitUsed) { _ = try await signer.send(tx, permit: p) }
        #expect(signer.sent.isEmpty)
    }

    @Test func aPermitExpiresAfterSixtySeconds() async throws {
        let (p, tx) = try await permit()
        #expect(throws: SendRefusal.permitExpired) {
            try SendFloor.check(tx, permit: p, uptime: p.issuedUptime + SendPermit.lifetime + 1)
        }
        try SendFloor.check(tx, permit: p, uptime: p.issuedUptime + SendPermit.lifetime - 1)
    }
}

// MARK: - fix-ios #8: one account, one wallet

@MainActor @Suite struct OneWalletTests {
    @Test func theMismatchSaysWhichIsWhich() {
        #expect(WalletMatch.mismatch(account: nil, wallet: TradeFixtures.wallet) == nil)
        #expect(WalletMatch.mismatch(account: TradeFixtures.wallet.uppercased().replacingOccurrences(of: "0X", with: "0x"), wallet: TradeFixtures.wallet) == nil)
        let text = WalletMatch.mismatch(account: "0x1111111111111111111111111111111111111111", wallet: TradeFixtures.wallet)
        #expect(text?.contains("0x1111…1111") == true)
        #expect(text?.contains(WalletAddress.short(TradeFixtures.wallet)) == true)
    }

    @Test func theTradeSheetDoesNotOpenForAnotherWallet() async {
        let api = StubSwapAPI()
        let signer = MockSigner(address: TradeFixtures.wallet)
        let model = TradeModel(symbol: "ETH", price: 1643.9, api: api, receipts: FakeReceipts(), authenticator: FakeAuthenticator(),
                               nonces: FakeNonces(), hold: MemorySendHoldStore(), now: { TradeFixtures.now }, signer: { signer }, balanceReader: nil)
        model.accountAddress = { "0x1111111111111111111111111111111111111111" }
        #expect(!model.walletReady)
        model.usdText = "5"
        await model.review()
        guard case .problem(let text) = model.stage else { Issue.record("not stopped: \(model.stage)"); return }
        #expect(text.contains("0x1111…1111"))
        #expect(model.build == nil)
        model.accountAddress = { TradeFixtures.wallet }
        #expect(model.walletReady)
    }
}

// MARK: - fix-ios #9: money sentences need two sources

struct FakeReading: ReceiptReading {
    var answer: Result<EvmReceipt?, Error>
    func receipt(_ hash: String) async throws -> EvmReceipt? { try answer.get() }
}

@MainActor @Suite struct TwoSourceTests {
    private func run(primaryOK: Bool, second: Result<EvmReceipt?, Error>) async throws -> (SwapExecutor.Phase, MockSigner) {
        let signer = MockSigner(address: TradeFixtures.wallet)
        let receipts = TwoSourceReceipts(primary: FakeReceipts(succeeded: [primaryOK]), second: FakeReading(answer: second),
                                         attempts: 3, sleep: { _ in })
        let e = SwapExecutor(build: try TradeFixtures.build(TradeFixtures.ethToUsdc), intent: TradeFixtures.ethIntent, signer: signer,
                             api: StubSwapAPI(), receipts: receipts, authenticator: FakeAuthenticator(),
                             nonces: FakeNonces(), hold: MemorySendHoldStore(), now: { TradeFixtures.now }, sleep: { _ in })
        await e.confirm()
        return (e.phase, signer)
    }

    private func mined(_ ok: Bool) -> EvmReceipt {
        EvmReceipt(transactionHash: "0x" + String(repeating: "ab", count: 32), succeeded: ok, blockNumber: 2)
    }

    private let unconfirmed = TradeFailure(what: "We could not confirm what happened.",
                                           money: "Your money may have moved. Check this transaction before trying again.",
                                           hash: "0x" + String(repeating: "ab", count: 32))

    @Test func bothAgreeOnSuccess() async throws {
        let (phase, _) = try await run(primaryOK: true, second: .success(mined(true)))
        guard case .done = phase else { Issue.record("not done: \(phase)"); return }
    }

    @Test func bothAgreeOnARevert() async throws {
        let (phase, _) = try await run(primaryOK: false, second: .success(mined(false)))
        guard case .failed(let f) = phase else { Issue.record("not failed"); return }
        #expect(f.money.contains("still in your wallet"))
    }

    /// One RPC saying "reverted" is not enough to tell someone their money is safe.
    @Test(arguments: [true, false])
    func aDisagreementOrSilenceIsUnconfirmed(_ primaryOK: Bool) async throws {
        for second: Result<EvmReceipt?, Error> in [.success(mined(!primaryOK)), .success(nil), .failure(EvmRPCError.offline)] {
            let (phase, signer) = try await run(primaryOK: primaryOK, second: second)
            #expect(phase == .failed(unconfirmed))
            #expect(signer.sent.count == 1)
        }
    }
}

// MARK: - fix-ios #10 / #11: the review's remaining mutations

@Suite struct ReviewMutationTests {
    private let eth = try! TradeFixtures.build(TradeFixtures.ethToUsdc)
    private func refusal(_ b: SwapBuild, now: Date = TradeFixtures.now) -> GuardRefusal? {
        do {
            _ = try TradeGuard(intent: TradeFixtures.ethIntent, wallet: TradeFixtures.wallet, now: { now }).verify(step: b.steps[0], in: b)
            return nil
        } catch { return error as? GuardRefusal }
    }
    private var data: String { eth.steps[0].tx.data! }
    private func word(_ v: String) -> String { String(repeating: "0", count: 64 - v.count) + v }

    @Test func trailingBytesAfterTheMulticallAreRefused() {
        #expect(refusal(eth.with(step: 0, data: data + "00")) == .malformed)
        #expect(refusal(eth.with(step: 0, data: data + String(repeating: "0", count: 64))) == .malformed)
    }

    @Test func aPoolFeeTheServerNeverScansIsRefused() throws {
        // The fixture's pool tier (one of 100/500/3000/10000) → 5000 (0x1388), which no pool uses.
        let tier = try #require(["64", "1f4", "bb8", "2710"].map(word).first { data.contains($0) })
        #expect(refusal(eth.with(step: 0, data: data.replacingOccurrences(of: tier, with: word("1388")))) == .swapShape)
    }

    @Test func refusedButUntestedBeforeNowStayRefused() {
        let w = "7eca937acc3e65a7f12bf50dba2015e551ab261c"
        // exactInputSingle recipient a third party instead of ADDRESS_THIS.
        #expect(refusal(eth.with(step: 0, data: data.replacingOccurrences(of: word("2"), with: word("1111111111111111111111111111111111111111")))) != nil)
        // Deadline in 1970.
        #expect(refusal(eth, now: Date(timeIntervalSince1970: 1_796_061_022 + 3600)) == .expired)
        // Native value as hex is the same amount: accepted and rebuilt as decimal; with a space or ".0" refused.
        #expect(refusal(eth.with(step: 0, value: "0x38d7ea4c68000")) == nil)
        #expect(refusal(eth.with(step: 0, value: "1000000000000000.0")) == .nativeValue)
        #expect(refusal(eth.with(step: 0, value: " 1000000000000000")) == .nativeValue)
        // Dirty upper bytes in the recipient's address word.
        #expect(refusal(eth.with(step: 0, data: data.replacingOccurrences(of: "000000000000000000000000" + w, with: "0000000000000000000000ff" + w))) != nil)
        // Odd-length hex and "0x" alone.
        #expect(refusal(eth.with(step: 0, data: data + "0")) != nil)
        #expect(refusal(eth.with(step: 0, data: "0x")) == .emptyCalldata)
        // `to` in another case is the same address (accepted, compared canonically).
        #expect(refusal(eth.with(step: 0, to: PinnedBase.router.uppercased().replacingOccurrences(of: "0X", with: "0x"))) == nil)
    }
}

// MARK: - fix-ios #10: cancel during "Try again"

final class CancellingSwapAPI: SwapAPI, @unchecked Sendable {
    var answer: SwapRefreshResponse
    var onRefresh: (@MainActor () -> Void)?
    init(answer: SwapRefreshResponse) { self.answer = answer }
    func build(sell: String, buy: String, amountHuman: String, from: String) async throws -> SwapBuildResponse {
        .built(try TradeFixtures.build(TradeFixtures.usdcToEth))
    }
    func refresh(_ recipe: SwapRefreshRecipe, from: String) async throws -> SwapRefreshResponse {
        if let onRefresh { await MainActor.run { onRefresh() } }
        return answer
    }
}

@MainActor @Suite struct CancelDuringRetryTests {
    @Test func aCancelDuringARequoteIsNotOverwritten() async throws {
        let swapData = try TradeFixtures.build(TradeFixtures.usdcToEth).steps[1].tx.data!
        let fresh = try SwapWire.refresh(Data(TradeFixtures.refreshSwap(data: swapData).utf8))
        let api = CancellingSwapAPI(answer: .blocked(SwapBlocked(kind: "policy", reasons: ["x"])))
        let signer = MockSigner(address: TradeFixtures.wallet)
        let e = SwapExecutor(build: try TradeFixtures.build(TradeFixtures.usdcToEth), intent: TradeFixtures.usdcIntent, signer: signer,
                             api: api, receipts: FakeReceipts(), authenticator: FakeAuthenticator(),
                             nonces: FakeNonces(), hold: MemorySendHoldStore(), now: { TradeFixtures.now }, sleep: { _ in })
        await e.confirm() // approval sent; the re-quote is "blocked": failed
        api.answer = fresh
        api.onRefresh = { e.cancel() }
        await e.refreshSwap() // "Try again", cancelled while the answer is in flight
        #expect(e.phase == .failed(TradeFailure(what: "You stopped the trade.", money: "The approval went through; the swap did not. Your USDC is still in your wallet.")))
        await e.confirm()
        #expect(signer.sent.count == 1)
    }
}
