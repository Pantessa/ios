#if DEBUG
// Lane chart (squad ios-act, 2026-12-01): "the chart knows what is yours". Compiled into
// Debug builds only and shown only while `Features.wallet` is on, like every screen that
// reads the wallet. A Release build has none of this.
import SwiftUI

/// What the wallet holds of the market on screen, in one line. Pure, so the tests pin it.
///
/// A token's ticker is not proof of what it is: anyone can send a wallet a token named
/// "ETH". So a holding only counts here when the site priced it and that value agrees with
/// the price this chart shows. A row that fails is still listed on the Wallet tab; the chart
/// just does not call it this market.
struct ChartHolding: Equatable {
    /// "0.025303": the amounts added up, rounded down like the Wallet tab's own.
    let amount: String
    /// The market's symbol, as the chart names it.
    let symbol: String
    /// On how many chains it is held.
    let chains: Int
    /// The one holding's `WalletHoldingRow.id`, or nil when it is held on several chains
    /// (the row then leads to the Wallet tab, which lists them all).
    let holdingId: String?

    /// "0.025303 ETH"
    var text: String { "\(amount) \(symbol)" }
    /// "You hold", or "You hold on 2 chains".
    var label: String { chains > 1 ? "You hold on \(chains) chains" : "You hold" }

    /// How far a holding's value may sit from amount × the chart's price: a quarter, or two
    /// cents (the site rounds a small value to the cent).
    static let tolerance = 0.25
    static let slackUsd = 0.02

    static func of(_ rows: [WalletHoldingRow], symbol: String, price: Double?) -> ChartHolding? {
        // No price on the chart yet: say nothing rather than guess.
        guard let price, price.isFinite, price > 0 else { return nil }
        let wanted = symbol.uppercased()
        var sum = Decimal(0)
        var counted: [WalletHoldingRow] = []
        for row in rows where row.symbol.uppercased() == wanted {
            guard let value = row.valueUsd, value.isFinite, value > 0,
                  let amount = Decimal(string: row.amount.replacingOccurrences(of: ",", with: ""), locale: Locale(identifier: "en_US_POSIX")),
                  amount > 0 else { continue }
            let expected = NSDecimalNumber(decimal: amount).doubleValue * price
            guard abs(value - expected) <= max(expected * tolerance, slackUsd) else { continue }
            sum += amount
            counted.append(row)
        }
        guard let first = counted.first else { return nil }
        // One holding: its own text, exactly as the Wallet tab prints it.
        let amount = counted.count == 1 ? first.amount : (WalletBalanceText.display(NSDecimalNumber(decimal: sum).stringValue) ?? first.amount)
        return ChartHolding(amount: amount, symbol: wanted, chains: Set(counted.map(\.chainId)).count,
                            holdingId: counted.count == 1 ? first.id : nil)
    }
}

/// One row among the day's numbers under the chart, in their own shape: what is held, in
/// violet because it leads somewhere (the wallet). Nothing at rest; no sentence.
struct ChartHoldingRow: View {
    let holding: ChartHolding
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 6) {
                Text(holding.label).font(.ui(.subheadline)).foregroundStyle(Palette.muted)
                Spacer(minLength: 8)
                Text(holding.text).font(.mono(.subheadline)).monospacedDigit().foregroundStyle(Palette.violet)
                    .lineLimit(1).minimumScaleFactor(0.7)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Palette.violet)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(holding.label) \(holding.text)")
        .accessibilityHint(holding.holdingId == nil ? "Opens your wallet" : "Opens it in your wallet")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("chart.holding")
    }
}
#endif
