#if DEBUG
import SwiftUI

// Lane history (squad ios-chart, round 2). `-historyDemo YES`: the real `ChartStore` (warm-up
// on the first load, polls merged in, `ensureHistory` on every viewport write) under the
// engine's canvas with the studies and call pins, and the left-edge indicator. The reference
// for how the screen lane mounts history.
//
//   -historyDemo YES -chart ETH -historyTf 1h -chartHistoryPages 3 -chartZoom 240 -chartScrollTo 0
//     -studies ma20,ma50,ma200 -chartCalls dcinvestor

struct HistoryDemo: View {
    let symbol: String
    let timeframe: Timeframe
    @State private var store: ChartStore
    @State private var studies = StudySet()
    @State private var calls: ChartCallsStore
    @State private var viewport: ChartViewport?
    @State private var crosshair: Crosshair?

    init(symbol: String = DebugLaunch.chart ?? "ETH", timeframe: Timeframe = DebugLaunch.historyTimeframe) {
        let symbol = symbol.uppercased()
        self.symbol = symbol
        self.timeframe = timeframe
        _store = State(initialValue: ChartStore(symbol: symbol))
        _calls = State(initialValue: ChartCallsStore.shared(for: symbol))
    }

    var body: some View {
        let candles = store.candles
        let placed = DebugLaunch.chartCalls == nil ? [] : calls.placed(candles: candles, timeframe: timeframe)
        let pins = CallPlacement.cluster(placed, slotWidth: viewport?.slotWidth ?? 5.5)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(symbol).font(.display(28)).foregroundStyle(Palette.text)
                Text(timeframe.label).kitLabel()
                Spacer()
                Text("History harness").kitLabel()
            }
            .padding(.horizontal, 16)
            Text(CandleHistory.describe(candles))
                .font(.mono(.caption2)).foregroundStyle(Palette.muted)
                .padding(.horizontal, 16)
            Text("feed \(store.feed ?? "–") · \(placed.count) calls on the chart · first index \(viewport.map { String(format: "%.0f", $0.firstIndex) } ?? "–")")
                .font(.mono(.caption2)).foregroundStyle(Palette.muted)
                .padding(.horizontal, 16)
            StudyLegend(items: studies.legend(candles: candles, index: crosshair?.index, timeframe: timeframe, unit: symbol))
                .padding(.horizontal, 16)
                .frame(minHeight: 18, alignment: .topLeading)
            if candles.isEmpty {
                MosaicLoader(size: 44).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ChartCanvas(candles: candles, timeframe: timeframe, viewport: $viewport,
                            layers: studies.layers(timeframe: timeframe) + [CallPinsLayer(pins: pins, selected: nil, openStack: nil)],
                            panes: studies.panes(timeframe: timeframe, unit: symbol),
                            marks: pins.map(\.mark), crosshair: $crosshair)
                    .chartSymbol(symbol)
                    .overlay(alignment: .topLeading) {
                        HistoryEdgeView(edge: store.historyEdge, atOldest: (viewport?.firstIndex ?? 1) < 1)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.top, 8)
        .background(Palette.background.ignoresSafeArea())
        .task { await store.run(timeframe: timeframe) }
        .task {
            guard let handle = DebugLaunch.chartCalls else { return }
            await calls.open(prefer: handle)
            if !calls.chosen.contains(handle) { await calls.choose(handle) }
        }
        // The engine keeps the view on the same candles across a prepend (it anchors by candle
        // time when the series changes), so the harness does not shift the viewport itself.
        .onChange(of: "\(candles.count)/\(placed.count)") { _, key in
            HistoryLog.line("harness \(symbol) \(timeframe.rawValue): \(key) candles/calls on the chart")
        }
        .onChange(of: viewport) { _, v in
            guard let v else { return }
            Task { await store.ensureHistory(for: v) }
        }
    }
}
#endif
