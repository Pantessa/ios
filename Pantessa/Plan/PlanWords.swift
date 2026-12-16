import Foundation

// Squad ios-plan (2026-12-15), foundation. FROZEN: only the coordinator edits this file.
//
// The phone's own sentence for a wish. A row the phone composes (lane moves) is written
// with this; the phone's reader (lane say, `PlanReader`) must read back every sentence
// written here as the same wish. The two are pinned against each other in the tests.

enum PlanWords {
    /// "Morpho", "WETH"
    static func appName(_ app: String) -> String {
        if app == PlanWish.wrapped { return "WETH" }
        return AppCatalog.app(app)?.name ?? app.capitalized
    }

    /// "50", or "all my"
    private static func amount(_ amount: PlanWish.Amount) -> String {
        switch amount {
        case .exact(let digits): return digits
        case .all: return "all my"
        }
    }

    /// "Lend 50 USDC on Morpho" · "Withdraw all my USDC from Morpho" · "Wrap 0.01 ETH" ·
    /// "Unwrap all my WETH"
    /// "Pay 0.0001 ETH for 1 year of nate.base.eth": `thing` is what a register buys, the
    /// reading's own `arrives.line`. Empty without it, and no door signs an empty line.
    static func sentence(_ verb: PlanWish.Verb, app: String, token: String, amount: PlanWish.Amount, for thing: String? = nil) -> String {
        let much = "\(self.amount(amount)) \(token.uppercased())"
        switch verb {
        case .register: return thing.map { "Pay \(much) for \($0)" } ?? ""
        case .supply: return "Lend \(much) on \(appName(app))"
        case .withdraw: return "Withdraw \(much) from \(appName(app))"
        case .wrap: return "Wrap \(much)"
        case .unwrap: return "Unwrap \(much)"
        }
    }

    /// A wish the phone composed itself, with its sentence as the words.
    static func wish(_ verb: PlanWish.Verb, app: String, token: String, amount: PlanWish.Amount, market: String? = nil) -> PlanWish {
        PlanWish(verb: verb, app: app, token: token.uppercased(), amount: amount, market: market,
                 words: sentence(verb, app: app, token: token, amount: amount))
    }
}
