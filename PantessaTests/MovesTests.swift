import Foundation
import Testing
@testable import Pantessa

// Squad ios-plan (2026-12-15), lane moves: the apps come to you. What the wallet holds and
// what the recipes offer, composed into whole sentences. Pure: no network, nothing signed.

private let me = "0x7eCA937acC3E65a7f12bF50dBA2015E551Ab261c"
private let zero = "0x0000000000000000000000000000000000000000"
private let hashA = "0x" + String(repeating: "ab", count: 32)
private let hashB = "0x" + String(repeating: "cd", count: 32)

private let lend = PlanOffer(verb: .supply, app: "morpho", tokens: ["USDC"])
private let takeBack = PlanOffer(verb: .withdraw, app: "morpho", tokens: ["USDC"])
private let wrap = PlanOffer(verb: .wrap, app: PlanWish.wrapped, tokens: ["ETH"])
private let unwrap = PlanOffer(verb: .unwrap, app: PlanWish.wrapped, tokens: ["WETH"])
private let offers = [lend, takeBack, wrap, unwrap]

private func held(_ symbol: String, _ balance: String, chainId: Int = 8453, usd: Double? = 120, native: Bool = false) -> MovesHolding {
    MovesHolding(id: "\(chainId):\(symbol)", symbol: symbol, chainId: chainId,
                 balance: Decimal(string: balance)!, valueUsd: usd, native: native)
}

private func view(_ holdings: [WalletHolding], chain: Int = 8453, name: String = "Base") -> WalletView {
    WalletView(address: me, totalUsd: 1, chains: [WalletViewChain(id: chain, name: name, holdings: holdings)])
}

struct MovesTests {
    // MARK: The amount

    @Test func theAmountIsRoundedDownToWhatAPersonWouldType() {
        #expect(Moves.amount(Decimal(string: "120.537")!) == "120")
        #expect(Moves.amount(Decimal(string: "120")!) == "120")
        #expect(Moves.amount(Decimal(string: "1234.999999")!) == "1234")
        #expect(Moves.amount(Decimal(string: "99.99")!) == "99.9")
        #expect(Moves.amount(Decimal(string: "12.5")!) == "12.5")
        #expect(Moves.amount(Decimal(string: "12.59")!) == "12.5")
        #expect(Moves.amount(Decimal(string: "1.957")!) == "1.95")
        #expect(Moves.amount(Decimal(string: "0.8579")!) == "0.857")
        #expect(Moves.amount(Decimal(string: "0.004213")!) == "0.00421")
        #expect(Moves.amount(Decimal(string: "0.02109036198732631")!) == "0.021")
    }

    @Test func theAmountIsNeverMoreThanIsHeld() {
        for text in ["0.000001", "0.0999999", "0.999999", "1", "9.999999", "10", "99.999999", "100", "100.000001", "999999.999999", "0.05", "3.14159"] {
            let balance = Decimal(string: text)!
            let amount = Moves.amount(balance)
            #expect(amount != nil, "\(text)")
            if let amount {
                #expect(Decimal(string: amount)! <= balance, "\(text) -> \(amount)")
                #expect(Decimal(string: amount)! > 0)
                #expect(Moves.isAmount(amount))
            }
        }
    }

    @Test func nothingAndLessThanAMillionthHaveNoAmount() {
        #expect(Moves.amount(0) == nil)
        #expect(Moves.amount(-1) == nil)
        #expect(Moves.amount(Decimal(string: "0.0000001")!) == nil)
    }

    @Test func anAmountIsPlainDigits() {
        #expect(Moves.isAmount("120"))
        #expect(Moves.isAmount("0.004"))
        for bad in ["", ".5", "5.", "1,000", "1e3", "1.2.3", "-1", "١٢"] { #expect(!Moves.isAmount(bad), "\(bad)") }
    }

    // MARK: A holding

    @Test func usdcOnBaseWithALendOfferIsOneSentence() {
        let moves = Moves.forHolding(held("USDC", "120.537"), offers: offers)
        #expect(moves.map(\.title) == ["Lend 120 USDC on Morpho"])
        #expect(moves[0].app == "morpho")
        #expect(moves[0].wish == PlanWords.wish(.supply, app: "morpho", token: "USDC", amount: .exact("120")))
        #expect(moves[0].catalogApp?.name == "Morpho")
    }

    @Test func aHoldingsPageShowsOnlyWhatSpendsThatHolding() {
        // A withdraw offer adds nothing to a holding's page: what is in an app is on the app's page.
        let moves = Moves.forHolding(held("USDC", "12.5", usd: 12.5), offers: offers)
        #expect(moves.map(\.title) == ["Lend 12.5 USDC on Morpho"])
        #expect(Moves.forHolding(held("USDC", "12.5", usd: 12.5), offers: [takeBack]).isEmpty)
    }

    @Test func anAppTheWalletHasMoneyInIsListedEvenWhenSwitchedOff() {
        let on = AppPicks.on(stored: nil)
        #expect(!on.contains { $0.id == "morpho" })
        let position = [MovesPosition(app: "morpho", token: "USDC")]
        #expect(Moves.appsHeld(position, on: on, offers: offers).map(\.id) == ["morpho"])
        // Already on: not listed twice. No recipe takes it back, or no position: not listed.
        #expect(Moves.appsHeld(position, on: AppCatalog.all, offers: offers).isEmpty)
        #expect(Moves.appsHeld(position, on: on, offers: [lend]).isEmpty)
        #expect(Moves.appsHeld([MovesPosition(app: "aave", token: "USDC")], on: [], offers: offers).isEmpty)
        #expect(Moves.appsHeld([], on: on, offers: offers).isEmpty)
        #expect(Moves.appsHeld(position, on: on, offers: []).isEmpty)
    }

    @Test func wethUnwrapsAndEthNeverWraps() {
        #expect(Moves.forHolding(held("WETH", "0.05", usd: 85), offers: offers).map(\.title) == ["Unwrap all my WETH"])
        #expect(Moves.forHolding(held("WETH", "0.05", usd: 85), offers: offers)[0].catalogApp == nil)
        // Wrap is offered by the recipe and gets no row: most people never need it.
        #expect(Moves.forHolding(held("ETH", "0.5", usd: 850, native: true), offers: offers).isEmpty)
    }

    @Test func ethItselfIsNeverLentAway() {
        // It pays the network fee: even a recipe that lends ETH gets no row for it.
        let lendEth = PlanOffer(verb: .supply, app: "morpho", tokens: ["ETH", "USDC"])
        #expect(Moves.forHolding(held("ETH", "0.5", usd: 850, native: true), offers: [lendEth]).isEmpty)
    }

    @Test func anotherChainATokenWithNoOfferAndDustHaveNoMove() {
        #expect(Moves.forHolding(held("USDC", "120", chainId: 1), offers: offers).isEmpty)
        #expect(Moves.forHolding(held("DAI", "120"), offers: offers).isEmpty)
        #expect(Moves.forHolding(held("USDC", "0.99", usd: 0.99), offers: offers).isEmpty)
        #expect(Moves.forHolding(held("USDC", "120", usd: nil), offers: offers).isEmpty)
        #expect(Moves.forHolding(held("USDC", "1", usd: 1), offers: offers).count == 1)
    }

    @Test func withNoOffersThereIsNothingAnywhere() {
        let position = [MovesPosition(app: "morpho", token: "USDC")]
        #expect(Moves.forHolding(held("USDC", "120"), offers: []).isEmpty)
        #expect(Moves.forApp("morpho", holdings: [held("USDC", "120")], positions: position, offers: []).isEmpty)
    }

    @Test func theRecipesOfThisBuildAreTheDefault() {
        // Whatever is compiled in: every default move is one a compiled-in offer takes.
        for move in Moves.forHolding(held("USDC", "120")) + Moves.forApp("morpho", holdings: [held("USDC", "120")], positions: [MovesPosition(app: "morpho", token: "USDC")]) {
            #expect(PlanRecipes.offers.contains { $0.takes(move.wish) })
        }
    }

    @Test func aNewRecipeNeedsNoChangeHere() {
        // A made-up app lending a token the phone pins: its row appears from the offer alone.
        let other = PlanOffer(verb: .supply, app: "aave", tokens: ["USDC", "DAI"])
        #expect(Moves.forHolding(held("USDC", "120"), offers: [lend, other]).map(\.title)
            == ["Lend 120 USDC on Morpho", "Lend 120 USDC on Aave"])
        #expect(Moves.forHolding(held("DAI", "40", usd: 40), offers: [lend, other]).map(\.title) == ["Lend 40 DAI on Aave"])
    }

    @Test func aPageIsNotAMenu() {
        let many = ["morpho", "aave", "lido", "cow", "near"].map { PlanOffer(verb: .supply, app: $0, tokens: ["USDC"]) }
        #expect(Moves.forHolding(held("USDC", "120"), offers: many).count == Moves.most)
    }

    // MARK: An app

    @Test func anAppsPageLendsWhatIsHeldThenTakesBackWhatIsThere() {
        let holdings = [held("ETH", "0.5", usd: 850, native: true), held("USDC", "120.537"), held("USDC", "900", chainId: 1), held("WETH", "0.05", usd: 85)]
        let moves = Moves.forApp("morpho", holdings: holdings, positions: [MovesPosition(app: "morpho", token: "USDC")], offers: offers)
        #expect(moves.map(\.title) == ["Lend 120 USDC on Morpho", "Withdraw all my USDC from Morpho"])
        // An app with no offer is unchanged.
        #expect(Moves.forApp("aave", holdings: holdings, positions: [MovesPosition(app: "aave", token: "USDC")], offers: offers).isEmpty)
        #expect(Moves.forApp("uniswap", holdings: holdings, offers: offers).isEmpty)
    }

    @Test func aPositionWithNothingHeldIsStillTakenBack() {
        #expect(Moves.forApp("morpho", holdings: [], positions: [MovesPosition(app: "morpho", token: "USDC")], offers: offers).map(\.title)
            == ["Withdraw all my USDC from Morpho"])
        // A position in a token the recipe does not take back: nothing.
        #expect(Moves.forApp("morpho", holdings: [], positions: [MovesPosition(app: "morpho", token: "WETH")], offers: offers).isEmpty)
    }

    // MARK: Every sentence is the phone's own

    @Test func everyComposedSentenceIsExactlyPlanWords() {
        let holdings = [held("USDC", "120.537"), held("WETH", "0.05", usd: 85), held("DAI", "7.123", usd: 7)]
        let all = [lend, takeBack, wrap, unwrap, PlanOffer(verb: .supply, app: "aave", tokens: ["DAI"])]
        let positions = [MovesPosition(app: "morpho", token: "USDC")]
        let moves = holdings.flatMap { Moves.forHolding($0, offers: all) }
            + ["morpho", "aave", PlanWish.wrapped].flatMap { Moves.forApp($0, holdings: holdings, positions: positions, offers: all) }
        #expect(moves.count >= 6)
        for move in moves {
            let wish = move.wish
            #expect(move.title == PlanWords.sentence(wish.verb, app: wish.app, token: wish.token, amount: wish.amount))
            #expect(wish.words == move.title)
            #expect(wish == PlanWords.wish(wish.verb, app: wish.app, token: wish.token, amount: wish.amount))
            #expect(wish.chainId == WalletChain.base)
            #expect(wish.market == nil)
            #expect(move.app == wish.app)
            // The offer it came from takes it.
            #expect(all.contains { $0.takes(wish) })
        }
    }

    @Test func thePhonesReaderReadsEveryRowBackAsTheSameWish() {
        // The seam with lane say: a row is typed into the prompt, and Go must make of it
        // exactly the wish the row was composed from. With the recipes of this build.
        let holdings = [held("USDC", "120.537"), held("USDC", "12.59", usd: 12.59), held("WETH", "0.05123", usd: 85), held("WETH", "1.957", usd: 3300)]
        let positions = [MovesPosition(app: "morpho", token: "USDC"), MovesPosition(app: "morpho", token: "WETH")]
        let moves = holdings.flatMap { Moves.forHolding($0) } + Moves.forApp("morpho", holdings: holdings, positions: positions)
        #expect(!moves.isEmpty)
        for move in moves {
            #expect(PlanReader.read(move.title) == move.wish, "\(move.title)")
            #expect(PlanRecipes.recipe(for: move.wish) != nil, "\(move.title)")
        }
    }

    @Test func nothingReadsAsAdvice() {
        let moves = Moves.forApp("morpho", holdings: [held("USDC", "120.537")], positions: [MovesPosition(app: "morpho", token: "USDC")], offers: offers)
            + Moves.forHolding(held("WETH", "0.05", usd: 85), offers: offers)
        for move in moves {
            let words = move.title.lowercased()
            for bad in ["best", "earn", "%", "apy", "rate", "should", "recommend", "\u{2014}"] { #expect(!words.contains(bad), "\(move.title)") }
        }
        #expect(InAppTag.text == "In the app")
    }

    // MARK: Read off the wallet's view

    @Test func holdingsAreReadByTheWalletTabsOwnRules() {
        let read = Moves.holdings(in: view([
            WalletHolding(symbol: "ETH", address: zero, balance: "0.004213", priceUsd: 1700, valueUsd: 7.2, native: true),
            WalletHolding(symbol: "USDC", address: PinnedBase.usdc, balance: "120.537", priceUsd: 1, valueUsd: 120.54, native: nil),
            WalletHolding(symbol: "WETH", address: PinnedBase.weth, balance: "0.05", priceUsd: 1700, valueUsd: 85, native: nil),
        ]))
        #expect(read.map(\.symbol) == ["ETH", "USDC", "WETH"])
        #expect(read[0].native)
        #expect(read[1].balance == Decimal(string: "120.537"))
        // The id is the Wallet tab's row id for the same holding.
        let rows = WalletHoldingRows.split(view([
            WalletHolding(symbol: "USDC", address: PinnedBase.usdc, balance: "120.537", priceUsd: 1, valueUsd: 120.54, native: nil),
        ])).main
        #expect(rows.first?.id == read[1].id)
    }

    @Test func aTokenThatOnlyWearsANameIsNeverAMove() {
        let fake = "0x00000000000000000000000000000000000000aa"
        let read = Moves.holdings(in: view([
            WalletHolding(symbol: "USDC", address: fake, balance: "500", priceUsd: 1, valueUsd: 500, native: nil),
            WalletHolding(symbol: "$USDC", address: fake, balance: "500", priceUsd: 1, valueUsd: 500, native: nil),
            WalletHolding(symbol: "WETH", address: fake, balance: "5", priceUsd: 1700, valueUsd: 8500, native: nil),
            WalletHolding(symbol: "ETH", address: fake, balance: "5", priceUsd: 1700, valueUsd: 8500, native: nil),
            WalletHolding(symbol: "CBBTC", address: fake, balance: "1", priceUsd: 90000, valueUsd: 90000, native: nil),
            WalletHolding(symbol: "claim at example.com", address: fake, balance: "1000", priceUsd: nil, valueUsd: nil, native: nil),
            WalletHolding(symbol: "USDC", address: PinnedBase.usdc, balance: "12abc", priceUsd: 1, valueUsd: 12, native: nil),
            WalletHolding(symbol: "USDC", address: PinnedBase.usdc, balance: "0", priceUsd: 1, valueUsd: 0, native: nil),
        ]))
        #expect(read.isEmpty)
    }

    @Test func aRealTokenOnAnotherChainIsHeldButGetsNoMove() {
        let read = Moves.holdings(in: view([
            WalletHolding(symbol: "USDC", address: "0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48", balance: "900", priceUsd: 1, valueUsd: 900, native: nil),
        ], chain: 1, name: "Ethereum"))
        #expect(read.count == 1)
        #expect(Moves.forHolding(read[0], offers: offers).isEmpty)
        #expect(Moves.forApp("morpho", holdings: read, offers: offers).isEmpty)
    }

    // MARK: Beside the site's sentences

    @Test func aStarterTheMoveAlreadySaysIsLeftOut() {
        let starters = AppStarters.starters(for: AppCatalog.app("morpho")!)
        #expect(starters.map(\.prompt).contains("Lend 100 USDC on Morpho"))
        let move = Move(.supply, app: "morpho", token: "USDC", amount: .exact("120"))
        let left = Moves.others(starters, beside: [move])
        #expect(left.map(\.prompt) == ["What are the best supply APYs on Morpho right now?"])
        // With no move the list is untouched.
        #expect(Moves.others(starters, beside: []) == starters)
        // A withdraw says nothing about lending.
        #expect(Moves.others(starters, beside: [Move(.withdraw, app: "morpho", token: "USDC", amount: .all)]) == starters)
        let site = [AppAsk(label: "Withdraw my USDC", prompt: "Withdraw all my USDC from Morpho"), AppAsk(label: "Supply 10 USDC", prompt: "Supply 10 USDC to Morpho")]
        #expect(Moves.others(site, beside: [Move(.withdraw, app: "morpho", token: "USDC", amount: .all)]).map(\.label) == ["Supply 10 USDC"])
        #expect(Moves.others(site, beside: [move]).map(\.label) == ["Withdraw my USDC"])
    }

    // MARK: The sentence is the receipt

    private func receipt(_ words: String, hashes: [String], at: Int, app: String = "morpho", wallet: String = me,
                         line: String = "Lend 50 USDC on Morpho") -> PlanReceipt {
        PlanReceipt(words: words, line: line, app: app, wallet: wallet, hashes: hashes, date: Date(timeIntervalSince1970: TimeInterval(at)))
    }

    private func transfer(_ hash: String, at: Int, asset: String = "USDC") -> WalletActivity {
        WalletActivity(hash: hash, chain: "Base", direction: "out", asset: asset, amount: "50", counterparty: "0x2fb9…e574", timestamp: at, explorerUrl: nil)
    }

    @Test func aFinishedPlanIsARowInItsPlaceByTime() {
        let other = "0x" + String(repeating: "11", count: 32)
        let rows = MovesActivity.rows(
            receipts: [receipt("lend 50 usdc on morpho please", hashes: [hashA], at: 2000)],
            activity: [transfer(other, at: 3000), transfer(hashB, at: 1000)], wallet: me)
        #expect(rows.count == 3)
        #expect(rows[0] == .transfer(transfer(other, at: 3000)))
        guard case .plan(let shown) = rows[1] else { Issue.record("the plan is the second row"); return }
        // The title is the phone's own sentence for what was done; the person's words stand under it.
        #expect(MovesActivity.title(shown) == "Lend 50 USDC on Morpho")
        #expect(MovesActivity.words(shown) == "lend 50 usdc on morpho please")
        #expect(rows[2] == .transfer(transfer(hashB, at: 1000)))
    }

    @Test func aTransactionThatIsAStepOfAPlanIsShownOnceAsTheSentence() {
        let rows = MovesActivity.rows(
            receipts: [receipt("Lend 50 USDC on Morpho", hashes: [hashA, hashB], at: 2000)],
            activity: [transfer(hashA.uppercased().replacingOccurrences(of: "0X", with: "0x"), at: 2000), transfer(hashB, at: 2001), transfer("0x" + String(repeating: "11", count: 32), at: 500)],
            wallet: me)
        #expect(rows.count == 2)
        guard case .plan = rows[0], case .transfer(let old) = rows[1] else { Issue.record("one plan, one transfer"); return }
        #expect(old.timestamp == 500)
    }

    // Security M3 (2026-12-15): the words on a receipt are whatever the person last typed.
    // For a plan read out of the site's answer nobody checked them against the plan.

    @Test func theTitleIsNeverTheTypedWords() {
        // Typed "50", signed 5,000: the row leads with what was signed.
        let slipped = receipt("lend 50 usdc on morpho", hashes: [hashA], at: 2000, line: "Lend 5000 USDC on Morpho")
        #expect(MovesActivity.title(slipped) == "Lend 5000 USDC on Morpho")
        #expect(MovesActivity.words(slipped) == "lend 50 usdc on morpho")
        // A question that led to a plan is not the title either.
        let asked = receipt("what can I do with my USDC?", hashes: [hashA], at: 2000, line: "Lend 100 USDC on Morpho")
        #expect(MovesActivity.title(asked) == "Lend 100 USDC on Morpho")
        #expect(MovesActivity.words(asked) == "what can I do with my USDC?")
        // The phone's own sentence typed back (a move, a row) is said once.
        #expect(MovesActivity.words(receipt("Lend 50 USDC on Morpho", hashes: [hashA], at: 1)) == nil)
        #expect(MovesActivity.words(receipt("lend 50 usdc on morpho", hashes: [hashA], at: 1)) == nil)
        #expect(MovesActivity.words(receipt("  ", hashes: [hashA], at: 1)) == nil)
        // A receipt with no line of its own says only that it is a plan: never the words.
        #expect(MovesActivity.title(receipt("lend 50 usdc", hashes: [hashA], at: 1, line: " ")) == "A plan")
    }

    @Test func theChainsOwnRowIsHiddenOnlyWhenThePlansRowSaysTheAmount() {
        // The plan says 5,000 and the chain says 5,000 of the same token: one row.
        let slipped = receipt("lend 50 usdc on morpho", hashes: [hashA], at: 2000, line: "Lend 5000 USDC on Morpho")
        let moved = WalletActivity(hash: hashA, chain: "Base", direction: "out", asset: "USDC", amount: "5,000.000000", counterparty: "0x2fb9…e574", timestamp: 2000, explorerUrl: nil)
        #expect(MovesActivity.says(slipped, moved))
        #expect(MovesActivity.rows(receipts: [slipped], activity: [moved], wallet: me).count == 1)
        // The plan's row does not say that amount, or that token: both rows stand.
        let other = WalletActivity(hash: hashA, chain: "Base", direction: "out", asset: "USDC", amount: "50", counterparty: "0x2fb9…e574", timestamp: 2000, explorerUrl: nil)
        #expect(!MovesActivity.says(slipped, other))
        #expect(MovesActivity.rows(receipts: [slipped], activity: [other], wallet: me).count == 2)
        let token = WalletActivity(hash: hashA, chain: "Base", direction: "in", asset: "WETH", amount: "5000", counterparty: "0x2fb9…e574", timestamp: 2000, explorerUrl: nil)
        #expect(!MovesActivity.says(slipped, token))
        // "All my" is not an amount: the chain's row says how much.
        let all = receipt("x", hashes: [hashA], at: 2000, line: "Withdraw all your USDC from Morpho")
        #expect(!MovesActivity.says(all, other))
        #expect(MovesActivity.rows(receipts: [all], activity: [other], wallet: me).count == 2)
        // A token whose name is not a ticker, an amount that is not a number: never hidden.
        let odd = WalletActivity(hash: hashA, chain: "Base", direction: "out", asset: "claim at example.com", amount: "5000", counterparty: "", timestamp: 2000, explorerUrl: nil)
        #expect(!MovesActivity.says(slipped, odd))
        let nan = WalletActivity(hash: hashA, chain: "Base", direction: "out", asset: "USDC", amount: "lots", counterparty: "", timestamp: 2000, explorerUrl: nil)
        #expect(!MovesActivity.says(slipped, nan))
        // The typed words never hide anything: only the phone's line counts.
        let typed = receipt("lend 50 usdc on morpho", hashes: [hashA], at: 2000, line: "Lend 5000 USDC on Morpho")
        #expect(!MovesActivity.says(typed, other))
    }

    @Test func anotherWalletsReceiptsAreNeverShown() {
        let theirs = receipt("Lend 50 USDC on Morpho", hashes: [hashA], at: 2000, wallet: "0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed")
        let rows = MovesActivity.rows(receipts: [theirs], activity: [transfer(hashA, at: 2000)], wallet: me)
        #expect(rows == [.transfer(transfer(hashA, at: 2000))])
        #expect(MovesActivity.rows(receipts: [theirs], activity: [], wallet: nil).isEmpty)
        // The same wallet in another case is the same wallet.
        #expect(MovesActivity.rows(receipts: [receipt("x", hashes: [hashA], at: 1, wallet: me.lowercased())], activity: [], wallet: me).count == 1)
    }

    @Test func plansAloneAreNewestFirst() {
        let rows = MovesActivity.rows(
            receipts: [receipt("first", hashes: [hashA], at: 1000), receipt("second", hashes: [hashB], at: 2000)], activity: [], wallet: me)
        #expect(rows.compactMap { if case .plan(let r) = $0 { r.words } else { nil } } == ["second", "first"])
    }

    @Test func theReceiptOpensBasescanForItsLastHashAndNothingElse() {
        #expect(MovesActivity.link(receipt("x", hashes: [hashA, hashB], at: 1))?.absoluteString == "https://basescan.org/tx/" + hashB)
        #expect(MovesActivity.link(receipt("x", hashes: [], at: 1)) == nil)
        #expect(MovesActivity.link(receipt("x", hashes: ["https://example.com/tx"], at: 1)) == nil)
        #expect(MovesActivity.link(receipt("x", hashes: ["0x1234"], at: 1)) == nil)
    }

    @Test func theReceiptsWordsAreOnePlainLine() {
        #expect(MovesActivity.title(receipt("x", hashes: [hashA], at: 1, line: "Lend 50 USDC\non Morpho")) == "Lend 50 USDC on Morpho")
        #expect(MovesActivity.words(receipt("put 50\nto work", hashes: [hashA], at: 1)) == "put 50 to work")
        #expect(MovesActivity.words(receipt(String(repeating: "a", count: 400), hashes: [hashA], at: 1))?.count == 120)
        // The app's name is said once: by the title, or else by the line under it.
        #expect(MovesActivity.detail(receipt("x", hashes: [hashA], at: 1_795_118_000)).hasPrefix("Base \u{00B7} "))
        #expect(MovesActivity.detail(receipt("x", hashes: [hashA], at: 1_795_118_000, line: "Lend 50 USDC")).hasPrefix("Morpho \u{00B7} Base \u{00B7} "))
        #expect(MovesActivity.detail(receipt("x", hashes: [hashA], at: 1_795_118_000, app: PlanWish.wrapped, line: "Unwrap 0.05 WETH")).hasPrefix("Base \u{00B7} "))
    }

    // MARK: Positions, read through a recipe

    private struct Lender: PlanRecipe {
        var atoms: Decimal = 5_000_000
        var fails = false
        var offers: [PlanOffer] { [lend, takeBack] }
        func facts(for wish: PlanWish, wallet: String, chain: PlanChainReading) async throws -> PlanFacts {
            if fails { throw PlanRefusal.offline }
            var facts = PlanFacts()
            facts.positions[PlanFacts.positionKey(app: wish.app, market: nil, token: wish.token)] = atoms
            // A recipe's own keys beside it (shares, what the market can pay) are not a position.
            facts.positions[PlanFacts.positionKey(app: wish.app, market: "0xmarket", token: wish.token) + ":liquidity"] = 9_000_000
            return facts
        }
        func plan(for wish: PlanWish, wallet: String, facts: PlanFacts) throws -> Plan { throw PlanRefusal.notBuilt }
        func reading(of tx: EvmTx, wallet: String) -> PlanReading? { nil }
        func wish(in tx: EvmTx, wallet: String) -> PlanWish? { nil }
    }

    private struct NoChain: PlanChainReading {
        func ethBalance(_ owner: String) async throws -> Decimal { throw PlanRefusal.offline }
        func balance(token: String, owner: String) async throws -> Decimal { throw PlanRefusal.offline }
        func allowance(token: String, owner: String, spender: String) async throws -> Decimal { throw PlanRefusal.offline }
        func call(to: String, data: String) async throws -> String { throw PlanRefusal.offline }
    }

    @Test func aPositionIsWhatTheRecipeReadsFromTheChain() async {
        let found = await MovesPositions.read(wallet: me, offers: offers, recipe: { _ in Lender() }, chain: NoChain())
        #expect(found == [MovesPosition(app: "morpho", token: "USDC")])
        let none = await MovesPositions.read(wallet: me, offers: offers, recipe: { _ in Lender(atoms: 0) }, chain: NoChain())
        #expect(none.isEmpty)
        // A read that fails, no recipe, no withdraw offer, not an address: nothing, never a guess.
        #expect(await MovesPositions.read(wallet: me, offers: offers, recipe: { _ in Lender(fails: true) }, chain: NoChain()).isEmpty)
        #expect(await MovesPositions.read(wallet: me, offers: offers, recipe: { _ in nil }, chain: NoChain()).isEmpty)
        #expect(await MovesPositions.read(wallet: me, offers: [lend, wrap, unwrap], recipe: { _ in Lender() }, chain: NoChain()).isEmpty)
        #expect(await MovesPositions.read(wallet: "bob.eth", offers: offers, recipe: { _ in Lender() }, chain: NoChain()).isEmpty)
    }

    @Test func aPositionInAnotherAppOrTokenIsNotThisOne() {
        var facts = PlanFacts()
        facts.positions[PlanFacts.positionKey(app: "aave", market: nil, token: "USDC")] = 5
        facts.positions[PlanFacts.positionKey(app: "morpho", market: "m", token: "WETH")] = 5
        facts.positions[PlanFacts.positionKey(app: "morpho", market: nil, token: "USDC")] = 0
        facts.positions[PlanFacts.positionKey(app: "morpho", market: "m", token: "USDC") + ":liquidity"] = 5
        #expect(!MovesPositions.has(facts, app: "morpho", token: "USDC"))
        facts.positions[PlanFacts.positionKey(app: "morpho", market: nil, token: "USDC")] = 1
        #expect(MovesPositions.has(facts, app: "morpho", token: "usdc"))
    }

    // MARK: The store

    @MainActor @Test func theStoreShowsOneWalletsPositionOnlyUnderThatWallet() async {
        let store = MovesStore(offers: offers, positions: { wallet, _ in
            wallet.lowercased() == me.lowercased() ? [MovesPosition(app: "morpho", token: "USDC")] : []
        }, receipts: { _ in [] })
        let mine = view([WalletHolding(symbol: "USDC", address: PinnedBase.usdc, balance: "120.537", priceUsd: 1, valueUsd: 120.54, native: nil)])
        let id = "8453:\(PinnedBase.usdc):USDC"
        // Before the read: the holding's own move, no position.
        #expect(store.moves(forHolding: id, in: mine, address: me).map(\.title) == ["Lend 120 USDC on Morpho"])
        await store.load(me)
        #expect(store.moves(forHolding: id, in: mine, address: me).map(\.title) == ["Lend 120 USDC on Morpho"])
        #expect(store.moves(forApp: "morpho", in: mine, address: me).map(\.title) == ["Lend 120 USDC on Morpho", "Withdraw all my USDC from Morpho"])
        #expect(store.appsHeld(for: me, on: []).map(\.id) == ["morpho"])
        #expect(store.appsHeld(for: "0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed", on: []).isEmpty)
        // Another wallet's page gets neither this wallet's position nor its holdings.
        let other = "0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed"
        #expect(store.moves(forApp: "morpho", in: mine, address: other).isEmpty)
        await store.load(other)
        #expect(store.positions.isEmpty)
        #expect(store.moves(forHolding: "8453:nothing", in: mine, address: me).isEmpty)
        #expect(store.moves(forHolding: id, in: nil, address: me).isEmpty)
    }

    @MainActor @Test func withNoOffersTheStoreReadsNothingAndShowsNothing() async {
        let calls = Counter()
        let store = MovesStore(offers: [], positions: { _, _ in
            await calls.add()
            return [MovesPosition(app: "morpho", token: "USDC")]
        }, receipts: { _ in [] })
        await store.load(me)
        #expect(await calls.count == 0)
        let mine = view([WalletHolding(symbol: "USDC", address: PinnedBase.usdc, balance: "120.537", priceUsd: 1, valueUsd: 120.54, native: nil)])
        #expect(store.moves(forHolding: "8453:\(PinnedBase.usdc):USDC", in: mine, address: me).isEmpty)
        #expect(store.moves(forApp: "morpho", in: mine, address: me).isEmpty)
    }

    @MainActor @Test func theStoreRestsBetweenReads() async {
        let calls = Counter()
        var clock = Date(timeIntervalSince1970: 1000)
        let store = MovesStore(offers: offers, positions: { _, _ in
            await calls.add()
            return []
        }, receipts: { _ in [] }, now: { clock })
        await store.load(me)
        await store.load(me)
        #expect(await calls.count == 1)
        await store.load(me, fresh: true)
        #expect(await calls.count == 2)
        clock = clock.addingTimeInterval(MovesStore.restFor + 1)
        await store.load(me)
        #expect(await calls.count == 3)
    }

    #if DEBUG
    @Test func theDemoProducesEveryRow() {
        let sample = SampleWalletView.sample(me)
        // Without the argument the sample wallet is what it always was.
        #expect(!MovesDemo.on)
        #expect(sample.totalUsd == 56.37)
        let demo = [MovesHolding(id: "u", symbol: "USDC", chainId: 8453, balance: Decimal(string: MovesDemo.usdc)!, valueUsd: 120.54),
                    MovesHolding(id: "w", symbol: "WETH", chainId: 8453, balance: Decimal(string: MovesDemo.weth)!, valueUsd: 85.5)]
        #expect(Moves.forHolding(demo[0], offers: MovesDemo.offers).map(\.title) == ["Lend 120 USDC on Morpho"])
        #expect(Moves.forApp("morpho", holdings: demo, positions: MovesDemo.positions, offers: MovesDemo.offers).map(\.title)
            == ["Lend 120 USDC on Morpho", "Withdraw all my USDC from Morpho"])
        #expect(Moves.forHolding(demo[1], offers: MovesDemo.offers).map(\.title) == ["Unwrap all my WETH"])
        let receipt = MovesDemo.receipts(me)[0]
        #expect(MovesActivity.title(receipt) == "Lend 50 USDC on Morpho")
        #expect(MovesActivity.words(receipt) == "put 50 usdc to work on morpho")
        #expect(MovesActivity.link(receipt) != nil)
    }
    #endif
}

private actor Counter {
    private(set) var count = 0
    func add() { count += 1 }
}
