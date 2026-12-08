#if DEBUG
// Ask, squad ios-act (2026-12-01). Debug builds only, like the prompt it serves.
import Foundation

// The line under the prompt's field: the sentence read back, and what Go will do with
// it, BEFORE Go is pressed. It is the reader's own answer put into words, so the line
// and the outcome can never disagree: both come from `AskReader.read`.
//
// Pure, no network. Every character of an amount is the person's own (nothing is
// rounded or priced here); an address is shown by its first six and last four
// characters, as the send review's headline shows it, and in full on that review.

struct AskReading: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        /// The app does it: a review sheet, or a screen.
        case app
        /// pantessa.com reads it.
        case site
        /// Understood, but something has to change before it can run.
        case problem
    }

    let kind: Kind
    /// The sentence read back, or the problem.
    let line: String
    /// Where it happens and what stands between Go and a signature. Nil for a problem.
    let detail: String?

    static let reviewDetail = "In the app. You review it before anything is signed."
    static let placeDetail = "In the app."
    /// The same sentence before Go and after it. Go does not open the site: it shows
    /// the button that does (security M4: nothing leaves the app without that tap).
    static let siteLine = "This one runs on pantessa.com."
    static let siteDetail = "Not in the app. Go shows the link, with your words typed in."

    /// What Go would do with these words right now. Nil when nothing is typed.
    static func of(_ text: String, markets: AskMarkets = .bundled) -> AskReading? {
        of(AskReader.read(text, markets: markets))
    }

    static func of(_ command: AskCommand) -> AskReading? {
        switch command {
        case .empty:
            return nil
        case .handOff:
            return AskReading(kind: .site, line: siteLine, detail: siteDetail)
        case .problem(let sentence):
            return AskReading(kind: .problem, line: sentence, detail: nil)
        case .trade(let trade):
            return AskReading(kind: .app, line: line(trade), detail: reviewDetail)
        case .send(let send):
            return AskReading(kind: .app, line: line(send), detail: reviewDetail)
        case .go(let place):
            return AskReading(kind: .app, line: line(place), detail: placeDetail)
        }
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
#endif
