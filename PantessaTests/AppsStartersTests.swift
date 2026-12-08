import Foundation
import Testing
import UIKit
@testable import Pantessa

// Squad ios-seamless, lane apps: the starter sentences the prompt and the bar show for an
// app before anything is known about the wallet. Pinned against the same rule that guards
// a sentence the site sends (`AppAskRule`). No network, nothing signed.

@Suite struct AppStartersTests {
    @Test func everyAppHasStartersAndNoOtherIdDoes() {
        for app in AppCatalog.all {
            let asks = AppStarters.asks(for: app)
            #expect(asks.count >= 2, "\(app.id) has \(asks.count)")
            #expect(asks.count <= AppStarters.limit, "\(app.id) has \(asks.count)")
        }
        #expect(Set(AppStarters.written.keys) == Set(AppCatalog.all.map(\.id)))
    }

    @Test func theRuleDropsNothingThatWasWritten() {
        // A starter the rule refuses would vanish without a word. Each one written is shown.
        for app in AppCatalog.all {
            let written = AppStarters.written[app.id] ?? []
            #expect(AppStarters.asks(for: app).map(\.prompt) == written.map(\.prompt), "\(app.id)")
        }
    }

    @Test func everySentenceIsOneTheRuleCarries() {
        for app in AppCatalog.all {
            for ask in AppStarters.asks(for: app) {
                #expect(AppAskRule.carried(ask.prompt) == ask.prompt, "\(ask.prompt)")
                #expect(!AppAskRule.isRecurring(ask.prompt), "\(ask.prompt)")
                #expect(!AppAskRule.isRecurring(ask.label), "\(ask.label)")
                #expect(ask.prompt.count <= AskReader.maxLength)
                // Never a send: a starter cannot put a recipient in the send sheet.
                switch AskReader.read(ask.prompt) {
                case .send, .empty: Issue.record("\(ask.prompt) reads as a send or as nothing")
                case .problem(let why): #expect(why != AskCommand.needsRecipient, "\(ask.prompt)")
                case .trade, .go, .handOff: break
                }
            }
        }
    }

    @Test func noSentenceNamesAnAddressALinkOrAName() {
        let all = AppCatalog.all.flatMap { AppStarters.asks(for: $0) }
        for ask in all {
            for text in [ask.label, ask.prompt] {
                #expect(!text.lowercased().contains("0x"), "\(text)")
                #expect(!text.contains("://"), "\(text)")
                #expect(!text.contains(".eth"), "\(text)")
                #expect(!text.contains(".com"), "\(text)")
            }
        }
    }

    @Test func theWordsAreTheBrands() {
        let all = AppCatalog.all.flatMap { AppStarters.asks(for: $0) }
        for ask in all {
            for text in [ask.label, ask.prompt] {
                let low = text.lowercased()
                #expect(!low.contains("yeetful"), "\(text)")
                #expect(!low.contains("dune"), "\(text)")
                #expect(!text.contains("\u{2014}"), "an em dash in \(text)")
                #expect(!low.contains("guarantee") && !low.contains("profit"), "\(text)")
            }
        }
    }

    @Test func aLabelFitsARow() {
        for app in AppCatalog.all {
            let asks = AppStarters.asks(for: app)
            for ask in asks {
                #expect(!ask.label.isEmpty)
                #expect(ask.label.count <= 40, "\(ask.label)")
            }
            // Two rows that say the same thing tell nobody which is which.
            #expect(Set(asks.map { $0.label.lowercased() }).count == asks.count, "\(app.id)")
            #expect(Set(asks.map(\.prompt)).count == asks.count, "\(app.id)")
        }
    }

    @Test func uniswapLeadsWithTheSentenceThePhoneRunsItself() throws {
        let uniswap = try #require(AppCatalog.app("uniswap"))
        let first = try #require(AppStarters.asks(for: uniswap).first)
        guard case .trade = AskReader.read(first.prompt) else {
            Issue.record("\(first.prompt) is not read as a trade")
            return
        }
        // A sentence the phone would turn into a trade is shown as the sentence itself.
        #expect(first.label == first.prompt)
    }

    @Test func theSitesStartersAreAllHere() throws {
        // `lib/splash/sources.ts SOURCE_PREVIEWS` on 2026-12-08, by the phone's app ids.
        let site: [String: [String]] = [
            "uniswap": ["What is the current price of ETH in USDC on Uniswap?", "Quote swapping 100 USDC to ETH on Base"],
            "cow": ["Quote swapping 100 USDC to WETH on CoW", "What makes CoW Protocol swaps different from a regular DEX swap?"],
            "aave": ["Supply 10 USDC to Aave on Ethereum", "What are the best supply APYs on Aave right now?"],
            "morpho": ["Lend 100 USDC on Morpho", "What are the best supply APYs on Morpho right now?"],
            "lido": ["Help me stake on Lido", "What is the current Lido staking APR?"],
            "hyperliquid": ["Deposit 10 USDC to Hyperliquid", "What are the top Hyperliquid markets by volume today?"],
            "robinhood": ["Buy $10 of AAPL on Robinhood Chain", "What tokenized stocks can I trade on Robinhood Chain?"],
            "opensea": ["What NFT collections are trending on OpenSea right now?", "What is the floor price of Pudgy Penguins on OpenSea?",
                        "Show me the cheapest live Pudgy Penguins listings on OpenSea"],
            "snapshot": ["What are the most active DAOs on Snapshot right now?", "Show me interesting governance proposals closing soon on Snapshot"],
        ]
        for (id, prompts) in site {
            let app = try #require(AppCatalog.app(id))
            let mine = AppStarters.asks(for: app).map(\.prompt)
            for prompt in prompts { #expect(mine.contains(prompt), "\(id): \(prompt)") }
        }
    }

    @Test func anUnknownAppHasNone() {
        let stranger = WalletApp(id: "stranger", slugs: ["stranger-free"], name: "Stranger", does: "Nothing")
        #expect(AppStarters.asks(for: stranger).isEmpty)
        #expect(AppStarters.asks(for: stranger, live: []).isEmpty)
    }

    @Test func theWalletsOwnSentencesLeadAndNothingRepeats() throws {
        let aave = try #require(AppCatalog.app("aave"))
        let live = [AppAsk(label: "Withdraw my USDC", prompt: "Withdraw all my USDC from Aave"),
                    AppAsk(label: "Supply 10 USDC", prompt: "supply 10 usdc to aave on ethereum")]
        let asks = AppStarters.asks(for: aave, live: live)
        #expect(asks.map(\.label) == ["Withdraw my USDC", "Supply 10 USDC", "Best supply APYs"])
        // The wallet's own wording of a sentence wins over the starter's.
        #expect(asks[1].prompt == "supply 10 usdc to aave on ethereum")
        // With nothing from the wallet, the starters alone.
        #expect(AppStarters.asks(for: aave, live: []) == AppStarters.asks(for: aave))
    }

    @Test func aPromptNeverShowsMoreThanTheLimit() throws {
        let opensea = try #require(AppCatalog.app("opensea"))
        let live = (1...6).map { AppAsk(label: "List NFT \($0)", prompt: "List my NFT number \($0) on OpenSea") }
        let asks = AppStarters.asks(for: opensea, live: live)
        #expect(asks.count == AppStarters.limit)
        #expect(asks == Array(live.prefix(AppStarters.limit)))
    }

    @Test func aSectionsSentencesAreEachCardsOnce() {
        let ask = AppAsk(label: "Supply 10 USDC", prompt: "Supply 10 USDC to Aave on Ethereum")
        let other = AppAsk(label: "Withdraw my USDC", prompt: "Withdraw all my USDC from Aave")
        let section = AppSection(app: AppCatalog.all[2], tiles: [
            AppTile(id: "a", slug: "aave", title: "One", asks: [ask, other]),
            AppTile(id: "b", slug: "aave", title: "Two", asks: [ask]),
        ])
        #expect(section.asks == [ask, other])
    }
}

@Suite struct AppStripTests {
    @Test func aMarkAndItsGapMakeAFullTarget() {
        // The mark is 36 points; half the gap on each side is its own. 44 across, 44 tall.
        #expect(AppStrip.mark + AppStrip.gap >= 44)
        #expect(AppStrip.largest >= AppStrip.mark)
    }

    @Test func everyAppHasItsMarkInTheCatalog() {
        // An app with no drawing would be an empty square in the strip.
        for app in AppCatalog.all {
            #expect(UIImage(named: app.mark) != nil, "\(app.mark)")
        }
    }
}
