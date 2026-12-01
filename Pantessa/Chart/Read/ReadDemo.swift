#if DEBUG
import SwiftUI

/// `-readDemo YES`: THE READ for real markets and timeframes, one under another, each with its
/// facts listed, so the wording can be judged in bulk. `-readFixture <name>`: one named edge
/// case from `ReadFixtures`. Reads the live site's public candle and quote routes once.
struct ReadDemo: View {
    var fixture: String?

    private static let markets: [(String, Timeframe)] = [
        ("ETH", .h1), ("BTC", .h4), ("AAPL", .d1), ("NVDA", .h1), ("HYPE", .m15), ("PEPE", .d1), ("SOL", .m1),
    ]

    @State private var loaded: [String: (candles: [Candle], quote: Quote?)] = [:]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(fixture.map { "Read fixture: \($0)" } ?? "The read, live")
                    .font(.display(26))
                    .padding(.bottom, 12)
                if let fixture {
                    if let c = ReadFixtures.named(fixture) {
                        entry(title: "\(c.symbol) \(c.timeframe.label) · \(c.name)", symbol: c.symbol, timeframe: c.timeframe,
                              candles: c.candles, quote: nil, readQuote: c.quote, now: c.now)
                    } else {
                        Text("No fixture named \(fixture). Try: \(ReadFixtures.names.joined(separator: ", "))")
                            .font(.ui(.body))
                    }
                } else {
                    ForEach(Self.markets, id: \.0) { sym, tf in
                        let key = "\(sym)-\(tf.rawValue)"
                        entry(title: "\(sym) \(tf.label)", symbol: sym, timeframe: tf,
                              candles: loaded[key]?.candles ?? [], quote: loaded[key]?.quote,
                              readQuote: loaded[key]?.quote.map(ReadQuote.init), now: Date())
                    }
                }
            }
            .padding(16)
        }
        .background(Palette.background.ignoresSafeArea())
        .task { await load() }
    }

    @ViewBuilder
    private func entry(title: String, symbol: String, timeframe: Timeframe, candles: [Candle], quote: Quote?,
                       readQuote: ReadQuote?, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).kitLabel()
            if let readQuote, quote == nil {
                // Fixtures carry a made-up quote: show the strip's body straight from the writer.
                ReadStripBody(read: ReadWriter.read(ReadInput(symbol: symbol, timeframe: timeframe, candles: candles, visible: Self.onScreen(candles), quote: readQuote, now: now)),
                              expanded: .constant(true), highlight: .constant(nil))
            } else {
                ReadStrip(symbol: symbol, timeframe: timeframe, candles: candles, visible: Self.onScreen(candles), quote: quote, expanded: true)
            }
            if !candles.isEmpty {
                let facts = ReadFacts.compute(ReadInput(symbol: symbol, timeframe: timeframe, candles: candles, visible: Self.onScreen(candles), quote: readQuote, now: now))
                Text(facts.facts.map { "\($0.id) \(String(format: "%.2f", $0.salience))" }.joined(separator: " · "))
                    .font(.mono(.caption2))
                    .foregroundStyle(Palette.label)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 14)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 1) }
    }

    /// The 60 latest candles, what today's chart shows before any zoom.
    static func onScreen(_ candles: [Candle]) -> ClosedRange<Int>? {
        candles.isEmpty ? nil : max(0, candles.count - 60)...(candles.count - 1)
    }

    private func load() async {
        guard fixture == nil else { return }
        let quotes = (try? await APIClient.shared.quotes(for: Self.markets.map(\.0))) ?? [:]
        for (sym, tf) in Self.markets {
            let candles = (try? await APIClient.shared.candles(symbol: sym, timeframe: tf))?.candles.sorted { $0.t < $1.t } ?? []
            loaded["\(sym)-\(tf.rawValue)"] = (candles, quotes[sym])
        }
    }
}
#endif
