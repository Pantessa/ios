import Foundation
import Testing
@testable import Pantessa

// Ask, squad ios-act (2026-12-01): sentences that only go somewhere, the line that says
// what Go will do, the examples that fit a screen, the recent sentences, and the words a
// router request types in. All pure: no network, no wallet, nothing signed.

private let friend = "0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed"

/// A small list, so the tests do not move when markets.json does.
private let markets = AskMarkets([
    Market(symbol: "BTC", name: "Bitcoin"), Market(symbol: "ETH", name: "Ethereum"),
    Market(symbol: "SOL", name: "Solana"), Market(symbol: "AAPL", name: "Apple"),
    Market(symbol: "META", name: "Meta Platforms"), Market(symbol: "NOW", name: "ServiceNow"),
    Market(symbol: "ON", name: "ON Semiconductor"), Market(symbol: "ABCL", name: "AbCellera Biologics Inc."),
    Market(symbol: "TWIN", name: "Gemini"), Market(symbol: "GEMI", name: "Gemini"),
])

private func read(_ text: String) -> AskCommand { AskReader.read(text, markets: markets) }
private func chart(_ symbol: String) -> AskCommand { .go(.chart(symbol)) }

@Suite struct AskGoTests {
    /// The brief's own four, and the ways people say the same thing.
    @Test func aMarketsChart() {
        for text in ["chart BTC", "BTC", "btc", "$BTC", "Chart of BTC", "chart for btc", "BTC chart", "the BTC chart",
                     "show me BTC", "show BTC", "open BTC", "see btc", "view btc", "go to BTC", "take me to btc",
                     "look at BTC", "pull up btc", "check btc", "show me the BTC chart", "open the chart of btc",
                     "Show me BTC.", "please show me BTC", "can you show me the btc chart please",
                     "I want to see the BTC chart", "bitcoin", "Bitcoin chart", "show me bitcoin"] {
            #expect(read(text) == chart("BTC"), "\(text)")
        }
        #expect(read("ETH") == chart("ETH"))
        #expect(read("show me AAPL") == chart("AAPL"))
        #expect(read("apple") == chart("AAPL"))
        #expect(read("meta platforms") == chart("META"))
        #expect(read("show me Meta Platforms") == chart("META"))
        // A name's own full stop is not needed.
        #expect(read("abcellera biologics inc") == chart("ABCL"))
    }

    @Test func thePriceIsOnTheChart() {
        for text in ["price of SOL", "price SOL", "SOL price", "price for sol", "the SOL price", "show me the price of SOL",
                     "what is the price of SOL?", "What's the price of sol", "whats the sol price", "what is sol price",
                     "solana price", "price of solana"] {
            #expect(read(text) == chart("SOL"), "\(text)")
        }
    }

    @Test func theWalletsPlaces() {
        for text in ["receive", "Receive", "deposit", "my address", "address", "wallet address", "my wallet address",
                     "deposit address", "receive address", "qr code", "show me my address", "show my qr code",
                     "what is my address", "what's my address?", "where is my address", "open receive", "go to receive",
                     "I want to deposit", "can you show me my address please"] {
            #expect(read(text) == .go(.receive), "\(text)")
        }
        for text in ["wallet", "my wallet", "balance", "my balance", "balances", "holdings", "portfolio", "wallet balance",
                     "show me my balance", "what is my balance?", "what are my balances", "what's my balance",
                     "open wallet", "go to my wallet", "open the wallet", "check my balance"] {
            #expect(read(text) == .go(.wallet), "\(text)")
        }
        for text in ["activity", "my activity", "history", "transactions", "recent activity", "wallet activity",
                     "transaction history", "show me my activity", "show my transactions", "open activity"] {
            #expect(read(text) == .go(.activity), "\(text)")
        }
    }

    /// A ticker that is also a word of the reader's own is a ticker when it stands alone,
    /// and stays a word inside a trade.
    @Test func tickersThatAreAlsoWords() {
        #expect(read("NOW") == chart("NOW"))
        #expect(read("now") == chart("NOW"))
        #expect(read("show me NOW") == chart("NOW"))
        #expect(read("ON") == chart("ON"))
        #expect(read("sell $5 of ETH now") == .trade(AskTrade(spend: "ETH", amount: .usd("5"))))
        #expect(read("swap $5 of ETH to USDC on base") == .trade(AskTrade(spend: "ETH", amount: .usd("5"))))
    }

    /// The reader's rule holds for going somewhere too: one word it does not understand,
    /// or a market the list does not have, and the sentence is handed to pantessa.com.
    @Test func neverSomethingNearby() {
        for text in [
            // not in the app's list
            "DOGE", "chart DOGE", "show me DOGE", "price of DOGE", "USDC", "dogecoin", "show me the doge chart",
            // a name two markets share is nobody's
            "gemini", "show me gemini",
            // a holding, a question, an opinion: not a request for a chart
            "my ETH", "show me my ETH", "the ETH", "what is ETH", "what is the ETH chart", "why is ETH down",
            "I like AAPL", "can you AAPL", "ETH please", "is ETH a good buy", "should I buy ETH",
            // more than a place
            "chart BTC and ETH", "chart BTC 4h", "BTC ETH", "show me BTC on arbitrum", "chart", "price", "show me",
            "price of", "chart of the", "compare BTC and ETH", "BTC chart last week", "alert me when BTC hits 100000",
            "receive ETH", "deposit 5 USDC", "deposit 5 USDC to Aave", "receive from \(friend)", "my address on solana",
            "what is receive", "what is my wallet", "where is my activity", "balance of \(friend)", "wallet \(friend)",
            "my balance on arbitrum", "history of ETH", "send", "show me how to deposit", "withdraw", "export my wallet",
            "show me my private key", "seed phrase",
        ] {
            #expect(read(text) == .handOff, "\(text)")
        }
    }

    /// A sentence that goes somewhere is never read as a trade, and a trade is never read
    /// as going somewhere: the two grammars do not meet.
    @Test func goingSomewhereTradesNothing() {
        for text in ["buy BTC", "sell ETH", "swap ETH", "send ETH", "buy $5 of BTC", "pay", "trade"] {
            if case .go = read(text) { Issue.record("\(text) went somewhere") }
        }
        for text in ["ETH", "show me ETH", "ETH price", "wallet", "receive", "activity"] {
            guard case .go = read(text) else { Issue.record("\(text) did not go"); continue }
        }
    }

    /// The app's own list: the four markets the brief names are in it.
    @Test func theBundledList() {
        #expect(AskReader.read("chart BTC") == chart("BTC"))
        #expect(AskReader.read("ETH") == chart("ETH"))
        #expect(AskReader.read("price of SOL") == chart("SOL"))
        #expect(AskReader.read("show me AAPL") == chart("AAPL"))
        #expect(AskReader.read("show me ZZZZQ") == .handOff)
        #expect(AskMarkets.bundled.symbols.count == MarketCatalog.bundled.all.count)
    }

    @MainActor @Test func theRunnerOnlyNamesThePlace() async {
        var runner = AskRunner(wallet: nil)
        runner.price = { _ in nil }
        runner.sleep = { _ in }
        guard case .go(.chart("ETH")) = await runner.run("show me ETH") else { Issue.record("not a chart"); return }
        guard case .go(.receive) = await runner.run("my address") else { Issue.record("not receive"); return }
    }
}

@Suite struct AskReadingTests {
    private func reading(_ text: String) -> AskReading? { AskReading.of(text, markets: markets) }

    @Test func aTradeIsReadBackInFull() {
        #expect(reading("swap $1.32 worth of ETH to USDC on base")
                == AskReading(kind: .app, line: "Sell $1.32 of ETH for USDC on Base.", detail: AskReading.reviewDetail))
        #expect(reading("buy $5 of ETH")?.line == "Buy ETH with 5 USDC on Base.")
        #expect(reading("swap 5.25 usdc to eth")?.line == "Buy ETH with 5.25 USDC on Base.")
        // An ETH amount is priced before the sheet opens, so the line does not call it exact.
        #expect(reading("sell 0.001 ETH")?.line == "Sell 0.001 ETH for USDC on Base.")
        // More places than the trade sheet takes: priced in dollars first, so "about".
        #expect(reading("sell 0.0000001 ETH")?.line == "Sell about 0.0000001 ETH for USDC on Base.")
        // The digits are the person's own: nothing is rounded in the line.
        #expect(reading("sell $1.3200 of eth")?.line == "Sell $1.3200 of ETH for USDC on Base.")
    }

    @Test func aSendNamesTheAddressByItsEnds() {
        #expect(reading("send 5 USDC to \(friend)")
                == AskReading(kind: .app, line: "Send 5 USDC to 0x5aAe\u{2026}eAed on Base.", detail: AskReading.reviewDetail))
        #expect(reading("send $5 of USDC to \(friend)")?.line == "Send 5 USDC to 0x5aAe\u{2026}eAed on Base.")
        #expect(reading("pay $2 of ETH to \(friend)")?.line == "Send $2 of ETH to 0x5aAe\u{2026}eAed on Base.")
        #expect(AskReading.short(friend) == "0x5aAe\u{2026}eAed")
        #expect(AskReading.short("0x1234") == "0x1234")
    }

    @Test func aPlaceSaysWhichScreen() {
        #expect(reading("show me BTC") == AskReading(kind: .app, line: "Opens the BTC chart.", detail: nil))
        #expect(reading("bitcoin")?.line == "Opens the BTC chart.")
        #expect(reading("my address")?.line == "Opens Receive: your address and its code.")
        #expect(reading("balance")?.line == "Opens your wallet.")
        #expect(reading("history")?.line == "Opens your wallet\u{2019}s activity.")
    }

    @Test func theSiteAndTheProblems() {
        // Squad ios-seamless: what the phone does not run is answered in the app, and the
        // line says the words leave the phone on Go.
        #expect(reading("Buy $10 of AAPL") == AskReading(kind: .talk, line: "Pantessa answers this here.",
                                                         detail: "Go sends your words to Pantessa. Nothing is signed."))
        #expect(reading("swap") == AskReading(kind: .talk, line: AskReading.talkLine, detail: AskReading.talkDetail))
        #expect(reading("send 5 usdc") == AskReading(kind: .problem, line: AskCommand.needsRecipient, detail: nil))
        #expect(reading("buy 0.001 ETH")?.line == AskCommand.sayHowMuchToSpend)
        #expect(reading("send 5 usdc to 0x1234")?.kind == .problem)
        #expect(reading("") == nil)
        #expect(reading("   ") == nil)
    }

    /// The line and the outcome come from one reading, so they cannot disagree: for every
    /// kind of sentence, what the line says is what the runner then does.
    @MainActor @Test func theLineIsWhatGoDoes() async {
        var runner = AskRunner(wallet: nil)
        runner.price = { _ in nil }
        runner.sleep = { _ in }
        for text in ["Buy $10 of AAPL", "show me ETH", "my address", "buy 0.001 ETH", "send 5 usdc", "hello", "DOGE"] {
            let kind = AskReading.of(text)?.kind
            switch await runner.run(text) {
            case .handOff: #expect(kind == .talk, "\(text)")
            case .go: #expect(kind == .app, "\(text)")
            case .problem: #expect(kind == .problem, "\(text)")
            default: Issue.record("\(text): not expected here")
            }
        }
    }
}

@Suite struct AskExamplesTests {
    @Test func noContextIsThePlainList() {
        let list = AskExamples.list(for: nil, markets: markets)
        #expect(list.title == "Try")
        #expect(list.sentences == ["Swap $5 of ETH to USDC", "Send 5 USDC to ", "Show me BTC", "Buy $10 of AAPL"])
    }

    /// On ETH the examples run in the app; on any other market they are handed off.
    @Test func onAChartTheyAreAboutThatMarket() {
        let eth = AskExamples.list(for: .market(symbol: "ETH", price: 1709.9), markets: markets)
        #expect(eth == AskExamples.List(title: "ETH", sentences: ["Buy $5 of ETH", "Sell $5 of ETH"]))
        for sentence in eth.sentences {
            guard case .trade = AskReader.read(sentence, markets: markets) else { Issue.record("\(sentence) is not a trade"); continue }
        }
        let aapl = AskExamples.list(for: .market(symbol: "aapl", price: nil), markets: markets)
        #expect(aapl == AskExamples.List(title: "AAPL", sentences: ["Buy $10 of AAPL", "Sell $10 of AAPL"]))
        for sentence in aapl.sentences { #expect(AskReader.read(sentence, markets: markets) == .handOff, "\(sentence)") }
    }

    @Test func fromAHoldingTheyAreAboutThatHolding() {
        let eth = AskExamples.list(for: .holding(symbol: "ETH", chainId: 8453), markets: markets)
        #expect(eth == AskExamples.List(title: "Your ETH", sentences: ["Sell $5 of ETH", "Send 0.001 ETH to ", "Chart ETH"]))
        // Re-pinned by squad ios-plan, lane say: the list now depends on what the phone's
        // recipes offer. With none it is what it was; with one that lends USDC it gains
        // that one sentence (see `PlanSayOfferedTests`).
        let usdc = AskExamples.list(for: .holding(symbol: "USDC", chainId: 8453), markets: markets, offers: [])
        #expect(usdc == AskExamples.List(title: "Your USDC", sentences: ["Buy $5 of ETH", "Send 5 USDC to "]))
        let lending = AskExamples.list(for: .holding(symbol: "USDC", chainId: 8453), markets: markets,
                                       offers: [PlanOffer(verb: .supply, app: "morpho", tokens: ["USDC"])])
        #expect(lending == AskExamples.List(title: "Your USDC", sentences: ["Buy $5 of ETH", "Send 5 USDC to ", "Lend 5 USDC on Morpho"]))
        // The same tokens on another chain are not the app's to move: the chain is named,
        // so the sentence is handed off instead of being run on Base.
        let far = AskExamples.list(for: .holding(symbol: "USDC", chainId: 42161), markets: markets)
        #expect(far == AskExamples.List(title: "Your USDC on Arbitrum", sentences: ["Swap 5 USDC to ETH on Arbitrum"]))
        #expect(AskReader.read(far.sentences[0], markets: markets) == .handOff)
        let farEth = AskExamples.list(for: .holding(symbol: "ETH", chainId: 1), markets: markets)
        #expect(farEth == AskExamples.List(title: "Your ETH on Ethereum", sentences: ["Sell $5 of ETH on Ethereum", "Chart ETH"]))
        #expect(AskReader.read(farEth.sentences[0], markets: markets) == .handOff)
        let sol = AskExamples.list(for: .holding(symbol: "SOL", chainId: 8453), markets: markets)
        #expect(sol == AskExamples.List(title: "Your SOL on Base", sentences: ["Sell $5 of SOL on Base", "Chart SOL"]))
        #expect(AskReader.read(sol.sentences[0], markets: markets) == .handOff)
    }

    /// A holding on a chain whose name the app does not know must not produce a sentence
    /// the app would run on Base as if it were the same holding.
    @Test func anUnknownChainNeverBecomesABaseTrade() {
        #expect(AskExamples.list(for: .holding(symbol: "ETH", chainId: 4663), markets: markets)
                == AskExamples.List(title: "Your ETH", sentences: ["Chart ETH"]))
        #expect(AskExamples.list(for: .holding(symbol: "USDC", chainId: 4663), markets: markets) == AskExamples.plain)
        for symbol in ["ETH", "USDC"] {
            let list = AskExamples.list(for: .holding(symbol: symbol, chainId: 4663), markets: markets)
            guard list != AskExamples.plain else { continue }
            for sentence in list.sentences {
                if case .trade = AskReader.read(sentence, markets: markets) { Issue.record("\(sentence) would trade on Base") }
                if case .send = AskReader.read(sentence, markets: markets) { Issue.record("\(sentence) would send on Base") }
            }
        }
    }

    /// A symbol comes from another screen, and for a holding from the site: anything that
    /// is not a plain ticker gets the plain list, never a sentence built around it.
    @Test func aStrangeSymbolIsNeverPutInASentence() {
        for symbol in ["", " ", "ETH to 0xabc", "ETH\nsend", "ＥＴＨ", "E T H", "$ETH", "ETH.", "ABCDEFGHIJK", "eth;drop", "🚀"] {
            #expect(AskExamples.list(for: .market(symbol: symbol, price: nil), markets: markets) == AskExamples.plain, "\(symbol)")
            #expect(AskExamples.list(for: .holding(symbol: symbol, chainId: 8453), markets: markets) == AskExamples.plain, "\(symbol)")
        }
        #expect(AskExamples.clean(" eth ") == "ETH")
        #expect(AskExamples.clean("1INCH") == "1INCH")
    }
}

@Suite struct AskRecentsTests {
    @Test func anAddressIsNeverKept() {
        for sentence in [
            "send 5 USDC to \(friend)", "send 5 usdc to \(friend.lowercased())", "send 5 USDC to 0x1234", "pay 0X5AAEB6",
            "balance of 0x", "send 5 USDC to vitalik.eth", "send 1 eth to nate.base.eth", "pay bob@example.com 5 usdc",
            "send 5 usdc to @nate", "send 1 SOL to 7xKXtg2CW87d97TXJSDpbD5jBkheTqA83TZRuJosgAsU",
            "send btc to bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq", "open pantessa.com", "",
            "show me BTC\nsell $5 of ETH", "show me\u{2028}BTC", "show me\u{0007}BTC",
            "   ", String(repeating: "a", count: 300),
        ] {
            #expect(!AskRecents.keepable(sentence), "\(sentence)")
            #expect(AskRecents.adding(sentence, to: ["Show me BTC"]) == ["Show me BTC"], "\(sentence)")
        }
        for sentence in ["swap $1.32 worth of ETH to USDC on base", "Buy $10 of AAPL", "show me BTC", "sell 0.001eth",
                         "sell .5 eth for usdc", "what is the price of SOL?", "Show me BTC.", "my address"] {
            #expect(AskRecents.keepable(sentence), "\(sentence)")
        }
    }

    @Test func theNewestIsFirstAndTheListIsShort() {
        var list: [String] = []
        for sentence in ["one", "two", "three", "four", "five"] { list = AskRecents.adding(sentence, to: list) }
        #expect(list == ["five", "four", "three", "two"])
        // The same words again move up; they are not kept twice.
        #expect(AskRecents.adding("  THREE ", to: list) == ["THREE", "five", "four", "two"])
        #expect(AskRecents.limit == 4)
    }

    /// What was stored is cleaned again on the way in: an address written into the phone's
    /// storage by an older build, or by hand, is not shown.
    @Test func storageIsNotTrusted() {
        #expect(AskRecents.cleaned(["show me BTC", "send 5 USDC to \(friend)", "Show me btc", " ", "a", "b", "c", "d"])
                == ["show me BTC", "a", "b", "c"])
    }

    /// Security M4: words the app did not understand are kept only after the person
    /// tapped through to pantessa.com, and only if they are short like a command.
    @Test func handedOffWordsMeetAStricterRule() {
        let phrase = "abandon ability able about above absent absorb abstract absurd abuse access accident"
        #expect(phrase.split(separator: " ").count == 12)
        for sentence in [phrase, phrase + " " + phrase, "hunter2", "Tr0ub4dor&3", "correcthorsebatterystaple", "DOGE",
                         "send 5 USDC to \(friend)", "send 5 usdc to vitalik.eth", String(repeating: "word ", count: 80),
                         "Buy $10 of AAPL\nand more", ""] {
            #expect(!AskRecents.keepableHandOff(sentence), "\(sentence)")
            #expect(AskRecents.adding(sentence, to: ["Show me BTC"], handedOff: true) == ["Show me BTC"], "\(sentence)")
        }
        for sentence in ["Buy $10 of AAPL", "swap $5 of ETH to USDC on arbitrum", "long ETH 2x with $20",
                         "sell $5 of ETH when it hits $4000 and tell me"] {
            #expect(AskRecents.keepableHandOff(sentence), "\(sentence)")
        }
        // Over the prompt's own length: never kept, by either rule.
        let long = "buy " + String(repeating: "9", count: AskReader.maxLength)
        #expect(!AskRecents.keepable(long) && !AskRecents.keepableHandOff(long))
    }

    @MainActor @Test func theStoreKeepsThemOnThePhoneOnly() throws {
        let name = "ask.recents.test.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = AskRecentsStore(defaults: defaults)
        #expect(store.list.isEmpty)
        store.remember("show me BTC")
        store.remember("send 5 USDC to \(friend)")
        store.remember("Buy $10 of AAPL")
        #expect(store.list == ["Buy $10 of AAPL", "show me BTC"])
        #expect(defaults.stringArray(forKey: AskRecents.key) == ["Buy $10 of AAPL", "show me BTC"])
        // A new launch reads the same list back.
        #expect(AskRecentsStore(defaults: defaults).list == ["Buy $10 of AAPL", "show me BTC"])
        // Handed off: the stricter rule. A recovery phrase and a lone word are not kept.
        store.remember("abandon ability able about above absent absorb abstract absurd abuse access accident", handedOff: true)
        store.remember("hunter2", handedOff: true)
        #expect(store.list == ["Buy $10 of AAPL", "show me BTC"])
        store.remember("long ETH 2x with $20", handedOff: true)
        #expect(store.list.first == "long ETH 2x with $20")
        store.clear()
        #expect(store.list.isEmpty)
        #expect(defaults.object(forKey: AskRecents.key) == nil)
        // In memory only (the debug seed): nothing is written.
        let seeded = AskRecentsStore(defaults: nil, seed: ["chart ETH", "send 1 eth to \(friend)"])
        #expect(seeded.list == ["chart ETH"])
    }
}

@Suite struct AskSeedTests {
    /// Return is what runs a sentence, so words typed in by the router or a link can never
    /// carry one: every line break and control character becomes a space.
    @Test func typedInWordsCannotPressReturn() {
        #expect(AskSeed.clean("sell $5 of ETH\n") == "sell $5 of ETH")
        #expect(AskSeed.clean("sell $5\r\nof ETH") == "sell $5  of ETH")
        #expect(AskSeed.clean("a\u{2028}b\u{2029}c\u{0085}d\u{000B}e\u{000C}f\u{0000}g") == "a b c d e f g")
        #expect(!AskSeed.clean("x\n\n\n").contains("\n"))
        #expect(AskSeed.clean("  show me BTC  ") == "show me BTC")
        #expect(AskSeed.clean("") == "")
        // Too long is refused whole, never cut: half a sentence can mean something else.
        #expect(AskSeed.clean(String(repeating: "a", count: AskReader.maxLength)).count == AskReader.maxLength)
        #expect(AskSeed.clean(String(repeating: "a", count: AskReader.maxLength + 1)) == "")
        #expect(AskSeed.clean("send 5 USDC to \(friend) " + String(repeating: "x", count: 300)) == "")
    }

    /// Security M4: Return typed at the end of the words runs them. A line break that
    /// arrives any other way (a paste) becomes a space and the words wait for Go.
    @Test func onlyReturnAtTheEndRuns() {
        #expect(AskField.change(from: "show me bt", to: "show me btc") == .typed)
        #expect(AskField.change(from: "show me btc", to: "show me btc\n") == .run("show me btc"))
        // A paste of several lines, into an empty field or after typed words.
        #expect(AskField.change(from: "", to: "show me btc\nand more") == .flattened("show me btc and more"))
        #expect(AskField.change(from: "", to: "abandon ability able\nabout above absent\n") == .flattened("abandon ability able about above absent "))
        #expect(AskField.change(from: "send ", to: "send 50 usdc to \(friend)\n") == .flattened("send 50 usdc to \(friend) "))
        // A paste of ONE line that ends in a line break: the whole sentence arrived at once.
        #expect(AskField.change(from: "", to: "send 50 usdc to \(friend)\n") == .flattened("send 50 usdc to \(friend) "))
        #expect(AskField.change(from: "", to: "Buy $10 of AAPL\n") == .flattened("Buy $10 of AAPL "))
        // Return in the middle, a Windows line break, the Unicode ones: never a run.
        #expect(AskField.change(from: "show me btc", to: "show\n me btc") == .flattened("show  me btc"))
        #expect(AskField.change(from: "show me btc", to: "show me btc\r\n") == .flattened("show me btc  "))
        #expect(AskField.change(from: "", to: "a\u{2028}b") == .flattened("a b"))
        #expect(AskField.change(from: "a", to: "a\n\n") == .flattened("a  "))
        // Return with nothing typed runs nothing.
        #expect(AskField.change(from: "", to: "\n") == .flattened(" "))
        #expect(AskField.change(from: "  ", to: "  \n") == .flattened("   "))
        for change in [AskField.change(from: "", to: "x\ny"), AskField.change(from: "x", to: "x\ny\n")] {
            if case .run = change { Issue.record("a paste ran") }
        }
    }

    @Test func theDebugContextArgument() {
        #expect(AskDebug.context("market:AAPL") == .market(symbol: "AAPL", price: nil))
        #expect(AskDebug.context("holding:USDC:42161") == .holding(symbol: "USDC", chainId: 42161))
        #expect(AskDebug.context("holding:USDC") == nil)
        #expect(AskDebug.context("nonsense") == nil)
    }
}

// MARK: - Coordinator (squad ios-act): words from outside the app, and security N2

@MainActor @Suite struct AskOutsideTests {
    /// A request the router was given from a link is marked as such; one from a tap is not.
    @Test func theRouterSaysWhereTheWordsCameFrom() {
        let router = AppRouter()
        router.openAsk("buy $5 of ETH")
        #expect(router.ask?.fromOutside == false)
        let request = AskRequest(text: "send 5 USDC to 0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed", context: nil, fromOutside: true)
        #expect(request.fromOutside)
        #expect(AskRequest(text: "x", context: nil).fromOutside == false)
    }

    @Test func theSentenceIsPlain() {
        #expect(AskSheet.outsideSentence == "These words came from a link. Read them before you press Go.")
    }
}
