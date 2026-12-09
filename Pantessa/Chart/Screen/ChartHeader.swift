import SwiftUI

/// The chart screen's header (lane screen). Two faces in one fixed space, so nothing below
/// it moves: the market (symbol, name, last price, day change, session), and, while a finger
/// holds the crosshair, that candle's readout (time, open, high, low, close, change, volume).
/// The finger is on the chart; what it reads is up here, never under it.
struct ChartHeader: View {
    let symbol: String
    let name: String
    let quote: Quote?
    /// The candle under the crosshair, and the one before it (for the change).
    let held: Candle?
    let previous: Candle?
    let timeframe: Timeframe

    var body: some View {
        ZStack(alignment: .topLeading) {
            market
                .opacity(held == nil ? 1 : 0)
                .accessibilityHidden(held != nil)
            readout
                .opacity(held == nil ? 0 : 1)
                .accessibilityHidden(held == nil)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(Motion.lock, value: held == nil)
    }

    // MARK: The market

    /// Lane polish: one line. The symbol and its name live in the navigation bar; here the price,
    /// the day's change and the session. Narrow phones drop the session badge, then the dollar change, never the percent.
    private var market: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(quote.map { Format.price($0.last, symbol: symbol) } ?? "–")
                .font(.mono(.title2, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Palette.text)
                .contentTransition(.numericText())
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .accessibilityIdentifier("chart-price")
            if let quote {
                Delta(quote.chgPct)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        dollars(quote)
                        Spacer(minLength: 4)
                        SessionBadge(session: quote.session)
                    }
                    // Lane finish: on a narrow phone the session badge yields first (the dollar
                    // change is the market's number; the badge repeats what the hours say), then
                    // the dollar change. The percent always stays.
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        dollars(quote)
                        Spacer(minLength: 0)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .center)
    }

    private func dollars(_ quote: Quote) -> some View {
        Text(Format.signedPrice(quote.chg, beside: quote.last, symbol: symbol))
            .font(.mono(.subheadline))
            .monospacedDigit()
            .foregroundStyle(Palette.change(quote.chg))
            .lineLimit(1)
            .fixedSize()
    }

    // MARK: The held candle

    /// Two mono lines in the same space: when and how much, then O H L C in four equal cells,
    /// so nothing reflows as the finger crosses candles.
    private var readout: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(held.map { Format.candleTime($0.date, timeframe: timeframe) } ?? " ")
                    .font(.mono(.caption))
                    .textCase(.uppercase)
                    .tracking(1.3)
                    .foregroundStyle(Palette.violet)
                    .lineLimit(1)
                    .accessibilityIdentifier("readout-title")
                Spacer(minLength: 8)
                if let held, let change {
                    Text("Vol \(Format.volume(held.v))")
                        .font(.mono(.caption))
                        .monospacedDigit()
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                    Delta(change)
                        .frame(minWidth: 68, alignment: .trailing)
                }
            }
            if let held {
                HStack(spacing: 6) {
                    ReadoutCell(label: "O", value: Format.price(held.o, symbol: symbol))
                    ReadoutCell(label: "H", value: Format.price(held.h, symbol: symbol))
                    ReadoutCell(label: "L", value: Format.price(held.l, symbol: symbol))
                    ReadoutCell(label: "C", value: Format.price(held.c, symbol: symbol), color: held.isUp ? Palette.up : Palette.down)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .center)
    }

    /// Close against the candle before it (the open, for the first candle), in percent.
    private var change: Double? {
        guard let held else { return nil }
        let base = previous?.c ?? held.o
        guard base > 0 else { return nil }
        return (held.c - base) / base * 100
    }
}

struct SessionBadge: View {
    let session: String

    private var label: String {
        switch session {
        case "open": return "Market open"
        case "closed": return "Market closed"
        case "24/7": return "Trades 24/7"
        default: return ""
        }
    }

    var body: some View {
        if !label.isEmpty {
            HStack(spacing: 6) {
                Circle()
                    .fill(session == "closed" ? Palette.muted : Palette.up)
                    .frame(width: 6, height: 6)
                Text(label)
                    .font(.mono(.caption2))
                    .textCase(.uppercase)
                    .tracking(0.8)
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)
            }
        }
    }
}

private struct ReadoutCell: View {
    let label: String
    let value: String
    var color: Color = Palette.text

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(label).font(.mono(.caption2)).foregroundStyle(Palette.label)
            Text(value.replacingOccurrences(of: "$", with: ""))
                .font(.mono(.footnote))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A message in the chart's own space (the feed is down, or has no candles).
struct ChartMessage: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(Palette.muted)
            Text(title)
                .font(.ui(.headline, weight: .semibold))
                .foregroundStyle(Palette.text)
            Text(detail)
                .font(.ui(.subheadline))
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
        }
        .padding()
    }
}
