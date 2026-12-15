import Foundation

// The line above the prompt's field: the sentence read back, and what Go will do with
// it, BEFORE Go is pressed. It is the reader's own answer put into words, so the line
// and the outcome can never disagree: both come from `AskReader.read`.
//
// Pure, no network. Every character of an amount is the person's own (nothing is
// rounded or priced here); an address is shown by its first six and last four
// characters, as the send review's headline shows it, and in full on that review.
//
// Squad ios-seamless (2026-12-08): a sentence the phone does not run itself is no longer
// handed to the browser. Pantessa's chat answers it in the app (`TalkScreen`), so the
// line says so, and says the one thing that changed for the person: Go now sends those
// words to Pantessa. The second line is kept only where it carries something the first
// cannot: the review before a signature, and what leaves the phone.

struct AskReading: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        /// The app does it: a review sheet, or a screen.
        case app
        /// Pantessa's chat answers it, in the app. The phone itself does not run it.
        case talk
        /// Understood, but something has to change before it can run.
        case problem
    }

    let kind: Kind
    /// The sentence read back, or the problem.
    let line: String
    /// What stands between Go and a signature, or what Go sends. Nil for a screen of the
    /// app (the line says it all) and for a problem.
    let detail: String?

    static let reviewDetail = "You review it before anything is signed."
    /// A sentence the phone does not run itself. Go sends the words to Pantessa's chat and
    /// the answer is shown in the app; the phone signs nothing an answer asks for.
    static let talkLine = "Pantessa answers this here."
    static let talkDetail = "Go sends your words to Pantessa. Nothing is signed."
    /// With a wallet connected the chat is told whose question it is, so the line says so
    /// (security L8, squad ios-seamless): the sentence must not promise less than is sent.
    static let talkDetailConnected = "Go sends your words and your wallet address to Pantessa. Nothing is signed."

    /// The second line as this person should read it: `connected` when a wallet's address
    /// goes with a question.
    func detail(connected: Bool) -> String? {
        kind == .talk && connected ? Self.talkDetailConnected : detail
    }

    /// What Go would do with these words right now. Nil when nothing is typed.
    static func of(_ text: String, markets: AskMarkets = .bundled, offers: [PlanOffer] = PlanSay.offers) -> AskReading? {
        of(AskReader.read(text, markets: markets, offers: offers))
    }

    static func of(_ command: AskCommand) -> AskReading? {
        switch command {
        case .empty:
            return nil
        case .handOff:
            return AskReading(kind: .talk, line: talkLine, detail: talkDetail)
        case .problem(let sentence):
            return AskReading(kind: .problem, line: sentence, detail: nil)
        case .trade(let trade):
            return AskReading(kind: .app, line: line(trade), detail: reviewDetail)
        case .send(let send):
            return AskReading(kind: .app, line: line(send), detail: reviewDetail)
        case .go(let place):
            return AskReading(kind: .app, line: line(place), detail: nil)
        case .wish(let wish):
            // Squad ios-plan: the phone does it, as it does a swap. The same two lines.
            return AskReading(kind: .app, line: line(wish), detail: reviewDetail)
        }
    }

    /// "Lend 50 USDC on Morpho on Base." · "Wrap 0.01 ETH on Base." The phone's own
    /// sentence for the wish (`PlanWords`, the one the card shows), and where: a plan is
    /// on Base whatever was typed, so the line says so before Go, as a swap's does.
    static func line(_ wish: PlanWish) -> String {
        "\(PlanWords.sentence(wish.verb, app: wish.app, token: wish.token, amount: wish.amount)) on Base."
    }

    static func line(_ trade: AskTrade) -> String {
        let spend = PinnedBase.label(trade.spend), receive = PinnedBase.label(trade.receive)
        let spendsDollars = PinnedBase.dollarTokens.contains(trade.spend)
        switch trade.amount {
        case let amount where spendsDollars:
            // A dollar of a dollar token is one of it: "buy $5 of ETH" spends exactly 5 USDC.
            return PinnedBase.dollarTokens.contains(trade.receive)
                ? "Sell \(amount.digits) \(spend) for \(receive) on Base."
                : "Buy \(receive) with \(amount.digits) \(spend) on Base."
        case .usd(let dollars):
            return "Sell $\(dollars) of \(spend) for \(receive) on Base."
        case .token(let units):
            // The trade sheet opens on exactly that much ETH (`TradeModel.sellExactly`) when
            // the amount has no more places than the sheet takes. A longer one is priced in
            // dollars to the cent first, so the review may show a hair less: "about".
            let places = units.split(separator: ".", omittingEmptySubsequences: false).dropFirst().first?.count ?? 0
            return places <= TradeModel.ethPlaces
                ? "Sell \(units) \(spend) for \(receive) on Base."
                : "Sell about \(units) \(spend) for \(receive) on Base."
        }
    }

    static func line(_ send: AskSend) -> String {
        switch send.amount {
        case .token(let units): return "Send \(units) \(send.symbol) to \(short(send.to)) on Base."
        case .usd(let dollars): return "Send $\(dollars) of \(send.symbol) to \(short(send.to)) on Base."
        }
    }

    static func line(_ place: AskPlace) -> String {
        switch place {
        case .chart(let symbol): return "Opens the \(symbol) chart."
        case .receive: return "Opens Receive: your address and its code."
        case .wallet: return "Opens your wallet."
        case .activity: return "Opens your wallet\u{2019}s activity."
        }
    }

    /// "0x5aAe…eAed": the first six and the last four, capitals kept.
    static func short(_ address: String) -> String {
        guard address.count > 12 else { return address }
        return "\(address.prefix(6))\u{2026}\(address.suffix(4))"
    }
}
