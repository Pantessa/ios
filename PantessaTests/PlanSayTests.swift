import Foundation
import Testing
@testable import Pantessa

// Squad ios-plan (2026-12-15), lane say. A typed sentence into a wish (`PlanReader`), the
// order against a swap, a send and a place to go (`AskReader`), the line the prompt reads
// back, the door between Go and the plan, and words from outside the app. Pure: no
// network, no key, nothing signed. Every reader call here names its offers, so nothing
// depends on which recipes have landed.

private let friend = "0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed"

/// This run's recipes, as the reader is told about them.
private let four: [PlanOffer] = [
    PlanOffer(verb: .supply, app: "morpho", tokens: ["USDC"]),
    PlanOffer(verb: .withdraw, app: "morpho", tokens: ["USDC"]),
    PlanOffer(verb: .wrap, app: PlanWish.wrapped, tokens: ["ETH"]),
    PlanOffer(verb: .unwrap, app: PlanWish.wrapped, tokens: ["WETH"]),
]

/// Recipes that do not exist yet: the reader must take them with no change of its own.
private let later: [PlanOffer] = [
    PlanOffer(verb: .supply, app: "aave", tokens: ["USDC", "DAI"]),
    PlanOffer(verb: .withdraw, app: "aave", tokens: ["USDC", "DAI"]),
    PlanOffer(verb: .supply, app: "cow", tokens: ["WETH"]),
    PlanOffer(verb: .supply, app: "sometime", tokens: ["USDC"]),
]

private func read(_ text: String, _ offers: [PlanOffer] = four) -> PlanWish? { PlanReader.read(text, offers: offers) }

/// What a sentence must read to, apart from its words.
private struct Want: Equatable, CustomStringConvertible {
    let verb: PlanWish.Verb
    let app: String
    let token: String
    let amount: PlanWish.Amount

    init(_ verb: PlanWish.Verb, _ app: String, _ token: String, _ amount: PlanWish.Amount) {
        self.verb = verb; self.app = app; self.token = token; self.amount = amount
    }

    init?(_ wish: PlanWish?) {
        guard let wish else { return nil }
        self.init(wish.verb, wish.app, wish.token, wish.amount)
    }

    var description: String { "\(verb) \(app) \(token) \(amount)" }
}

private func lend(_ digits: String) -> Want { Want(.supply, "morpho", "USDC", .exact(digits)) }
private func back(_ digits: String) -> Want { Want(.withdraw, "morpho", "USDC", .exact(digits)) }
private func wrap(_ digits: String) -> Want { Want(.wrap, PlanWish.wrapped, "ETH", .exact(digits)) }
private func unwrap(_ digits: String) -> Want { Want(.unwrap, PlanWish.wrapped, "WETH", .exact(digits)) }

@Suite struct PlanReaderTests {
    // MARK: Sentences that must read

    @Test func lending() {
        let table: [(String, Want)] = [
            ("lend 50 USDC on Morpho", lend("50")),
            ("Lend 50 USDC on Morpho", lend("50")),
            ("LEND 50 USDC ON MORPHO", lend("50")),
            ("lend 50 usdc on morpho", lend("50")),
            ("supply 50 USDC to Morpho", lend("50")),
            ("supply 50 usdc on morpho", lend("50")),
            ("deposit 50 USDC in Morpho", lend("50")),
            ("deposit 50 USDC into Morpho", lend("50")),
            ("deposit 50 usdc on morpho", lend("50")),
            ("lend 50usdc on morpho", lend("50")),
            ("lend 50 $USDC on Morpho", lend("50")),
            ("lend 0.5 usdc on morpho", lend("0.5")),
            ("lend .5 usdc on morpho", lend("0.5")),
            ("lend 50.00 usdc on morpho", lend("50.00")),
            ("lend 1234.567891 usdc on morpho", lend("1234.567891")),
            ("lend 50 of my usdc on morpho", lend("50")),
            ("lend 50 USDC on Morpho.", lend("50")),
            ("lend 50 USDC on Morpho!", lend("50")),
            ("  lend   50  USDC  on  Morpho  ", lend("50")),
            // On Base, said or not.
            ("lend 50 USDC on Morpho on Base", lend("50")),
            ("lend 50 usdc on morpho on base chain", lend("50")),
            ("lend 50 usdc on morpho on the base chain", lend("50")),
            ("lend 50 usdc on morpho on base network", lend("50")),
            // Polite words.
            ("please lend 50 USDC on Morpho", lend("50")),
            ("lend 50 USDC on Morpho please", lend("50")),
            ("can you lend 50 usdc on morpho please", lend("50")),
            ("I want to lend 50 USDC on Morpho", lend("50")),
            ("i'd like to supply 50 usdc to morpho on base, thanks".replacingOccurrences(of: ",", with: ""), lend("50")),
            ("hey pantessa lend 50 usdc on morpho now", lend("50")),
            // Dollars mean USDC, to the cent.
            ("lend $50 on Morpho", lend("50")),
            ("lend $50.25 on morpho", lend("50.25")),
            ("lend $ 50 on morpho", lend("50")),
            ("lend 50 dollars on morpho", lend("50")),
            ("lend 50 usd on morpho", lend("50")),
            ("lend 50 bucks on morpho", lend("50")),
            ("lend $50 of USDC on Morpho", lend("50")),
            ("lend $50 worth of usdc on morpho", lend("50")),
            ("lend $50 in usdc on morpho", lend("50")),
            ("lend $50 usdc on morpho", lend("50")),
            ("deposit $50 in morpho", lend("50")),
            ("deposit $50 into morpho on base", lend("50")),
            // Everything.
            ("lend all my USDC on Morpho", Want(.supply, "morpho", "USDC", .all)),
            ("lend all usdc on morpho", Want(.supply, "morpho", "USDC", .all)),
            ("lend all of my usdc on morpho", Want(.supply, "morpho", "USDC", .all)),
            ("supply max usdc to morpho", Want(.supply, "morpho", "USDC", .all)),
        ]
        for (text, want) in table { #expect(Want(read(text)) == want, "\(text)") }
    }

    @Test func takingItBack() {
        let all = Want(.withdraw, "morpho", "USDC", .all)
        let table: [(String, Want)] = [
            ("withdraw 20 USDC from Morpho", back("20")),
            ("Withdraw 20 USDC from Morpho", back("20")),
            ("take out 20 USDC from Morpho", back("20")),
            ("pull 20 USDC from Morpho", back("20")),
            ("pull out 20 usdc from morpho", back("20")),
            ("redeem 20 usdc from morpho", back("20")),
            ("withdraw 20 usdc out of morpho", back("20")),
            ("withdraw 20 of my usdc from morpho", back("20")),
            ("withdraw 20.5 usdc from morpho on base", back("20.5")),
            ("withdraw $20 from morpho", back("20")),
            ("withdraw 20 dollars from morpho", back("20")),
            ("please withdraw 20 usdc from morpho", back("20")),
            ("withdraw all USDC from Morpho", all),
            ("withdraw all my USDC from Morpho", all),
            ("Withdraw all my USDC from Morpho", all),
            ("withdraw all of my usdc from morpho", all),
            ("withdraw all the usdc from morpho", all),
            ("withdraw everything usdc from morpho", all),
            ("withdraw max usdc from morpho", all),
            ("withdraw maximum usdc from morpho on base", all),
            ("take out all my usdc from morpho", all),
            ("pull all my usdc from morpho", all),
        ]
        for (text, want) in table { #expect(Want(read(text)) == want, "\(text)") }
    }

    @Test func wrapping() {
        let table: [(String, Want)] = [
            ("wrap 0.01 ETH", wrap("0.01")),
            ("Wrap 0.01 ETH", wrap("0.01")),
            ("wrap 0.01 eth", wrap("0.01")),
            ("wrap 0.01eth", wrap("0.01")),
            ("wrap .5 ether", wrap("0.5")),
            ("wrap 1 eth", wrap("1")),
            ("wrap 0.01 ETH to WETH", wrap("0.01")),
            ("wrap 0.01 eth into weth", wrap("0.01")),
            ("wrap 0.01 eth as weth", wrap("0.01")),
            ("wrap 0.01 eth for weth", wrap("0.01")),
            ("wrap 0.01 eth to wrapped eth", wrap("0.01")),
            ("wrap 0.01 eth -> weth", wrap("0.01")),
            ("wrap 0.01 ETH \u{2192} WETH", wrap("0.01")),
            ("wrap 0.01 ETH on Base", wrap("0.01")),
            ("wrap 0.01 eth to weth on base", wrap("0.01")),
            ("please wrap 0.01 eth", wrap("0.01")),
            ("wrap 0.01 of my eth", wrap("0.01")),
            ("wrap all my ETH", Want(.wrap, PlanWish.wrapped, "ETH", .all)),
            ("wrap all eth", Want(.wrap, PlanWish.wrapped, "ETH", .all)),
            ("wrap max eth to weth", Want(.wrap, PlanWish.wrapped, "ETH", .all)),
            ("unwrap 0.02 WETH", unwrap("0.02")),
            ("Unwrap 0.02 WETH", unwrap("0.02")),
            ("unwrap 0.02weth", unwrap("0.02")),
            ("unwrap 0.02 weth to eth", unwrap("0.02")),
            ("unwrap 0.02 weth back to eth", unwrap("0.02")),
            ("unwrap 0.02 weth into ether", unwrap("0.02")),
            ("unwrap 0.02 weth for native eth", unwrap("0.02")),
            ("unwrap 0.02 weth on base", unwrap("0.02")),
            ("unwrap all my WETH", Want(.unwrap, PlanWish.wrapped, "WETH", .all)),
            ("Unwrap all my WETH", Want(.unwrap, PlanWish.wrapped, "WETH", .all)),
            ("unwrap all of my weth back to eth", Want(.unwrap, PlanWish.wrapped, "WETH", .all)),
            ("unwrap everything weth", Want(.unwrap, PlanWish.wrapped, "WETH", .all)),
        ]
        for (text, want) in table { #expect(Want(read(text)) == want, "\(text)") }
    }

    /// Everything else of a wish read from typed words: no market picked, on Base, and the
    /// words are the person's own.
    @Test func theRestOfAWish() throws {
        let wish = try #require(read("  Lend 50 usdc\non   Morpho, please".replacingOccurrences(of: ",", with: "")))
        #expect(wish.words == "Lend 50 usdc on Morpho please")
        #expect(wish.market == nil)
        #expect(wish.chainId == WalletChain.base)
        #expect(read("wrap 0.01 ETH \u{2192} WETH")?.words == "wrap 0.01 ETH \u{2192} WETH")
        #expect(PlanReader.words("\twrap\r\n0.01   ETH \n") == "wrap 0.01 ETH")
        // Every wish read is one an offer takes.
        for text in ["lend 50 usdc on morpho", "withdraw all my usdc from morpho", "wrap 0.01 eth", "unwrap 0.02 weth"] {
            let wish = try #require(read(text))
            #expect(four.contains { $0.takes(wish) }, "\(text)")
        }
    }

    // MARK: Near-misses: one word left over, and it is not read

    @Test func oneWordLeftOverIsNil() {
        let misses = [
            // Another chain.
            "lend 50 usdc on morpho on ethereum", "lend 50 usdc on morpho on arbitrum", "lend 50 usdc on morpho on mainnet",
            "lend 50 usdc on ethereum on morpho", "wrap 0.01 eth on arbitrum", "wrap 0.01 eth on optimism", "wrap 0.01 eth on ethereum",
            "unwrap 0.02 weth on arbitrum", "withdraw 20 usdc from morpho on optimism", "withdraw 20 usdc from morpho on solana",
            "lend 50 usdc on base", "lend 50 usdc on morpho base",
            // A time, a condition, a rate it should reach.
            "lend 50 usdc on morpho every week", "lend 50 usdc on morpho weekly", "wrap 0.01 eth every day",
            "lend 50 usdc on morpho when it hits 5%", "lend 50 usdc on morpho at 5%", "lend 50 usdc on morpho at 5% apy",
            "lend 50 usdc on morpho if the rate is above 4%", "withdraw 20 usdc from morpho tomorrow",
            "withdraw 20 usdc from morpho when eth hits 5000", "wrap 0.01 eth when gas is low", "lend 50 usdc on morpho for a month",
            "lend 50 usdc on morpho twice", "lend 50 usdc on morpho again",
            // A third token, or two things at once.
            "lend 50 usdc and dai on morpho", "lend 50 usdc dai on morpho", "wrap 0.01 eth and 0.02 weth",
            "lend 50 usdc on morpho and wrap 0.01 eth", "wrap 0.01 eth then lend 50 usdc on morpho", "wrap 0.01 eth to weth to usdc",
            // No amount.
            "lend usdc on morpho", "lend my usdc on morpho", "lend some usdc on morpho", "wrap eth", "wrap my eth", "unwrap weth",
            "withdraw from morpho", "withdraw usdc from morpho", "withdraw my usdc from morpho", "lend on morpho",
            "lend", "supply", "deposit", "withdraw", "wrap", "unwrap", "take out", "pull", "pull out", "redeem",
            // Everything, of nothing named.
            "withdraw everything from morpho", "withdraw all from morpho", "lend everything on morpho", "wrap everything", "wrap all", "unwrap max",
            // No app, or an app with no offer.
            "lend 50 usdc", "supply 50 usdc", "deposit 50 usdc", "withdraw 20 usdc", "lend $50", "lend 50 usdc on",
            "lend 50 usdc on aave", "supply 10 usdc to aave", "supply 10 USDC to Aave on Ethereum", "deposit 10 usdc to hyperliquid",
            "withdraw 20 usdc from aave", "withdraw 20 usdc from binance", "withdraw 20 usdc from my wallet",
            "lend 50 usdc on morpho blue", "lend 50 usdc on the morpho vault", "lend 50 usdc on morphoo", "lend 50 usdc on weth",
            "deposit 5 usdc to my savings account",
            // A token the offer does not take.
            "lend 50 dai on morpho", "lend 0.5 weth on morpho", "lend 0.5 eth on morpho", "withdraw 20 dai from morpho",
            "wrap 0.01 weth", "unwrap 0.02 eth", "wrap 5 usdc", "wrap 0.01 btc", "unwrap 0.02 usdc", "lend 50 on morpho",
            // Dollars of a token that is not a dollar, or past the cent.
            "wrap $5 of eth", "wrap $5", "unwrap $5 of weth", "lend $50.123 on morpho", "lend $50 of eth on morpho", "lend $50 of on morpho",
            // The wrong small word.
            "lend 50 usdc from morpho", "lend 50 usdc morpho", "withdraw 20 usdc on morpho", "withdraw 20 usdc to morpho",
            "withdraw 20 usdc morpho", "wrap 0.01 eth to usdc", "wrap 0.01 eth to eth", "unwrap 0.02 weth to weth", "unwrap 0.02 weth to usdc",
            "wrap 0.01 eth back to weth", "wrap 0.01 eth to", "wrap 0.01 eth weth", "wrap 0.01 eth to weth on uniswap", "wrap 0.01 eth via uniswap",
            // Another thing Morpho does, which no recipe here takes.
            "supply 0.5 weth collateral on morpho", "supply 50 usdc as collateral on morpho", "withdraw 20 usdc collateral from morpho",
            "borrow 50 usdc on morpho", "repay 50 usdc on morpho", "stake 1 eth on lido", "add 50 usdc to morpho", "put 50 usdc in morpho",
            // An amount that is not plain digits.
            "lend about 50 usdc on morpho", "lend half my usdc on morpho", "wrap 50% of my eth", "wrap half my eth", "lend 1,000 usdc on morpho",
            "lend 50k usdc on morpho", "lend 5e3 usdc on morpho", "lend -5 usdc on morpho", "lend 5. usdc on morpho", "lend 5.5.5 usdc on morpho",
            "lend fifty usdc on morpho", "lend 0 usdc on morpho", "lend 0.00 usdc on morpho", "wrap 0 eth", "lend $0 on morpho",
            "lend 0x50 usdc on morpho", "lend 50 50 usdc on morpho",
            // Somebody else in it.
            "lend 50 usdc on morpho for \(friend)", "withdraw 20 usdc from morpho to \(friend)", "wrap 0.01 eth to \(friend)",
            "lend 50 usdc on morpho for vitalik.eth",
            // A question is asked, not told.
            "lend 50 usdc on morpho?", "wrap 0.01 eth?", "should i lend 50 usdc on morpho", "what if i lend 50 usdc on morpho",
            "how do i wrap 0.01 eth", "is it safe to lend 50 usdc on morpho", "why lend 50 usdc on morpho",
            // Not the plain letters and digits a keyboard types.
            "lend \u{FF15}\u{FF10} usdc on morpho", "lend 50 usd\u{0441} on morpho", "ta\u{212A}e out 20 usdc from morpho",
            "lend 50 usdc on m\u{043E}rpho", "wrap 0.01 \u{039E}", "lend 50 usdc on morpho \u{1F680}",
            // Nothing.
            "", "   ", "\n",
        ]
        for text in misses { #expect(read(text) == nil, "\(text)") }
    }

    /// A full stop is a decimal point, as the swap's reader has it, and the digits are kept
    /// as typed so the line read back shows exactly what was read (security N8).
    @Test func theDigitsAreKeptAsTyped() {
        #expect(Want(read("lend 1.000 usdc on morpho")) == lend("1.000"))
        #expect(AskReading.of("lend 1.000 usdc on morpho", offers: four)?.line == "Lend 1.000 USDC on Morpho on Base.")
        #expect(Want(read("lend 007 usdc on morpho")) == lend("7"))
        #expect(Want(read("wrap 0.010 eth")) == wrap("0.010"))
        #expect(read("lend 1,000 usdc on morpho") == nil)
        #expect(read("lend 1.000,50 usdc on morpho") == nil)
    }

    @Test func aRecoveryPhraseOrALongSentenceIsNotRead() {
        let phrase = "legal winner thank year wave sausage worth useful legal winner thank yellow"
        #expect(read(phrase) == nil)
        #expect(read("lend 50 usdc on morpho " + phrase) == nil)
        let long = "please " + String(repeating: "please ", count: 45) + "lend 50 usdc on morpho"
        #expect(long.count > AskReader.maxLength)
        #expect(read(long) == nil)
    }

    // MARK: Only what an offer takes

    @Test func withNoOffersItReadsNothing() {
        for text in ["lend 50 USDC on Morpho", "withdraw all my USDC from Morpho", "wrap 0.01 ETH", "unwrap 0.02 WETH", "Lend $50 on Morpho"] {
            #expect(read(text, []) == nil, "\(text)")
        }
    }

    @Test func theVerbTheAppAndTheTokenMustMatchAnOffer() {
        let onlyLend = [PlanOffer(verb: .supply, app: "morpho", tokens: ["USDC"])]
        #expect(Want(read("lend 50 usdc on morpho", onlyLend)) == lend("50"))
        #expect(read("withdraw 20 usdc from morpho", onlyLend) == nil)
        #expect(read("wrap 0.01 eth", onlyLend) == nil)
        #expect(read("unwrap 0.02 weth", onlyLend) == nil)
        let onlyWrap = [PlanOffer(verb: .wrap, app: PlanWish.wrapped, tokens: ["ETH"])]
        #expect(Want(read("wrap 0.01 eth", onlyWrap)) == wrap("0.01"))
        #expect(read("unwrap 0.02 weth", onlyWrap) == nil)
        #expect(read("lend 50 usdc on morpho", onlyWrap) == nil)
        // Dollars with no token named are USDC, and only where USDC is offered.
        let dai = [PlanOffer(verb: .supply, app: "morpho", tokens: ["DAI"])]
        #expect(read("lend $50 on morpho", dai) == nil)
        #expect(Want(read("lend $50 of dai on morpho", dai)) == Want(.supply, "morpho", "DAI", .exact("50")))
        #expect(Want(read("lend 50 dai on morpho", dai)) == Want(.supply, "morpho", "DAI", .exact("50")))
    }

    /// The next recipe needs no change in the reader: an app is any name or id with an offer.
    @Test func anAppIsAnyNameOrIdThatHasAnOffer() {
        let all = four + later
        #expect(Want(read("supply 10 USDC to Aave", all)) == Want(.supply, "aave", "USDC", .exact("10")))
        #expect(Want(read("lend 10 dai on aave", all)) == Want(.supply, "aave", "DAI", .exact("10")))
        #expect(Want(read("withdraw all my DAI from Aave", all)) == Want(.withdraw, "aave", "DAI", .all))
        #expect(Want(read("lend 50 usdc on morpho", all)) == lend("50"))
        // A name of two words, said as the catalog says it, as one word, or by its id.
        for text in ["deposit 0.5 weth into CoW Swap", "deposit 0.5 weth into cowswap", "deposit 0.5 WETH into cow"] {
            #expect(Want(read(text, all)) == Want(.supply, "cow", "WETH", .exact("0.5")), "\(text)")
        }
        // An app the catalog has never heard of is said by its id.
        #expect(Want(read("lend 5 usdc on sometime", all)) == Want(.supply, "sometime", "USDC", .exact("5")))
        // Still only what is offered: Aave takes no ETH here, CoW no USDC, and on Ethereum is not Base.
        #expect(read("supply 1 eth to aave", all) == nil)
        #expect(read("deposit 5 usdc into cow swap", all) == nil)
        #expect(read("supply 10 USDC to Aave on Ethereum", all) == nil)
        #expect(read("withdraw 5 weth from cow swap", all) == nil)
        // Two contracts that both wrap the same token: which one is not said, so it is not read.
        let two = four + [PlanOffer(verb: .wrap, app: "other", tokens: ["ETH"])]
        #expect(read("wrap 0.01 eth", two) == nil)
        #expect(Want(read("unwrap 0.02 weth", two)) == unwrap("0.02"))
    }

    // MARK: The phone's own sentences

    /// `PlanWords.sentence` writes the rows the phone composes (lane moves). Every one of
    /// them must read back as the same wish: every verb, both shapes of amount, every offer.
    @Test func everySentenceThePhoneWritesReadsBackAsTheSameWish() {
        let offers = four + later + PlanRecipes.offers
        let amounts: [PlanWish.Amount] = [.exact("50"), .exact("0.004"), .exact("120.5"), .exact("1"), .all]
        var seen = Set<PlanWish.Verb>()
        var count = 0
        // A name is not a token and an amount: its sentences are read back in `PlanNameTests`.
        for offer in offers where offer.verb != .register {
            for token in offer.tokens {
                for amount in amounts {
                    let written = PlanWords.wish(offer.verb, app: offer.app, token: token, amount: amount)
                    #expect(PlanReader.read(written.words, offers: offers) == written, "\(written.words)")
                    // And in small letters, as a person would type it back.
                    #expect(Want(PlanReader.read(written.words.lowercased(), offers: offers)) == Want(written), "\(written.words.lowercased())")
                    seen.insert(offer.verb)
                    count += 1
                }
            }
        }
        #expect(seen == Set(PlanWish.Verb.allCases).subtracting([.register]))
        #expect(count >= 40)
        #expect(PlanWords.sentence(.supply, app: "morpho", token: "USDC", amount: .exact("50")) == "Lend 50 USDC on Morpho")
        #expect(PlanWords.sentence(.withdraw, app: "morpho", token: "USDC", amount: .all) == "Withdraw all my USDC from Morpho")
        #expect(PlanWords.sentence(.wrap, app: PlanWish.wrapped, token: "ETH", amount: .exact("0.01")) == "Wrap 0.01 ETH")
        #expect(PlanWords.sentence(.unwrap, app: PlanWish.wrapped, token: "WETH", amount: .all) == "Unwrap all my WETH")
    }

    /// Whatever the recipes in this build offer, the reader reads the phone's sentence for
    /// it with the default offers too (nothing to check while the seats are empty).
    @Test func theRecipesInThisBuildReadBack() {
        for offer in PlanRecipes.offers where offer.verb != .register {
            for token in offer.tokens {
                let written = PlanWords.wish(offer.verb, app: offer.app, token: token, amount: .exact("1"))
                #expect(PlanReader.read(written.words) == written, "\(written.words)")
                #expect(AskReader.read(written.words, offers: PlanRecipes.offers) == .wish(written), "\(written.words)")
            }
        }
        // A name, through the front door: the plan reader claims it before a swap or a send can.
        let name = NameRecipe.wish(label: "nate", years: 2)!
        #expect(AskReader.read(name.words, offers: PlanRecipes.offers) == .wish(name))
        #expect(AskReader.read("buy nate.base.eth", offers: PlanRecipes.offers) == .wish(NameRecipe.wish(label: "nate", words: "buy nate.base.eth")!))
    }
}

// MARK: - The order against a swap, a send and a place to go

@Suite struct PlanSayOrderTests {
    private let markets = AskMarkets([Market(symbol: "BTC", name: "Bitcoin"), Market(symbol: "ETH", name: "Ethereum"),
                                      Market(symbol: "AAPL", name: "Apple"), Market(symbol: "MORPHO", name: "Morpho")])

    private func ask(_ text: String, _ offers: [PlanOffer] = four) -> AskCommand { AskReader.read(text, markets: markets, offers: offers) }

    /// What the reader claimed before this run it claims the same way now, and the wish
    /// reader takes none of it.
    @Test func aSwapASendAndAPlaceAreWhatTheyWere() {
        let claimed = [
            "swap $5 of ETH to USDC", "swap $1.32 worth of ETH to USDC on base", "sell 0.001 eth", "sell $5 of weth for dai",
            "buy $5 of ETH", "convert 5usdc into eth", "trade 5 usdc for weth", "exchange 5 dai for usdc", "buy 0.001 ETH",
            "send 5 USDC to \(friend)", "transfer 0.001 eth to \(friend)", "pay 5 usdc to \(friend)", "send 5 usdc",
            "receive", "deposit", "my deposit address", "deposit address", "address", "qr code", "show me my address",
            "wallet", "my wallet", "balance", "what's my balance", "holdings", "activity", "history", "transactions",
            "ETH", "btc", "bitcoin", "show me BTC", "chart ETH", "price of AAPL", "morpho", "show me morpho", "open the wallet",
        ]
        for text in claimed {
            let before = ask(text, [])
            #expect(before != .handOff, "\(text) was claimed before")
            #expect(ask(text) == before, "\(text)")
            #expect(PlanReader.read(text, offers: four + later) == nil, "\(text)")
        }
    }

    /// An ETH and WETH pair said as a swap was handed to Pantessa's chat, and still is:
    /// only "wrap" and "unwrap" make a wish.
    @Test func aSwapOfEthForWethStaysWhatItWas() {
        for text in ["swap ETH for WETH", "swap 0.01 ETH for WETH", "swap 0.01 eth to weth", "convert 0.02 WETH to ETH",
                     "convert my WETH to ETH", "sell 0.01 eth for weth", "trade 0.01 weth for eth", "buy $5 of weth with eth"] {
            #expect(ask(text, []) == .handOff, "\(text)")
            #expect(ask(text) == .handOff, "\(text)")
            #expect(PlanReader.read(text, offers: four) == nil, "\(text)")
        }
    }

    /// "deposit" alone is Receive, as it was. With an amount, a token and an app that has
    /// an offer it is a wish, and never Receive.
    @Test func depositIsReceiveUntilItSaysHowMuchAndWhere() {
        for text in ["deposit", "Deposit", "show me deposit", "open deposit", "deposit address", "my deposit address"] {
            #expect(ask(text) == .go(.receive), "\(text)")
        }
        guard case .wish(let wish) = ask("deposit 50 USDC on Morpho") else { Issue.record("not a wish"); return }
        #expect(Want(wish) == lend("50"))
        #expect(wish.words == "deposit 50 USDC on Morpho")
        // Not Receive and not a wish: Pantessa's chat answers these, as before.
        for text in ["deposit 5 USDC", "deposit 5 USDC to Aave", "deposit eth", "deposit 50 usdc on morpho on ethereum"] {
            #expect(ask(text) == .handOff, "\(text)")
        }
    }

    @Test func aWishIsReadAfterAPlaceAndBesideATrade() {
        #expect(ask("lend 50 usdc on morpho") == .wish(PlanWish(verb: .supply, app: "morpho", token: "USDC", amount: .exact("50"), words: "lend 50 usdc on morpho")))
        #expect(ask("  Wrap 0.01 ETH  ") == .wish(PlanWish(verb: .wrap, app: PlanWish.wrapped, token: "ETH", amount: .exact("0.01"), words: "Wrap 0.01 ETH")))
        #expect(ask("please withdraw all my usdc from morpho") == .wish(PlanWish(verb: .withdraw, app: "morpho", token: "USDC", amount: .all, words: "please withdraw all my usdc from morpho")))
        // A market that shares the app's name is still its chart when it stands alone.
        #expect(ask("morpho") == .go(.chart("MORPHO")))
        #expect(ask("chart morpho") == .go(.chart("MORPHO")))
        // With no offers the same sentences go where they went before: to Pantessa's chat.
        for text in ["lend 50 usdc on morpho", "wrap 0.01 eth", "unwrap 0.02 weth", "withdraw all my usdc from morpho"] {
            #expect(ask(text, []) == .handOff, "\(text)")
        }
        // A near-miss is not run as nearly a wish: it is Pantessa's to answer.
        for text in ["lend 50 usdc on morpho every week", "wrap 0.01 eth on arbitrum", "lend 50 usdc and dai on morpho",
                     "lend 50 usdc on morpho when the rate hits 5%", "wrap 0.01 eth?"] {
            #expect(ask(text) == .handOff, "\(text)")
        }
        // A secret is caught before anything is read.
        let phrase = "legal winner thank year wave sausage worth useful legal winner thank yellow"
        if case .problem = ask(phrase) {} else { Issue.record("a recovery phrase was read") }
    }

    // MARK: The line read back

    @Test func thePromptReadsAWishBackLikeASwap() {
        func reading(_ text: String) -> AskReading? { AskReading.of(text, markets: markets, offers: four) }
        #expect(reading("lend 50 usdc on morpho") == AskReading(kind: .app, line: "Lend 50 USDC on Morpho on Base.", detail: AskReading.reviewDetail))
        #expect(reading("deposit $50 into morpho")?.line == "Lend 50 USDC on Morpho on Base.")
        #expect(reading("take out all my usdc from morpho")?.line == "Withdraw all my USDC from Morpho on Base.")
        #expect(reading("wrap .5 ether to weth")?.line == "Wrap 0.5 ETH on Base.")
        #expect(reading("unwrap max weth")?.line == "Unwrap all my WETH on Base.")
        // The same sense a swap has: the app does it, and a review stands before a signature.
        let swap = reading("swap $5 of ETH to USDC")
        let wish = reading("wrap 0.01 eth")
        #expect(wish?.kind == swap?.kind)
        #expect(wish?.detail == swap?.detail)
        #expect(wish?.detail(connected: true) == AskReading.reviewDetail)
        // A near-miss says what will happen to it instead: Pantessa answers.
        #expect(reading("wrap 0.01 eth on arbitrum") == AskReading(kind: .talk, line: AskReading.talkLine, detail: AskReading.talkDetail))
        #expect(AskReading.of("wrap 0.01 eth", markets: markets, offers: [])?.kind == .talk)
        for line in ["Lend 50 USDC on Morpho on Base.", AskSheet.logInForPlanSentence, AskRunner.busy] {
            #expect(!line.contains("\u{2014}"))
            #expect(!line.lowercased().contains("yeetful"))
        }
    }

    /// A wish sentence led somewhere, so it may be offered again. It has no address in it.
    @Test func aWishSentenceIsKeptAsARecentOne() {
        #expect(AskRecents.keepable("Lend 50 USDC on Morpho"))
        #expect(AskRecents.keepable("wrap 0.01 eth to weth"))
        #expect(AskRecents.adding("wrap 0.01 eth", to: ["Chart BTC"]) == ["wrap 0.01 eth", "Chart BTC"])
    }

    /// A sentence on an app's card (the site's text) is still only typed. One that reads as
    /// a wish is carried like one that reads as a trade (lane say added the case to lane
    /// moves' switch, one word).
    @Test func aCardsSentenceThatIsAWishIsCarried() {
        #expect(AppAskRule.carried("Lend 100 USDC on Morpho") == "Lend 100 USDC on Morpho")
    }
}

// MARK: - From Go to the plan

@MainActor @Suite struct PlanSayDoorTests {
    private func wallet(_ kind: String) async -> AppWallet {
        let wallet = AppWallet(isOn: { true }, makeBackend: { PreviewWalletBackend(kind) }, knownAddress: { nil })
        await wallet.restore()
        return wallet
    }

    private func runner(_ wallet: AppWallet?, offers: [PlanOffer] = four) -> AskRunner {
        var runner = AskRunner(wallet: wallet)
        runner.sleep = { _ in }
        runner.offers = offers
        // Nothing of this runner's is on its way. The app's own count is one for the whole
        // process, and another suite running beside this one counts a send in and out.
        runner.isBusy = { false }
        return runner
    }

    private let wish = PlanWish(verb: .supply, app: "morpho", token: "USDC", amount: .exact("50"), words: "lend 50 usdc on morpho")

    @Test func goOnAWishIsThePlanForAWalletThatCanSign() async {
        let ready = await wallet("ready")
        guard case .plan(let opened) = await runner(ready).run("lend 50 usdc on morpho") else { Issue.record("not a plan"); return }
        #expect(opened == wish)
        guard case .plan(let wrapped) = await runner(ready).run("Wrap 0.01 ETH") else { Issue.record("not a plan"); return }
        #expect(wrapped == PlanWish(verb: .wrap, app: PlanWish.wrapped, token: "ETH", amount: .exact("0.01"), words: "Wrap 0.01 ETH"))
        // The same sentence with no recipe for it is answered by Pantessa's chat, as before.
        guard case .handOff = await runner(ready, offers: []).run("lend 50 usdc on morpho") else { Issue.record("not handed off"); return }
        // And a near-miss is never a plan.
        guard case .handOff = await runner(ready).run("lend 50 usdc on morpho every week") else { Issue.record("not handed off"); return }
    }

    /// The same door a send meets.
    @Test func aWishWithNoWalletAsksToLogIn() async {
        guard case .logIn = await runner(nil).run("lend 50 usdc on morpho") else { Issue.record("not logIn"); return }
        guard case .logIn = await runner(await wallet("signedout")).run("wrap 0.01 eth") else { Issue.record("not logIn"); return }
        guard case .problem(let sentence) = await runner(await wallet("mfa")).run("wrap 0.01 eth") else { Issue.record("not a problem"); return }
        #expect(sentence == WalletStanding.secondStepSentence)
    }

    @Test func theDoorByWhereTheWalletStands() {
        if case .plan(let opened) = AskPlan.door(wish, standing: .readyToSign(address: "0x1")) { #expect(opened == wish) } else { Issue.record("not a plan") }
        if case .logIn = AskPlan.door(wish, standing: .logInToSign) {} else { Issue.record("not logIn") }
        if case .problem(let sentence) = AskPlan.door(wish, standing: .opening) { #expect(sentence == AskRunner.stillOpening) } else { Issue.record("not a problem") }
        if case .problem(let sentence) = AskPlan.door(wish, standing: .needsSecondStep(address: "0x1")) {
            #expect(sentence == WalletStanding.secondStepSentence)
        } else { Issue.record("not a problem") }
        // While something sent has not seen its outcome no plan opens (the router's own rule).
        if case .problem(let sentence) = AskPlan.door(wish, standing: .readyToSign(address: "0x1"), busy: true) {
            #expect(sentence == AskRunner.busy)
        } else { Issue.record("a plan opened over a send in flight") }
        if case .logIn = AskPlan.door(wish, standing: .logInToSign, busy: true) {} else { Issue.record("not logIn") }
        // After the log-in: the plan only for a wallet that can now sign.
        #expect(AskPlan.afterLogIn(wish, standing: .readyToSign(address: "0x1")) == wish)
        #expect(AskPlan.afterLogIn(wish, standing: .logInToSign) == nil)
        #expect(AskPlan.afterLogIn(wish, standing: .opening) == nil)
        #expect(AskPlan.afterLogIn(wish, standing: .needsSecondStep(address: "0x1")) == nil)
    }

    /// Return in the app's own bar opens straight on the plan. Nothing else does.
    @Test func onlySubmittedWordsOpenStraightOnThePlan() {
        let ready = WalletStanding.readyToSign(address: "0x1")
        #expect(AskPlan.atOnce("lend 50 usdc on morpho", runs: true, standing: ready, offers: four) == wish)
        #expect(AskPlan.atOnce("lend 50 usdc on morpho", runs: false, standing: ready, offers: four) == nil)
        #expect(AskPlan.atOnce("lend 50 usdc on morpho", runs: true, standing: nil, offers: four) == nil)
        #expect(AskPlan.atOnce("lend 50 usdc on morpho", runs: true, standing: .logInToSign, offers: four) == nil)
        #expect(AskPlan.atOnce("lend 50 usdc on morpho", runs: true, standing: .opening, offers: four) == nil)
        #expect(AskPlan.atOnce("lend 50 usdc on morpho", runs: true, standing: .needsSecondStep(address: "0x1"), offers: four) == nil)
        #expect(AskPlan.atOnce("lend 50 usdc on morpho", runs: true, standing: ready, offers: []) == nil)
        #expect(AskPlan.atOnce("lend 50 usdc on morpho", runs: true, standing: ready, busy: true, offers: four) == nil)
        #expect(AskPlan.atOnce("swap $5 of ETH to USDC", runs: true, standing: ready, offers: four) == nil)
        #expect(AskPlan.atOnce("what is morpho", runs: true, standing: ready, offers: four) == nil)
    }

    // MARK: Words from outside the app

    /// A link, the Home Screen action and an intent type their words and never run them.
    /// So a wish is never made from them without the person pressing Go: the router drops
    /// `submit`, the prompt refuses the pair by itself, and nothing opens a plan.
    @Test func wordsFromOutsideAreTypedAndNeverBecomeAWish() {
        let sentence = "lend 50 usdc on morpho"
        let router = AppRouter()
        router.openAsk(sentence, fromOutside: true, submit: true)
        #expect(router.ask?.text == sentence)
        #expect(router.ask?.fromOutside == true)
        #expect(router.ask?.submit == false)
        #expect(router.plan == nil)

        // The pair `openAsk` refuses, put on the router as it is.
        let forced = AskRequest(text: sentence, fromOutside: true, submit: true)
        #expect(!AskSubmit.runs(forced))
        let prompt = AskButton.Prompt(answering: forced, on: nil)
        #expect(prompt.text == sentence)
        #expect(prompt.fromOutside)
        #expect(!prompt.runAtOnce)
        #expect(AskPlan.atOnce(prompt.text, runs: prompt.runAtOnce, standing: .readyToSign(address: "0x1"), offers: four) == nil)

        // A link (`pantessa://ask?q=`) is words from outside.
        if let url = URL(string: "pantessa://ask?q=wrap%200.01%20eth"), let link = AskLink(url: url) {
            let linked = AppRouter()
            linked.open(link)
            #expect(linked.ask?.text == "wrap 0.01 eth")
            #expect(linked.ask?.fromOutside == true)
            #expect(linked.ask?.submit == false)
            #expect(linked.plan == nil)
        } else {
            Issue.record("the ask link did not parse")
        }

        // The same words typed in the app's own bar and sent with Return do run.
        let own = AskRequest(text: sentence, submit: true)
        #expect(AskSubmit.runs(own))
        #expect(AskPlan.atOnce(own.text, runs: AskSubmit.runs(own), standing: .readyToSign(address: "0x1"), offers: four)?.words == sentence)
    }
}

// MARK: - What the prompt offers, and the bar

@Suite struct PlanSayOfferedTests {
    private let markets = AskMarkets([Market(symbol: "BTC", name: "Bitcoin"), Market(symbol: "ETH", name: "Ethereum"),
                                      Market(symbol: "USDC", name: "USD Coin")])

    /// At most one example is a wish: from a USDC holding on Base, and only with an offer.
    @Test func oneExampleIsAWishAndOnlyWithAnOffer() throws {
        let usdc = AskExamples.list(for: .holding(symbol: "USDC", chainId: 8453), markets: markets, offers: four)
        #expect(usdc == AskExamples.List(title: "Your USDC", sentences: ["Buy $5 of ETH", "Send 5 USDC to ", "Lend 5 USDC on Morpho"]))
        // The list did not grow: lending stands where "Chart USDC" stood.
        let before = AskExamples.list(for: .holding(symbol: "USDC", chainId: 8453), markets: markets, offers: [])
        #expect(before == AskExamples.List(title: "Your USDC", sentences: ["Buy $5 of ETH", "Send 5 USDC to ", "Chart USDC"]))
        #expect(usdc.sentences.count == before.sentences.count)
        // The example reads back as the wish it names.
        let wish = try #require(PlanReader.read("Lend 5 USDC on Morpho", offers: four))
        #expect(Want(wish) == lend("5"))
        // Whoever lends USDC is named, in the phone's own words.
        let aave = [PlanOffer(verb: .supply, app: "aave", tokens: ["USDC"])]
        #expect(AskExamples.lend("USDC", offers: aave) == "Lend 5 USDC on Aave")
        #expect(AskExamples.lend("USDC", offers: [PlanOffer(verb: .withdraw, app: "morpho", tokens: ["USDC"])]) == nil)
        #expect(AskExamples.lend("ETH", offers: four) == nil)
    }

    @Test func noOtherListGainsAWish() {
        let contexts: [AskContext?] = [nil, .market(symbol: "ETH", price: nil), .market(symbol: "AAPL", price: nil),
                                       .holding(symbol: "ETH", chainId: 8453), .holding(symbol: "WETH", chainId: 8453),
                                       .holding(symbol: "USDC", chainId: 42161), .holding(symbol: "USDC", chainId: 1)]
        for context in contexts {
            let with = AskExamples.list(for: context, markets: markets, offers: four + later)
            #expect(with == AskExamples.list(for: context, markets: markets, offers: []))
            for sentence in with.sentences { #expect(PlanReader.read(sentence, offers: four + later) == nil, "\(sentence)") }
        }
    }

    /// The bar on Markets: a wish is a sentence, never a ticker lookup, and Return asks.
    @Test func theBarReadsAWishAsASentence() {
        let catalog = MarketCatalog.bundled
        for text in ["lend 50 usdc on morpho", "Lend 50 USDC on Morpho", "wrap 0.01 eth", "Wrap 0.01 ETH", "unwrap 0.02 weth",
                     "withdraw all my usdc from morpho", "deposit $50 into morpho", "supply 50 usdc to morpho", "wrap all my eth",
                     "take out 20 usdc from morpho", "pull 20 usdc from morpho", "redeem 20 usdc from morpho",
                     "wrap 0.01 eth to weth on base", "unwrap all my weth"] {
            let hits = OneBar.matches(text, in: catalog.all)
            #expect(OneBar.intent(text, hits: hits) == .ask, "\(text)")
            let reading = OneBar.reading(text, bundled: hits, looked: OneBar.looked(text, catalog: catalog, state: .idle, subject: nil))
            #expect(reading.leading == .ask(text), "\(text)")
            #expect(reading.askLeads, "\(text)")
            // Nothing typed here is sent to the site as a symbol to look up.
            #expect(OneBar.lookup(text, catalog: catalog) == nil, "\(text)")
            // And what Return sends to the prompt is read there as a wish.
            if case .wish = AskReader.read(text, offers: four) {} else { Issue.record("\(text) is not a wish") }
        }
        // The verbs alone, on the way to a sentence, are never looked up as tickers.
        for word in ["lend", "wrap", "unwrap", "withdraw", "deposit"] {
            #expect(OneBar.lookup(word, catalog: catalog) == nil, "\(word)")
        }
    }
}
