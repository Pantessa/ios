import Foundation
import Testing
@testable import Pantessa

// Ask (2026-12-01): the sentence reader and what a sentence opens. No network, no
// real key, nothing signed.

private let friend = "0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed"

private func sell(_ amount: AskAmount) -> AskCommand { .trade(AskTrade(spend: "ETH", amount: amount)) }
private func buy(_ dollars: String) -> AskCommand { .trade(AskTrade(spend: "USDC", amount: .usd(dollars))) }

@Suite struct AskReaderTests {
    /// Nate's own example, and the ways people say the same thing.
    @Test func dollarSellsOfEth() {
        for text in ["swap $1.32 worth of ETH to USDC on base",
                     "Swap $1.32 of ETH for USDC",
                     "sell $1.32 worth of eth into usdc on Base.",
                     "convert about $1.32 in ETH to USDC",
                     "trade 1.32 dollars of eth for usdc on uniswap",
                     "exchange 1.32 usd worth of ether to usdc",
                     "please swap $1.32 of ETH to USDC on base please",
                     "can you swap ~$1.32 of ETH → USDC",
                     "I want to sell $1.32 of ETH",
                     "sell $1.32 eth",
                     "swap $ 1.32 of eth -> usdc on base via uniswap",
                     "buy $1.32 of USDC with ETH"] {
            #expect(AskReader.read(text) == sell(.usd("1.32")), "\(text)")
        }
    }

    @Test func amountsInEth() {
        #expect(AskReader.read("swap 0.001 ETH to USDC") == sell(.token("0.001")))
        #expect(AskReader.read("sell 0.001eth") == sell(.token("0.001")))
        #expect(AskReader.read("sell .5 eth for usdc") == sell(.token("0.5")))
        #expect(AskReader.read("sell 007 eth") == sell(.token("7")))
    }

    @Test func buysOfEthSpendUsdc() {
        for text in ["buy $5 of ETH", "buy $5 worth of eth with usdc", "buy $5 eth on base", "swap 5 USDC to ETH",
                     "swap $5 of usdc for eth", "sell 5 usdc", "convert 5usdc into eth", "buy 5 dollars of ether using usdc"] {
            #expect(AskReader.read(text) == buy("5"), "\(text)")
        }
        #expect(AskReader.read("swap 5.25 usdc to eth") == buy("5.25"))
    }

    @Test func sends() {
        #expect(AskReader.read("send 5 USDC to \(friend)") == .send(AskSend(symbol: "USDC", amount: .token("5"), to: friend)))
        #expect(AskReader.read("Send $5 of USDC to \(friend) on base") == .send(AskSend(symbol: "USDC", amount: .token("5"), to: friend)))
        #expect(AskReader.read("transfer 0.001 eth to \(friend)") == .send(AskSend(symbol: "ETH", amount: .token("0.001"), to: friend)))
        #expect(AskReader.read("pay $2 of ETH to \(friend.lowercased())") == .send(AskSend(symbol: "ETH", amount: .usd("2"), to: friend.lowercased())))
        // The address keeps its capitals: they are its checksum.
        #expect(AskReader.read("send 5 usdc to 0x5aaeb6053F3E94C9b9A09f33669435E7Ef1BeAed") == .problem(TransferRefusal.recipientChecksum.sentence))
        #expect(AskReader.read("send 5 usdc to 0x1234") == .problem(TransferRefusal.recipientUnreadable.sentence))
        #expect(AskReader.read("send 5 usdc") == .problem(AskCommand.needsRecipient))
    }

    @Test func understoodButNeedsAChange() {
        #expect(AskReader.read("swap $5 of ETH to ETH") == .problem(AskCommand.pickTwo))
        #expect(AskReader.read("buy $5 of ETH with ETH") == .problem(AskCommand.pickTwo))
        #expect(AskReader.read("buy 0.001 ETH") == .problem(AskCommand.sayHowMuchToSpend))
        #expect(AskReader.read("swap 5.123 USDC to ETH") == .problem(AskCommand.centsOnly))
    }

    /// One word the reader does not understand and the sentence is not the app's to run.
    @Test func anythingElseIsHandedOff() {
        for text in [
            // other tokens, chains and venues
            // (DAI, USDbC and WETH are the app's to swap since Apps slice 2: see SwapPairsTests.)
            "Buy $10 of AAPL", "swap $5 of ETH to CBETH", "swap 5 USDT to ETH", "buy $5 of ETH with USDT",
            "swap $5 of ETH to USDC on arbitrum", "swap $5 of ETH to USDC on ethereum", "sell $5 of ETH on base and arbitrum",
            "swap 5 USDC from base to arbitrum", "bridge 5 USDC to arbitrum", "swap $5 of ETH to USDC on cow",
            "swap $5 of ETH to USDC on base on hyperliquid", "send 5 USDC to \(friend) on arbitrum",
            // orders that are not a swap now
            "sell $5 of ETH when it hits $4000", "limit sell 1 ETH at 4000", "buy $5 of ETH every week",
            "swap $5 of ETH to USDC tomorrow", "long ETH 2x with $20", "sell all my ETH", "sell half my eth",
            "swap $5 of ETH to USDC and send it to \(friend)", "swap $5 of ETH to USDC twice",
            // two amounts, grouped numbers, signs
            "convert 1 USDC to 1 ETH", "swap 1,000 USDC to ETH", "swap -5 USDC to ETH", "swap 5e3 USDC to ETH",
            "swap $5. of ETH to USDC", "swap ５ USDC to ETH",
            // names, questions, everything else
            "send 5 USDC to vitalik.eth", "send 5 USDC to my friend", "send 5 USDC to \(friend) \(friend)",
            "What is ETH?", "stake $3 of ETH on Lido", "supply 10 USDC to Aave", "hello", "swap", "buy", "$5",
        ] {
            #expect(AskReader.read(text) == .handOff, "\(text)")
        }
        #expect(AskReader.read("") == .empty)
        #expect(AskReader.read("  \n ") == .empty)
        #expect(AskReader.read("swap $5 of ETH to USDC " + String(repeating: "x", count: 280)) == .handOff)
    }

    @Test func numbersAreKeptAsTyped() {
        #expect(AskReader.canonical("1.32") == "1.32")
        #expect(AskReader.canonical(".5") == "0.5")
        #expect(AskReader.canonical("0005.50") == "5.50")
        #expect(AskReader.canonical("0") == "0")
        #expect(AskReader.canonical("5.") == nil)
        #expect(AskReader.canonical(".") == nil)
        #expect(AskReader.canonical("1.2.3") == nil)
        #expect(AskReader.canonical("1,5") == nil)
        #expect(AskReader.canonical("٥") == nil)
        #expect(AskReader.canonical(String(repeating: "9", count: 19)) == nil)
    }

    @Test func theHandOffLinkCarriesTheWords() throws {
        let url = Site.ask("  Buy $10 of AAPL & more?  ")
        #expect(url.host == "www.pantessa.com")
        #expect(url.path == "/chat")
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(items == [URLQueryItem(name: "prompt", value: "Buy $10 of AAPL & more?")])
        // The ampersand and the question mark are escaped: they cannot add a parameter.
        #expect(url.absoluteString.contains("%26"))
        #expect(!url.absoluteString.contains("& more"))
        #expect(Site.ask(String(repeating: "a", count: 500)).absoluteString.count < 400)
    }
}

// MARK: - What a sentence opens

private struct AskBalances: TransferBalanceSource {
    func balances(of address: String, token: PinnedBase.Token) async throws -> TransferBalances {
        token.isNative ? TransferBalances(token: 4_213_000_000_000_000, eth: 4_213_000_000_000_000)
                       : TransferBalances(token: 12_500_000, eth: 4_213_000_000_000_000)
    }
}

private struct AskNonces: NonceSource {
    func counts(_ address: String) async throws -> NonceCounts { NonceCounts(mined: 7, pending: 7) }
}

@MainActor @Suite struct AskRunnerTests {
    private func readyWallet() async -> AppWallet {
        let wallet = AppWallet(isOn: { true }, makeBackend: { PreviewWalletBackend("ready") }, knownAddress: { nil })
        await wallet.restore()
        return wallet
    }

    private func tradeModel(_ signer: WalletSigner? = MockSigner(address: TradeFixtures.wallet)) -> TradeModel {
        let model = TradeModel(symbol: "ETH", price: 1643.9, isDemo: true, api: StubSwapAPI(), receipts: FakeReceipts(succeeded: [true]),
                               authenticator: FakeAuthenticator(), now: { TradeFixtures.now }, signer: { signer }, balanceReader: nil)
        model.accountAddress = { nil }
        return model
    }

    private func runner(wallet: AppWallet? = nil, trade: TradeModel? = nil, send: SendModel? = nil) -> AskRunner {
        var runner = AskRunner(wallet: wallet)
        runner.price = { _ in 1709.9 }
        runner.sleep = { _ in }
        if let trade { runner.makeTrade = { _ in trade } }
        if let send { runner.makeSend = { _ in send } }
        return runner
    }

    @Test func aDollarSellFillsTheTradeSheet() async {
        let model = tradeModel(nil)
        guard case .trade(let opened) = await runner(trade: model).run("swap $1.32 worth of ETH to USDC on base") else {
            Issue.record("not a trade"); return
        }
        #expect(opened === model)
        #expect(model.side == .sell)
        #expect(model.usdText == "1.32")
        // No wallet: the sheet stays on its form, where "Log in to trade" is.
        #expect(model.stage == .entry)
    }

    @Test func anEthAmountBecomesDollarsAtTheAppsPrice() async {
        let model = tradeModel(nil)
        _ = await runner(trade: model).run("sell 0.001 ETH")
        #expect(model.side == .sell)
        #expect(model.usdText == "1.64")   // 0.001 × 1643.9, to the cent
        // Rounded DOWN to the cent: never more ETH sold than was typed (security L10).
        #expect(AskRunner.dollars(ofEth: "0.001", price: 1709.9) == "1.7")
        #expect(AskRunner.dollars(ofEth: "0.123456", price: 1709.9) == "211.09")   // 211.0974…
        #expect(AskRunner.dollars(ofEth: "0.999999", price: 1709.9) == "1709.89")  // 1709.898…
        #expect(AskRunner.dollars(ofEth: "1", price: 1709.9) == "1709.9")
        #expect(AskRunner.dollars(ofEth: "0", price: 1709.9) == nil)
        #expect(AskRunner.dollars(ofEth: "0.000001", price: 1709.9) == nil)
        #expect(AskRunner.eth(forDollars: "5", price: 1709.9) == "0.002924")
        #expect(AskRunner.eth(forDollars: "0.0001", price: 1709.9) == nil)
        #expect(AskRunner.eth(forDollars: "5", price: 0) == nil)
    }

    @Test func noPriceNoGuess() async {
        let model = TradeModel(symbol: "ETH", price: nil, isDemo: true, api: StubSwapAPI(), receipts: FakeReceipts(succeeded: [true]),
                               authenticator: FakeAuthenticator(), now: { TradeFixtures.now }, signer: { nil }, balanceReader: nil)
        guard case .problem(let sentence) = await runner(trade: model).run("sell 0.001 ETH") else { Issue.record("not a problem"); return }
        #expect(sentence == AskRunner.noPrice)
    }

    @Test func aSendFillsTheSendSheetAndSignsNothing() async {
        let wallet = await readyWallet()
        let signer = MockSigner(address: TradeFixtures.wallet)
        let model = SendModel(signer: { signer }, balances: AskBalances(), receipts: FakeReceipts(succeeded: [true]),
                              authenticator: FakeAuthenticator(), nonces: AskNonces(), hold: MemorySendHoldStore(), decimalMark: ".")
        model.accountAddress = { nil }
        guard case .send(let opened) = await runner(wallet: wallet, send: model).run("send 5 USDC to \(friend)") else {
            Issue.record("not a send"); return
        }
        #expect(opened === model)
        #expect(model.stage == .review)
        #expect(model.executor?.reading.line == "Send 5 USDC to 0x5aAe…eAed")
        #expect(signer.sent.isEmpty && signer.signedMessages.isEmpty)
    }

    @Test func dollarsOfEthAreSentAsEthRoundedDown() async {
        let wallet = await readyWallet()
        let model = SendModel(signer: { MockSigner(address: TradeFixtures.wallet) }, balances: AskBalances(), receipts: FakeReceipts(succeeded: [true]),
                              authenticator: FakeAuthenticator(), nonces: AskNonces(), hold: MemorySendHoldStore(), decimalMark: ".")
        model.accountAddress = { nil }
        _ = await runner(wallet: wallet, send: model).run("send $5 of ETH to \(friend)")
        #expect(model.symbol == "ETH")
        #expect(model.amountText == "0.002924")
        #expect(model.stage == .review)
    }

    @Test func aSendWithNoWalletAsksToLogIn() async {
        guard case .logIn = await runner().run("send 5 USDC to \(friend)") else { Issue.record("not logIn"); return }
        let out = AppWallet(isOn: { true }, makeBackend: { PreviewWalletBackend("signedout") }, knownAddress: { nil })
        await out.restore()
        guard case .logIn = await runner(wallet: out).run("send 5 USDC to \(friend)") else { Issue.record("not logIn"); return }
        let mfa = AppWallet(isOn: { true }, makeBackend: { PreviewWalletBackend("mfa") }, knownAddress: { nil })
        await mfa.restore()
        guard case .problem(let sentence) = await runner(wallet: mfa).run("send 5 USDC to \(friend)") else { Issue.record("not a problem"); return }
        #expect(sentence == WalletStanding.secondStepSentence)
    }

    @Test func whatIsNotTheAppsIsHandedOff() async {
        guard case .handOff = await runner().run("Buy $10 of AAPL") else { Issue.record("not handed off"); return }
        guard case .nothing = await runner().run("   ") else { Issue.record("not nothing"); return }
        guard case .problem(let sentence) = await runner().run("buy 0.001 ETH") else { Issue.record("not a problem"); return }
        #expect(sentence == AskCommand.sayHowMuchToSpend)
    }

    @Test func everyChainTheSiteCoversHasAMark() {
        for id in [1, 8453, 42161, 10, 4663, 5042] { #expect(ChainArt.asset(id) != nil) }
        #expect(ChainArt.asset(137) == nil)
        #expect(Set([1, 8453, 42161, 10, 4663, 5042].compactMap(ChainArt.asset)).count == 6)
    }
}
