import Foundation

// The asset page's trade, slice 1. What the wallet holds that this wish can draw on, from
// the app's one read of the wallet (`WalletStore`, the site's `GET /api/wallet`: every
// chain the site covers). Pure, so the tests pin it.
//
// A buy is paid from something else the wallet holds; a sell draws on the market itself.
// This says what IS THERE and whether it is enough. It does not pick the route: the site
// does that, and the page shows the site's words beside these rows.

struct IntentFunds: Equatable, Sendable {
    /// One holding the wish can draw on: a token on a chain.
    struct Line: Equatable, Identifiable, Sendable {
        /// `WalletHoldingRow.id`.
        let id: String
        let symbol: String
        let chain: String
        let chainId: Int
        /// The amount as the Wallet tab prints it, rounded down.
        let amount: String
        let valueUsd: Double
        /// This holding alone is worth at least what was asked for.
        let covers: Bool

        /// "USDC on Base"
        var name: String { "\(symbol) on \(chain)" }
    }

    /// Where the holdings stand against the wish.
    enum Verdict: Equatable, Sendable {
        /// At least one holding covers it by itself.
        case enough
        /// No single holding does, but together they do: the site may need a step first.
        case together
        /// Everything that fits is worth less than what was asked for.
        case short(have: Double, need: Double)
        /// Nothing in the wallet fits (a sell of a market the wallet does not hold; a buy
        /// from an empty wallet).
        case nothing
    }

    let lines: [Line]
    /// How many more holdings fit than are listed.
    let more: Int
    let verdict: Verdict

    /// The most rows the page lists. The rest are one count.
    static let shown = 4

    /// What a sell of `wish.symbol` draws on, or what could pay for a buy of it.
    ///
    /// A token's ticker is not proof of what it is, so a SELL only counts a holding whose
    /// value agrees with the chart's own price (`ChartHolding`'s rule and its numbers).
    /// A BUY counts every priced holding but the market itself, richest first.
    static func of(_ rows: [WalletHoldingRow], wish: IntentWish, price: Double?) -> IntentFunds {
        let need = wish.dollars
        let fitting: [(row: WalletHoldingRow, value: Double)]
        switch wish.side {
        case .sell:
            // Slice 2: a market held under a wrapped form counts (cbBTC and WBTC for BTC).
            let forms = IntentChain.forms(wish.symbol)
            fitting = rows.compactMap { row in
                guard forms.contains(row.symbol.uppercased()), let value = row.valueUsd, value.isFinite, value > 0,
                      agrees(row, value: value, price: price) else { return nil }
                return (row, value)
            }
        case .buy:
            let forms = IntentChain.forms(wish.symbol)
            fitting = rows.compactMap { row in
                guard !forms.contains(row.symbol.uppercased()), let value = row.valueUsd, value.isFinite,
                      value >= WalletHoldingRows.dustUsd else { return nil }
                return (row, value)
            }
        }
        let sorted = fitting.sorted { a, b in a.value != b.value ? a.value > b.value : a.row.id < b.row.id }
        let lines = sorted.prefix(shown).map { item in
            Line(id: item.row.id, symbol: item.row.symbol, chain: item.row.chain, chainId: item.row.chainId,
                 amount: item.row.amount, valueUsd: item.value, covers: item.value >= need)
        }
        let total = sorted.reduce(0) { $0 + $1.value }
        let verdict: Verdict
        if sorted.isEmpty {
            verdict = .nothing
        } else if sorted.contains(where: { $0.value >= need }) {
            verdict = .enough
        } else if total >= need {
            verdict = .together
        } else {
            verdict = .short(have: total, need: need)
        }
        return IntentFunds(lines: Array(lines), more: max(0, sorted.count - shown), verdict: verdict)
    }

    /// Is this row really the market the chart shows? Its value must sit within
    /// `ChartHolding.tolerance` of amount × the chart's price. With no price on the chart
    /// nothing is claimed.
    private static func agrees(_ row: WalletHoldingRow, value: Double, price: Double?) -> Bool {
        guard let price, price.isFinite, price > 0,
              let amount = Decimal(string: row.amount.replacingOccurrences(of: ",", with: ""), locale: Locale(identifier: "en_US_POSIX")),
              amount > 0 else { return false }
        let expected = NSDecimalNumber(decimal: amount).doubleValue * price
        return abs(value - expected) <= max(expected * ChartHolding.tolerance, ChartHolding.slackUsd)
    }

    /// What the wallet holds of `symbol` on one chain, if this list has it.
    func line(symbol: String, chainId: Int) -> Line? {
        lines.first { $0.chainId == chainId && $0.symbol.uppercased() == symbol.uppercased() }
    }

    // MARK: In words

    /// The small label over the rows.
    static func title(for side: IntentWish.Side) -> String {
        side == .buy ? "What can pay" : "What you hold"
    }

    /// One sentence under the rows, or nil when the rows say it all.
    func sentence(for wish: IntentWish) -> String? {
        switch verdict {
        case .enough:
            return nil
        case .together:
            return wish.side == .buy
                ? "No one holding covers \(wish.amountText). Together they do, so this may take a step first."
                : "No one chain holds \(wish.amountText). Together they do, so this may take a step first."
        case .short(let have, _):
            return wish.side == .buy
                ? "These add up to \(WalletBalanceText.usd(have)), less than \(wish.amountText)."
                : "You hold \(WalletBalanceText.usd(have)) of \(wish.symbol), less than \(wish.amountText)."
        case .nothing:
            return wish.side == .buy
                ? "Your wallet holds nothing to pay with yet."
                : "Your wallet holds no \(wish.symbol)."
        }
    }
}
