import Foundation
import Testing
@testable import Pantessa

// Wallet tab (2026-12-01): the send guard, the send executor, and the tab's read.
// No network, no real key, nothing signed: `MockSigner`, a fake authenticator, fakes.
// The hashes and calldata below were produced with viem 2 (the site's own library).

private let me = TradeFixtures.wallet
private let friend = "0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed"
private let rich = TransferBalances(token: 12_500_000, eth: 4_213_000_000_000_000)
private let richEth = TransferBalances(token: 4_213_000_000_000_000, eth: 4_213_000_000_000_000)

private func usdc(_ amount: String = "5", to: String = friend, from: String = me) -> TransferIntent {
    TransferIntent(token: "USDC", amountHuman: amount, to: to, from: from)
}

private func eth(_ amount: String = "0.004", to: String = friend) -> TransferIntent {
    TransferIntent(token: "ETH", amountHuman: amount, to: to, from: me)
}

private func refusal(_ intent: TransferIntent, _ balances: TransferBalances = rich, wallet: String = me) -> TransferRefusal? {
    do { _ = try TransferGuard(wallet: wallet).verify(intent, balances: balances); return nil }
    catch let r as TransferRefusal { return r }
    catch { return nil }
}

// MARK: - Keccak and the address checksum

@Suite struct KeccakTests {
    private func hex(_ text: String) -> String { Keccak256.hex(Array(text.utf8)) }

    @Test func publishedVectors() {
        #expect(hex("") == "c5d2460186f7233c927e7db2dcc703c0e500b653ca82273b7bfad8045d85a470")
        #expect(hex("abc") == "4e03657aea45a94fc7d47ba826c8d667c0d1e6e33a64a036ec44f58fa12d6c45")
    }

    /// One byte under a block, exactly a block, and more than a block (the padding's edges).
    @Test func blockEdges() {
        #expect(hex(String(repeating: "a", count: 135)) == "34367dc248bbd832f4e3e69dfaac2f92638bd0bbd18f2912ba4ef454919cf446")
        #expect(hex(String(repeating: "a", count: 136)) == "a6c4d403279fe3e0af03729caada8374b5ca54d8065329a3ebcaeb4b60aa386e")
        #expect(hex(String(repeating: "a", count: 200)) == "96ea54061def936c4be90b518992fdc6f12f535068a256229aca54267b4d084d")
    }

    /// EIP-55's own test addresses, and two this app uses.
    @Test func checksumsMatchTheStandard() {
        for address in ["0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed", "0xfB6916095ca1df60bB79Ce92cE3Ea74c37c5d359",
                        "0xdbF03B407c01E7cD3CBea99509d93f8DDDC8C6FB", "0xD1220A0cf47c7B9Be7A2E6BA89F429762e7b9aDb",
                        "0x7eCA937acC3E65a7f12bF50dBA2015E551Ab261c", "0x8f3A41C07D2BE95a66F01C2d94E7b35A0c1d2e4F"] {
            #expect(EIP55.checksummed(address.lowercased()) == address)
            #expect(EIP55.accepts(address))
            #expect(EIP55.accepts(address.lowercased()))
            #expect(EIP55.accepts("0x" + address.dropFirst(2).uppercased()))
        }
    }

    @Test func oneWrongCapitalIsRefused() {
        #expect(!EIP55.accepts("0x5aaeb6053F3E94C9b9A09f33669435E7Ef1BeAed"))
        #expect(!EIP55.accepts("0x5AAeb6053F3E94C9b9A09f33669435E7Ef1BeAed"))
        #expect(!EIP55.accepts("0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAe"))
        #expect(!EIP55.accepts("5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed"))
    }
}

// MARK: - The guard

@Suite struct TransferGuardTests {
    @Test func usdcSendIsExactlyViemsTransfer() throws {
        let reading = try TransferGuard(wallet: me).verify(usdc("5"), balances: rich)
        #expect(reading.tx == EvmTx(
            to: PinnedBase.usdc,
            data: "0xa9059cbb0000000000000000000000005aaeb6053f3e94c9b9a09f33669435e7ef1beaed00000000000000000000000000000000000000000000000000000000004c4b40",
            value: "0", chainId: 8453))
        #expect(reading.line == "Send 5 USDC to 0x5aAe…eAed")
        #expect(reading.recipient == friend)
        #expect(reading.atoms == 5_000_000)

        let odd = try TransferGuard(wallet: me).verify(usdc("12.345678", to: "0xfb6916095ca1df60bb79ce92ce3ea74c37c5d359"), balances: TransferBalances(token: 99_000_000, eth: 1))
        #expect(odd.tx.data == "0xa9059cbb000000000000000000000000fb6916095ca1df60bb79ce92ce3ea74c37c5d3590000000000000000000000000000000000000000000000000000000000bc614e")
        #expect(odd.recipient == "0xfB6916095ca1df60bB79Ce92cE3Ea74c37c5d359")
        #expect(odd.amountHuman == "12.345678")
    }

    /// Native ETH goes straight to the person: no calldata, and never to the WETH contract.
    @Test func ethSendGoesToTheRecipientWithNoCalldata() throws {
        let reading = try TransferGuard(wallet: me).verify(eth("0.004"), balances: richEth)
        #expect(reading.tx == EvmTx(to: friend.lowercased(), data: nil, value: "4000000000000000", chainId: 8453))
        #expect(reading.tx.to != PinnedBase.weth)
        #expect(reading.amountHuman == "0.004")
        #expect(reading.line == "Send 0.004 ETH to 0x5aAe…eAed")
    }

    @Test func amountsAreReadExactlyOrRefused() {
        #expect(refusal(usdc("")) == .amountUnreadable)
        #expect(refusal(usdc(".")) == .amountUnreadable)
        #expect(refusal(usdc("5 ")) == .amountUnreadable)
        #expect(refusal(usdc("-5")) == .amountUnreadable)
        #expect(refusal(usdc("1e3")) == .amountUnreadable)
        #expect(refusal(usdc("1,5")) == .amountUnreadable)
        #expect(refusal(usdc("1.2.3")) == .amountUnreadable)
        #expect(refusal(usdc("５")) == .amountUnreadable)          // fullwidth digit
        #expect(refusal(usdc("٥")) == .amountUnreadable)           // Arabic-Indic digit
        #expect(refusal(usdc("0")) == .amountZero)
        #expect(refusal(usdc("0.000000")) == .amountZero)
        #expect(refusal(usdc("0.0000001")) == .amountTooPrecise(symbol: "USDC", decimals: 6))
        #expect(refusal(usdc("0.000001")) == nil)
        #expect(refusal(usdc(".5")) == nil)
        #expect(refusal(usdc("5.")) == nil)
        #expect(refusal(usdc("0005")) == nil)
    }

    /// What the review shows is written from the digits that are signed, at any length.
    @Test func theAmountShownIsExactToTheLastWei() throws {
        let big = TransferBalances(token: Decimal(string: "9000000000000000000")!, eth: Decimal(string: "9000000000000000000")!)
        for human in ["1.000000000000000001", "0.999999999999999999", "1.234567890123456789", "0.000000000000000001", "8"] {
            let reading = try TransferGuard(wallet: me).verify(eth(human), balances: big)
            #expect(reading.amountHuman == human)
            #expect(reading.tx.value == (try TransferGuard.atomDigits(human, token: reading.token)))
        }
        #expect(TransferGuard.human(fromAtomDigits: "1000000000000000001", decimals: 18) == "1.000000000000000001")
        #expect(TransferGuard.human(fromAtomDigits: "999999999999999999", decimals: 18) == "0.999999999999999999")
        #expect(TransferGuard.human(fromAtomDigits: "1", decimals: 6) == "0.000001")
        #expect(TransferGuard.human(fromAtomDigits: "5000000", decimals: 6) == "5")
        #expect(TransferGuard.human(fromAtomDigits: "0", decimals: 6) == "0")
        #expect(TransferGuard.human(fromAtomDigits: "12", decimals: 0) == "12")
    }

    @Test func leadingZerosNeverChangeTheAmount() throws {
        let a = try TransferGuard(wallet: me).verify(usdc("0005.50"), balances: rich)
        let b = try TransferGuard(wallet: me).verify(usdc("5.5"), balances: rich)
        #expect(a.tx == b.tx)
        #expect(a.amountHuman == "5.5")
    }

    @Test func recipientsThatAreNotAPersonsWalletAreRefused() {
        #expect(refusal(usdc(to: "0x1234")) == .recipientUnreadable)
        #expect(refusal(usdc(to: "vitalik.eth")) == .recipientUnreadable)
        #expect(refusal(usdc(to: "0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAeg")) == .recipientUnreadable)
        #expect(refusal(usdc(to: "0x5aaeb6053F3E94C9b9A09f33669435E7Ef1BeAed")) == .recipientChecksum)
        #expect(refusal(usdc(to: me)) == .recipientIsYou)
        #expect(refusal(usdc(to: me.lowercased())) == .recipientIsYou)
        #expect(refusal(usdc(to: PinnedBase.usdc)) == .recipientNotAWallet("the USDC token contract"))
        #expect(refusal(usdc(to: "0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913")) == .recipientNotAWallet("the USDC token contract"))
        #expect(refusal(usdc(to: PinnedBase.weth)) == .recipientNotAWallet("the WETH token contract"))
        #expect(refusal(usdc(to: PinnedBase.router)) == .recipientNotAWallet("the Uniswap router"))
        #expect(refusal(usdc(to: "0x0000000000000000000000000000000000000000")) == .recipientNotAWallet("the zero address"))
        #expect(refusal(usdc(to: "0x000000000000000000000000000000000000dEaD")) == .recipientNotAWallet("a burn address"))
        #expect(refusal(usdc(to: "  " + friend + "\n")) == nil)
    }

    @Test func onlyTheSigningWalletAndThePinnedTokens() {
        #expect(refusal(TransferIntent(token: "DAI", amountHuman: "5", to: friend, from: me)) == .unsupportedToken)
        #expect(refusal(TransferIntent(token: "WETH", amountHuman: "5", to: friend, from: me)) == .unsupportedToken)
        #expect(refusal(usdc(from: "0x1111111111111111111111111111111111111111")) == .otherWallet)
        #expect(refusal(usdc(), wallet: "0x1111111111111111111111111111111111111111") == .otherWallet)
        #expect(refusal(usdc(), wallet: "") == .otherWallet)
    }

    @Test func balancesAndTheFee() {
        #expect(refusal(usdc("12.5")) == nil)
        #expect(refusal(usdc("12.500001")) == .moreThanBalance(symbol: "USDC"))
        #expect(refusal(usdc("5"), TransferBalances(token: 12_500_000, eth: 0)) == .noFee)
        // ETH: the reserve (0.00001) has to stay.
        #expect(refusal(eth("0.004213"), richEth) == .keepTheFee)
        #expect(refusal(eth("0.004204"), richEth) == .keepTheFee)
        #expect(refusal(eth("0.004203"), richEth) == nil)
        #expect(refusal(eth("1"), richEth) == .moreThanBalance(symbol: "ETH"))
    }

    @Test func aTamperedTransactionFailsTheReadBack() throws {
        let token = try #require(PinnedBase.token("USDC"))
        let good = try TransferGuard(wallet: me).verify(usdc("5"), balances: rich).tx
        let to = friend.lowercased()
        func reads(_ tx: EvmTx, atoms: Decimal = 5_000_000) -> Bool {
            (try? TransferGuard.readBack(tx, token: token, recipient: to, atoms: atoms)) != nil
        }
        #expect(reads(good))
        #expect(!reads(good, atoms: 5_000_001))
        #expect(!reads(EvmTx(to: PinnedBase.weth, data: good.data, value: "0", chainId: 8453)))
        #expect(!reads(EvmTx(to: good.to, data: good.data, value: "1", chainId: 8453)))
        #expect(!reads(EvmTx(to: good.to, data: good.data, value: "0", chainId: 1)))
        #expect(!reads(EvmTx(to: good.to, data: good.data! + "00", value: "0", chainId: 8453)))
        #expect(!reads(EvmTx(to: good.to, data: good.data!.replacingOccurrences(of: "a9059cbb", with: "095ea7b3"), value: "0", chainId: 8453)))
        #expect(!reads(EvmTx(to: good.to, data: good.data!.replacingOccurrences(of: "5aaeb605", with: "5aaeb606"), value: "0", chainId: 8453)))
        // ETH: any calldata at all, or a different value or recipient.
        let native = try #require(PinnedBase.token("ETH"))
        func readsEth(_ tx: EvmTx) -> Bool {
            (try? TransferGuard.readBack(tx, token: native, recipient: to, atoms: 4_000_000_000_000_000)) != nil
        }
        #expect(readsEth(EvmTx(to: to, data: nil, value: "4000000000000000", chainId: 8453)))
        #expect(!readsEth(EvmTx(to: to, data: "0x", value: "4000000000000000", chainId: 8453)))
        #expect(!readsEth(EvmTx(to: to, data: nil, value: "4000000000000001", chainId: 8453)))
        #expect(!readsEth(EvmTx(to: PinnedBase.weth, data: nil, value: "4000000000000000", chainId: 8453)))
    }

    @Test func wordsAndDigits() throws {
        #expect(TransferGuard.word(fromDecimal: "0") == String(repeating: "0", count: 64))
        #expect(TransferGuard.word(fromDecimal: "255") == String(repeating: "0", count: 62) + "ff")
        #expect(TransferGuard.word(fromDecimal: "5000000")?.hasSuffix("4c4b40") == true)
        // 2^256 − 1 fits; 2^256 does not.
        #expect(TransferGuard.word(fromDecimal: "115792089237316195423570985008687907853269984665640564039457584007913129639935") == String(repeating: "f", count: 64))
        #expect(TransferGuard.word(fromDecimal: "115792089237316195423570985008687907853269984665640564039457584007913129639936") == nil)
        #expect(TransferGuard.word(fromDecimal: "12a") == nil)
        let usdc = try #require(PinnedBase.token("USDC"))
        #expect(try TransferGuard.atomDigits("0.25", token: usdc) == "250000")
        #expect(try TransferGuard.atomDigits("1", token: usdc) == "1000000")
        // The word and the app's own hex reader agree on every value tried.
        for digits in ["1", "9", "10", "4000000000000000", "12345678901234567890123456789012345678"] {
            let word = try #require(TransferGuard.word(fromDecimal: digits))
            #expect(EvmRPC.decimal(word) == digits)
        }
    }

    @Test func scannedAndPastedCodes() throws {
        #expect(try TransferGuard.recipient(fromScan: friend) == friend)
        #expect(try TransferGuard.recipient(fromScan: " \(friend)\n") == friend)
        #expect(try TransferGuard.recipient(fromScan: "ethereum:\(friend)") == friend)
        #expect(try TransferGuard.recipient(fromScan: "ethereum:\(friend)@8453") == friend)
        #expect(try TransferGuard.recipient(fromScan: "ETHEREUM:pay-\(friend)@8453?value=1e18") == friend)
        func why(_ payload: String) -> TransferRefusal? {
            do { _ = try TransferGuard.recipient(fromScan: payload); return nil } catch { return error as? TransferRefusal }
        }
        #expect(why("ethereum:\(friend)@1") == .otherNetwork)
        #expect(why("ethereum:\(friend)@8453x") == .codeUnreadable)
        // A token-transfer code names the token contract first: never taken as the recipient.
        #expect(why("ethereum:\(PinnedBase.usdc)@8453/transfer?address=\(friend)&uint256=5e6") == .codeUnreadable)
        #expect(why("https://example.com/\(friend)") == .recipientUnreadable)
        #expect(why("bitcoin:bc1qxy2kgdygjrsqtzq2n0yrf2493p83kkfjhx0wlh") == .recipientUnreadable)
        #expect(why("ethereum:0x5aaeb6053F3E94C9b9A09f33669435E7Ef1BeAed") == .recipientChecksum)
    }

    @Test func everyRefusalSaysSomethingPlain() {
        let all: [TransferRefusal] = [.unsupportedToken, .otherWallet, .amountUnreadable, .amountTooPrecise(symbol: "USDC", decimals: 6),
                                      .amountZero, .recipientUnreadable, .recipientChecksum, .recipientIsYou, .recipientNotAWallet("x"),
                                      .otherNetwork, .codeUnreadable, .moreThanBalance(symbol: "ETH"), .keepTheFee, .noFee, .selfCheck]
        for refusal in all {
            #expect(refusal.sentence.count > 20)
            #expect(refusal.sentence.hasSuffix("."))
        }
        #expect(Set(all.map(\.sentence)).count == all.count)
    }
}

// MARK: - The permit

@Suite struct TransferPermitTests {
    @Test func aPermitIsForExactlyTheTransactionThatWasRead() async throws {
        let issued = try await SendGuard.issue(forTransfer: usdc(), verifier: TransferGuard(wallet: me), balances: rich,
                                               authenticator: FakeAuthenticator())
        #expect(issued.permit.tx == issued.reading.tx)
        #expect(SendGuard.reason(for: issued.reading) == "Send 5 USDC to 0x5aAe…eAed")
        let signer = MockSigner(address: me)
        // Any other transaction is refused with this permit; the right one goes once.
        let other = try TransferGuard(wallet: me).verify(usdc("6"), balances: rich).tx
        await #expect(throws: SendRefusal.noPermit) { _ = try await signer.send(other, permit: issued.permit) }
        _ = try await signer.send(issued.permit.tx, permit: issued.permit)
        await #expect(throws: SendRefusal.permitUsed) { _ = try await signer.send(issued.permit.tx, permit: issued.permit) }
        #expect(signer.sent == [issued.reading.tx])
    }

    @Test func noFaceIDNoPermit() async {
        for problem in [DeviceAuthProblem.unavailable, .cancelled, .failed] {
            await #expect(throws: TransferGuardError.notAuthenticated(problem)) {
                _ = try await SendGuard.issue(forTransfer: usdc(), verifier: TransferGuard(wallet: me), balances: rich,
                                              authenticator: FakeAuthenticator(result: problem))
            }
        }
    }

    @Test func aRefusedSendNeverAsksForFaceID() async {
        final class Counting: DeviceAuthenticator, @unchecked Sendable {
            var asked = 0
            func authenticate(reason: String) async throws { asked += 1 }
        }
        let auth = Counting()
        await #expect(throws: TransferGuardError.refused(.moreThanBalance(symbol: "USDC"))) {
            _ = try await SendGuard.issue(forTransfer: usdc("13"), verifier: TransferGuard(wallet: me), balances: rich, authenticator: auth)
        }
        #expect(auth.asked == 0)
    }
}

// MARK: - The executor

private struct FakeBalances: TransferBalanceSource {
    final class Box: @unchecked Sendable {
        var answers: [Result<TransferBalances, Error>]
        var reads = 0
        init(_ answers: [Result<TransferBalances, Error>]) { self.answers = answers }
    }
    let box: Box
    init(_ answers: Result<TransferBalances, Error>...) { box = Box(answers) }
    func balances(of address: String, token: PinnedBase.Token) async throws -> TransferBalances {
        let answer = box.answers[min(box.reads, box.answers.count - 1)]
        box.reads += 1
        return try answer.get()
    }
}

// `FakeNonces` and `UnconfirmedReceipts` are in TradeHoldTests.swift, shared with the trade sheet.

@MainActor @Suite struct SendExecutorTests {
    private let hold = MemorySendHoldStore()
    private let nonces = FakeNonces()
    private static let noon = Date(timeIntervalSince1970: 1_800_000_000)

    private func executor(_ intent: TransferIntent = usdc(), signer: WalletSigner, balances: FakeBalances = FakeBalances(.success(rich)),
                          receipts: ReceiptSource = FakeReceipts(succeeded: [true]),
                          auth: DeviceAuthenticator = FakeAuthenticator()) throws -> SendExecutor {
        let reading = try TransferGuard(wallet: me).verify(intent, balances: rich)
        return SendExecutor(intent: intent, reading: reading, signer: signer, balances: balances, receipts: receipts,
                            authenticator: auth, nonces: nonces, hold: hold, now: { Self.noon })
    }

    /// Confirm is busy from the instant it is pressed, before any task runs.
    @Test func confirmIsClaimedSynchronously() async throws {
        let signer = MockSigner(address: me)
        let x = try executor(signer: signer)
        #expect(x.claim())
        #expect(x.isBusy)
        #expect(!x.claim())          // a second press in the same moment
        await x.confirm()            // and a second task: nothing
        #expect(signer.sent.isEmpty)
        await x.run()
        #expect(signer.sent.count == 1)
        await x.run()
        #expect(signer.sent.count == 1)
    }

    /// A clean send leaves no marker; a lost answer leaves one with the nonce it would have used.
    @Test func onlyAnUnseenOutcomeLeavesAMarker() async throws {
        let clean = try executor(signer: MockSigner(address: me))
        await clean.confirm()
        #expect(hold.marker == nil)
        let rejected = try executor(signer: MockSigner(address: me), receipts: FakeReceipts(succeeded: [false]))
        await rejected.confirm()
        #expect(hold.marker == nil)

        let lost = try executor(signer: ThrowAfterBroadcastSigner())
        await lost.confirm()
        #expect(hold.marker == SendHoldMarker(address: me, nonce: 7, at: Self.noon))

        hold.marker = nil
        let unconfirmed = try executor(signer: MockSigner(address: me), receipts: UnconfirmedReceipts())
        await unconfirmed.confirm()
        #expect(hold.marker?.nonce == 7)

        // Changed on purpose 2026-12-01 (security.md M2): with no node to ask this used to
        // send and leave a marker with no number. Now nothing is sent and nothing is held.
        hold.marker = nil
        nonces.box.counts = nil
        let blindSigner = ThrowAfterBroadcastSigner()
        let blind = try executor(signer: blindSigner)
        await blind.confirm()
        #expect(blindSigner.broadcast.isEmpty)
        #expect(hold.marker == nil)
    }

    @Test func oneConfirmOneSend() async throws {
        let signer = MockSigner(address: me)
        let x = try executor(signer: signer)
        await x.confirm()
        #expect(x.phase == .done("0x" + String(repeating: "ab", count: 32)))
        #expect(signer.sent == [x.reading.tx])
        // Confirming again sends nothing more.
        await x.confirm()
        x.tryAgain()
        #expect(signer.sent.count == 1)
    }

    @Test func closingFaceIDLeavesItReadyAndSendsNothing() async throws {
        let signer = MockSigner(address: me)
        let x = try executor(signer: signer, auth: FakeAuthenticator(result: .cancelled))
        await x.confirm()
        #expect(x.phase == .ready)
        #expect(signer.sent.isEmpty)
        #expect(!x.handedToSigner)
    }

    @Test func noPasscodeMeansNoSend() async throws {
        let signer = MockSigner(address: me)
        let x = try executor(signer: signer, auth: FakeAuthenticator(result: .unavailable))
        await x.confirm()
        guard case .failed(let f) = x.phase else { Issue.record("phase \(x.phase)"); return }
        #expect(f.what == DeviceAuthProblem.unavailable.sentence)
        #expect(f.money == "Nothing was sent.")
        #expect(!f.canRetry)
        #expect(signer.sent.isEmpty)
    }

    /// The balance is read again at confirm: money that left since the review stops the send.
    @Test func aBalanceThatDroppedSinceTheReviewStopsTheSend() async throws {
        let signer = MockSigner(address: me)
        let x = try executor(signer: signer, balances: FakeBalances(.success(TransferBalances(token: 1_000_000, eth: 1))))
        await x.confirm()
        guard case .failed(let f) = x.phase else { Issue.record("phase \(x.phase)"); return }
        #expect(f.what == TransferRefusal.moreThanBalance(symbol: "USDC").sentence)
        #expect(f.money == "Nothing was sent.")
        #expect(signer.sent.isEmpty)
    }

    @Test func anUnreadBalanceCanBeTriedAgain() async throws {
        let signer = MockSigner(address: me)
        let x = try executor(signer: signer, balances: FakeBalances(.failure(EvmRPCError.offline), .success(rich)))
        await x.confirm()
        guard case .failed(let f) = x.phase else { Issue.record("phase \(x.phase)"); return }
        #expect(f.canRetry && f.money == "Nothing was sent.")
        x.tryAgain()
        #expect(x.phase == .ready)
        await x.confirm()
        #expect(signer.sent.count == 1)
    }

    /// The send throws after it went out: unknown, terminal, never "nothing was sent".
    @Test func aSendThatThrowsIsUnknownAndTerminal() async throws {
        let signer = ThrowAfterBroadcastSigner()
        let x = try executor(signer: signer)
        await x.confirm()
        #expect(signer.broadcast.count == 1)
        guard case .failed(let f) = x.phase else { Issue.record("phase \(x.phase)"); return }
        #expect(f.what == "We could not confirm whether your send went out.")
        #expect(f.money == "Check your wallet's activity before trying again.")
        #expect(!f.canRetry && f.hash == nil)
        #expect(f.walletLink?.absoluteString == "https://basescan.org/address/\(me)")
        await x.confirm()
        x.tryAgain()
        await x.confirm()
        #expect(signer.broadcast.count == 1)
        #expect(x.phase == .failed(f))
    }

    @Test func receiptsThatDisagreeOrFail() async throws {
        let a = try executor(signer: MockSigner(address: me), receipts: UnconfirmedReceipts())
        await a.confirm()
        guard case .failed(let unconfirmed) = a.phase else { Issue.record("phase \(a.phase)"); return }
        #expect(unconfirmed.what == "We could not confirm what happened.")
        #expect(unconfirmed.hash != nil && !unconfirmed.canRetry)

        // Changed on purpose 2026-12-01 (security.md L2): the three sends here share one
        // hold, and the unconfirmed one leaves its marker. Confirm now refuses while a
        // marker for this wallet is there, so the marker is put away between the cases
        // (on a phone, Review settles it before a new executor exists).
        hold.marker = nil
        let b = try executor(signer: MockSigner(address: me), receipts: FakeReceipts(succeeded: [false]))
        await b.confirm()
        guard case .failed(let rejected) = b.phase else { Issue.record("phase \(b.phase)"); return }
        #expect(rejected.what == "The network rejected the send.")
        #expect(rejected.money.contains("USDC is still in your wallet"))

        var late = FakeReceipts(succeeded: [true])
        late.timeout = true
        hold.marker = nil
        let c = try executor(signer: MockSigner(address: me), receipts: late)
        await c.confirm()
        guard case .failed(let unseen) = c.phase else { Issue.record("phase \(c.phase)"); return }
        #expect(unseen.what.contains("could not see it confirm"))
        #expect(!unseen.canRetry)
    }
}

// MARK: - The sheet's model

@MainActor @Suite struct SendModelTests {
    private let hold = MemorySendHoldStore()
    private let nonces = FakeNonces()
    final class Clock: @unchecked Sendable { var now = Date(timeIntervalSince1970: 1_800_000_000) }
    private let clock = Clock()

    private func model(signer: WalletSigner? = MockSigner(address: me), balances: FakeBalances = FakeBalances(.success(rich)),
                       decimalMark: String = ".") -> SendModel {
        let m = SendModel(signer: { signer }, balances: balances, receipts: FakeReceipts(succeeded: [true]),
                          authenticator: FakeAuthenticator(), nonces: nonces, hold: hold, now: { [clock] in clock.now },
                          decimalMark: decimalMark)
        m.accountAddress = { nil }
        return m
    }

    /// A comma is the point only where this iPhone's own keyboard types one.
    @Test func aCommaIsAPointOnlyWhereThePhoneTypesOne() {
        let comma = model(decimalMark: ",")
        comma.amountText = "0,5"
        #expect(comma.amountHuman == "0.5")
        comma.amountText = "1,000.5"
        #expect(comma.amountHuman == "1,000.5")   // not guessed: the guard refuses it
        comma.amountText = "1,0,5"
        #expect(comma.amountHuman == "1,0,5")
        let point = model(decimalMark: ".")
        point.amountText = "1,234"
        #expect(point.amountHuman == "1,234")     // a pasted thousand is never read as 1.234
    }

    /// After a send whose outcome was never seen, the next Review asks Base first.
    @Test func anUnseenSendHoldsTheNextOne() async {
        let m = model()
        m.amountText = "5"
        m.recipientText = friend
        // Still pending on Base: wait.
        hold.marker = SendHoldMarker(address: me, nonce: 7, at: clock.now)
        nonces.box.counts = NonceCounts(mined: 7, pending: 8)
        await m.review()
        #expect(m.stage == .entry && m.problem == SendHold.waitSentence)
        #expect(hold.marker != nil)
        // Mined: say so once, then the next Review goes through.
        nonces.box.counts = NonceCounts(mined: 8, pending: 8)
        await m.review()
        #expect(m.stage == .entry && m.problem == SendHold.wentOutSentence)
        #expect(hold.marker == nil)
        await m.review()
        #expect(m.stage == .review)
    }

    @Test func aHoldForAnotherWalletIsNotThisOnes() async {
        let m = model()
        m.amountText = "5"
        m.recipientText = friend
        hold.marker = SendHoldMarker(address: friend, nonce: 7, at: clock.now)
        nonces.box.counts = NonceCounts(mined: 7, pending: 8)
        await m.review()
        #expect(m.stage == .review)
        #expect(hold.marker != nil)
        #expect(nonces.box.reads == 0)
    }

    @Test func holdVerdicts() {
        let at = Date(timeIntervalSince1970: 1_800_000_000)
        let marker = SendHoldMarker(address: me, nonce: 7, at: at)
        func verdict(_ mined: Int, _ pending: Int, after seconds: TimeInterval, _ m: SendHoldMarker = marker) -> SendHold.Verdict {
            SendHold.verdict(m, counts: NonceCounts(mined: mined, pending: pending), now: at + seconds)
        }
        #expect(verdict(8, 8, after: 1) == .wentOut)
        #expect(verdict(9, 9, after: 9999) == .wentOut)
        #expect(verdict(7, 8, after: 9999) == .wait)        // in the mempool, however long
        #expect(verdict(7, 7, after: 30) == .wait)          // not seen yet, too soon to say
        #expect(verdict(7, 7, after: 120) == .clear)        // never went out
        #expect(verdict(6, 6, after: 300) == .wait)         // a node behind: not proof
        #expect(verdict(6, 6, after: 600) == .clear)
        // No nonce: time only.
        let blind = SendHoldMarker(address: me, nonce: nil, at: at)
        #expect(verdict(9, 9, after: 599, blind) == .wait)
        #expect(verdict(9, 9, after: 600, blind) == .clear)
        #expect(SendHold.verdict(marker, counts: nil, now: at + 300) == .wait)
        // Changed on purpose 2026-12-01 (security.md M2): this was `.clear`. A marker that
        // has a number is never dropped while no node can be asked.
        #expect(SendHold.verdict(marker, counts: nil, now: at + 600) == .wait)
    }

    @Test func theMarkerSurvivesARelaunch() throws {
        let suite = "wallet-tab-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let marker = SendHoldMarker(address: me, nonce: 7, at: Date(timeIntervalSince1970: 1_800_000_000))
        DefaultsSendHoldStore(defaults: defaults).marker = marker
        #expect(DefaultsSendHoldStore(defaults: defaults).marker == marker)
        DefaultsSendHoldStore(defaults: defaults).marker = nil
        #expect(DefaultsSendHoldStore(defaults: defaults).marker == nil)
    }

    @Test func reviewRunsTheGuardAndSignsNothing() async {
        let signer = MockSigner(address: me)
        let m = model(signer: signer)
        m.amountText = "5"
        m.recipientText = friend
        await m.review()
        #expect(m.stage == .review)
        #expect(m.executor?.reading.line == "Send 5 USDC to 0x5aAe…eAed")
        #expect(signer.sent.isEmpty && signer.signedMessages.isEmpty)
        m.backToEntry()
        #expect(m.stage == .entry && m.executor == nil)
    }

    @Test func aBadSendStaysOnTheFormWithOneSentence() async {
        let m = model()
        m.amountText = "50"
        m.recipientText = friend
        await m.review()
        #expect(m.stage == .entry)
        #expect(m.problem == "That is more than the USDC in your wallet.")
        m.amountText = "5"
        #expect(m.problem == nil)
        m.recipientText = "0x5aaeb6053F3E94C9b9A09f33669435E7Ef1BeAed"
        await m.review()
        #expect(m.problem == TransferRefusal.recipientChecksum.sentence)
    }

    @Test func maxIsForTokensOnly() async {
        let m = model()
        await m.loadBalances()
        #expect(m.canMax)
        m.useMax()
        #expect(m.amountText == "12.5")
        #expect(m.balanceText == "12.50 USDC")
        m.symbol = "ETH"
        #expect(!m.canMax && m.amountText.isEmpty)
    }

    @Test func aDifferentAccountWalletCannotSend() async {
        let m = model()
        m.accountAddress = { "0x1111111111111111111111111111111111111111" }
        m.amountText = "5"
        m.recipientText = friend
        #expect(!m.walletReady && !m.canReview)
        await m.review()
        #expect(m.stage == .entry)
    }

    @Test func pastingACodeFillsOnlyAnAddress() {
        let m = model()
        m.takeRecipient("ethereum:\(friend)@8453")
        #expect(m.recipientText == friend && m.problem == nil)
        m.takeRecipient("ethereum:\(friend)@1")
        #expect(m.recipientText == friend)
        #expect(m.problem == TransferRefusal.otherNetwork.sentence)
    }

    @Test func aSentSendCannotBeEdited() async {
        let signer = ThrowAfterBroadcastSigner()
        let m = model(signer: signer)
        m.amountText = "5"
        m.recipientText = friend
        await m.review()
        await m.executor?.confirm()
        m.backToEntry()
        #expect(m.stage == .review)
    }
}

// MARK: - The tab's read

private final class WalletFixtureMarker {}

private func fixtureView() throws -> WalletView {
    let url = try #require(Bundle(for: WalletFixtureMarker.self).url(forResource: "wallet-view", withExtension: "json"))
    return try JSONDecoder().decode(WalletView.self, from: Data(contentsOf: url))
}

@Suite struct WalletViewTests {
    /// The shape of `GET /api/wallet` as the live site answered on 2026-12-01 (made-up numbers).
    @Test func decodesTheSitesAnswer() throws {
        let view = try fixtureView()
        #expect(view.address == "0x7eca937acc3e65a7f12bf50dba2015e551ab261c")
        #expect(view.totalUsd == 56.37)
        #expect(view.chains.map(\.id) == [8453, 1, 42161, 4663])
        #expect(view.failedChains == ["Optimism"])
        #expect(view.activity.count == 3)
        #expect(view.chains[0].holdings[0].native == true)
        #expect(view.chains[0].holdings[1].native == nil)
    }

    @Test func aBareAnswerStillDecodes() throws {
        let json = #"{"address":"0xabc","chains":[{"id":8453,"name":"Base"}]}"#
        let view = try JSONDecoder().decode(WalletView.self, from: Data(json.utf8))
        #expect(view.totalUsd == 0 && view.activity.isEmpty && view.chains[0].holdings.isEmpty)
    }

    @Test func rowsAreRichestFirstWithDustAside() throws {
        let rows = WalletHoldingRows.split(try fixtureView())
        #expect(rows.main.map { "\($0.symbol)@\($0.chain)" } == ["USDG@Robinhood Chain", "ETH@Ethereum", "USDC@Base", "ETH@Base", "AAPL@Robinhood Chain"])
        #expect(rows.main.map(\.amount) == ["1,204.50", "0.02109", "12.50", "0.004213", "0.001783"])
        // Dust goes aside; a token named like a web address is not listed at all.
        #expect(rows.small.map(\.symbol) == ["UNI"])
        #expect(rows.small[0].amount == "0.000911")
        #expect(Set((rows.main + rows.small).map(\.id)).count == 6)
    }

    @Test func amountsRoundDownAndNeverShowZero() {
        #expect(WalletBalanceText.display("0.0049999999") == "0.004999")
        #expect(WalletBalanceText.display("12.5") == "12.50")
        #expect(WalletBalanceText.display("1.99999") == "1.9999")
        #expect(WalletBalanceText.display("1234.999") == "1,234.99")
        #expect(WalletBalanceText.display("0.0000000004") == "<0.000001")
        #expect(WalletBalanceText.display("0") == nil)
        #expect(WalletBalanceText.display("abc") == nil)
        #expect(WalletBalanceText.usd(56.37) == "$56.37")
        #expect(WalletBalanceText.usd(1204) == "$1,204.00")
        #expect(WalletBalanceText.usd(0.004) == "<$0.01")
        #expect(WalletBalanceText.usd(0) == "$0.00")
    }

    @Test func tickersThatAreNotTickersAreNeverShown() {
        #expect(WalletSymbol.clean("USDC") == "USDC")
        #expect(WalletSymbol.clean("$USDG") == "USDG")
        #expect(WalletSymbol.clean("PEACH_DEFI_1") == "PEACH_DEFI_1")
        #expect(WalletSymbol.clean("Visit evil.example") == nil)
        #expect(WalletSymbol.clean("evil.example") == nil)
        #expect(WalletSymbol.clean("https://x") == nil)
        #expect(WalletSymbol.clean("") == nil)
        #expect(WalletSymbol.clean("ABCDEFGHIJKLM") == nil)
    }

    @Test func activityReadsPlainlyAndLinksOnlyToHttps() throws {
        let activity = try fixtureView().activity
        #expect(WalletActivityText.title(activity[0]) == "Received 10 USDG")
        #expect(WalletActivityText.title(activity[1]) == "Sent 5 USDC")
        #expect(WalletActivityText.title(activity[2]) == "Received a token")
        #expect(WalletActivityText.detail(activity[1]) == "To 0xcaf6…5cb2 · Base")
        #expect(WalletActivityText.detail(activity[0]).hasPrefix("From 0x2fb9…e574 · Robinhood Chain · "))
        // Links are built here from the chain and the hash; the site's own URL (a
        // `javascript:` one and a plain-http one in this fixture) is never opened.
        #expect(activity[0].link?.absoluteString == "https://robinhoodchain.blockscout.com/tx/" + activity[0].hash)
        #expect(activity[1].link?.absoluteString == "https://basescan.org/tx/" + activity[1].hash)
        #expect(activity[2].link?.absoluteString == "https://etherscan.io/tx/" + activity[2].hash)
        func item(chain: String = "Base", hash: String = "0x" + String(repeating: "ab", count: 32), other: String = "0x2fb9…e574") -> WalletActivity {
            WalletActivity(hash: hash, chain: chain, direction: "in", asset: "USDC", amount: "1", counterparty: other,
                           timestamp: 0, explorerUrl: "https://basescan.org@evil.example/")
        }
        #expect(item().link?.host == "basescan.org")
        #expect(item(chain: "Evil Chain").link == nil)
        #expect(item(hash: "0xabc").link == nil)
        #expect(item(hash: "0x" + String(repeating: "ab", count: 32) + "/../x").link == nil)
        // The other side is an address or nothing.
        #expect(item().counterpartyShown == "0x2fb9…e574")
        #expect(item(other: "0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed").counterpartyShown == "0x5aae…eaed")
        #expect(item(other: "claim-eth.xyz").counterpartyShown == nil)
        #expect(item(other: "0xevil…site").counterpartyShown == nil)
        #expect(WalletActivityText.detail(item(chain: "Visit evil.example now", other: "claim-eth.xyz")) == "another chain")
    }

    /// A token that only wears the name is not listed and never sets a price.
    @Test func aTokenThatOnlyWearsTheNameIsDropped() {
        func holding(_ symbol: String, _ address: String, native: Bool? = nil, price: Double? = 5) -> WalletHolding {
            WalletHolding(symbol: symbol, address: address, balance: "1", priceUsd: price, valueUsd: price, native: native)
        }
        let zero = "0x0000000000000000000000000000000000000000"
        let fake = "0x1111111111111111111111111111111111111111"
        let view = WalletView(address: me, totalUsd: 0, chains: [
            WalletViewChain(id: 8453, name: "Base", holdings: [
                holding("USDC", fake, price: 9), holding("USDC", "0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913", price: 1),
                holding("ETH", fake, price: 9), holding("ETH", zero, native: true, price: 1700),
            ]),
            WalletViewChain(id: 1, name: "Ethereum<script>", holdings: [holding("DAI", fake, price: 1)]),
        ])
        let rows = WalletHoldingRows.split(view)
        #expect(rows.main.map(\.symbol).sorted() == ["DAI", "ETH", "USDC"])
        #expect(rows.main.first { $0.symbol == "DAI" }?.chain == "another chain")
        #expect(WalletHoldingRows.sendPrices(view) == ["USDC": 1, "ETH": 1700])
    }

    @Test func sendPricesComeFromBaseOnly() throws {
        let prices = WalletHoldingRows.sendPrices(try fixtureView())
        #expect(prices["USDC"] == 1)
        #expect(prices["ETH"] == 1709.897702)
        #expect(prices.count == 2)
    }
}

private struct FakeWalletReader: WalletViewReading {
    final class Box: @unchecked Sendable {
        var calls: [(address: String, fresh: Bool)] = []
        var answer: (String) throws -> WalletView = { WalletView(address: $0, totalUsd: 1, chains: []) }
    }
    let box = Box()
    func walletView(address: String, fresh: Bool) async throws -> WalletView {
        box.calls.append((address, fresh))
        return try box.answer(address)
    }
}

@MainActor @Suite struct WalletStoreTests {
    final class Clock: @unchecked Sendable { var now = Date(timeIntervalSince1970: 1_800_000_000) }

    @Test func aRecentReadIsNotRepeatedUnlessAskedFresh() async {
        let reader = FakeWalletReader()
        let clock = Clock()
        let store = WalletStore(reader: reader, now: { clock.now })
        await store.load(me)
        await store.load(me)
        #expect(reader.box.calls.count == 1)
        await store.load(me, fresh: true)
        #expect(reader.box.calls.count == 2 && reader.box.calls[1].fresh)
        clock.now += 31
        await store.load(me)
        #expect(reader.box.calls.count == 3)
    }

    @Test func anotherWalletNeverShowsTheFirstOnesMoney() async {
        let reader = FakeWalletReader()
        let store = WalletStore(reader: reader)
        await store.load(me)
        #expect(store.view?.address == me)
        reader.box.answer = { _ in throw APIError.offline }
        await store.load(friend)
        #expect(store.view == nil && store.failed)
    }

    @Test func anAnswerForADifferentAddressIsDropped() async {
        let reader = FakeWalletReader()
        reader.box.answer = { _ in WalletView(address: friend, totalUsd: 999, chains: []) }
        let store = WalletStore(reader: reader)
        await store.load(me)
        #expect(store.view == nil && store.failed)
    }

    @Test func aFailedRefreshKeepsTheLastRead() async {
        let reader = FakeWalletReader()
        let store = WalletStore(reader: reader)
        await store.load(me)
        reader.box.answer = { _ in throw APIError.offline }
        await store.load(me, fresh: true)
        #expect(store.view?.totalUsd == 1 && store.failed)
    }

    @Test func afterASendItReadsTwiceFresh() async {
        let reader = FakeWalletReader()
        let store = WalletStore(reader: reader)
        await store.loadAfterSend(me, sleep: { _ in })
        #expect(reader.box.calls.map(\.fresh) == [true, true])
    }
}
