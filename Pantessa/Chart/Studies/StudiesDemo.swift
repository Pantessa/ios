#if DEBUG
import SwiftUI

/// Debug-only harness (lane studies): the engine's canvas with the studies' layers and panes,
/// the legend above and the chips below, over live candles. Not the chart screen: a round 2
/// lane assembles that.
///
///   xcrun simctl launch <udid> com.pantessa.app -onboarding off -skipLaunch YES \
///     -studiesDemo YES -studiesSymbol ETH -studiesTF 1h -studies ma20,ma50,ma200,vwap,vol,rsi
struct StudiesDemo: View {
    let symbol: String
    let timeframe: Timeframe

    @State private var studies = StudySet()
    @State private var candles: [Candle] = []
    @State private var failure: String?
    @State private var viewport: ChartViewport?
    @State private var crosshair: Crosshair?

    init(symbol: String = DebugLaunch.studiesSymbol, timeframe: Timeframe = DebugLaunch.studiesTimeframe) {
        self.symbol = symbol
        self.timeframe = timeframe
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(symbol).font(.display(28)).foregroundStyle(Palette.text)
                Text(timeframe.label).kitLabel()
                Spacer()
                Text("Studies harness").kitLabel()
            }
            .padding(.horizontal, 16)
            if let crosshair, candles.indices.contains(crosshair.index) {
                Text(Format.candleTime(candles[crosshair.index].date, timeframe: timeframe))
                    .font(.mono(.caption2)).foregroundStyle(Palette.muted)
                    .padding(.horizontal, 16)
            }
            StudyLegend(items: studies.legend(candles: candles, index: crosshair?.index, timeframe: timeframe, unit: symbol))
                .padding(.horizontal, 16)
                .frame(minHeight: 18, alignment: .topLeading)
            if candles.isEmpty {
                Group {
                    if let failure { Text(failure).font(.ui(.body)).foregroundStyle(Palette.muted) } else { MosaicLoader(size: 44) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                if UserDefaults.standard.bool(forKey: "studiesPlain") {
                    // A stand-in for the engine's canvas while it is a stub: plain candles plus
                    // the studies' own layers and panes, through the same contract.
                    StudiesPlainCanvas(candles: candles, layers: studies.layers(timeframe: timeframe),
                                       panes: studies.panes(timeframe: timeframe, unit: symbol),
                                       visible: DebugLaunch.chartZoom ?? 0,
                                       crosshairAt: crosshair?.index)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ChartCanvas(candles: candles, timeframe: timeframe, viewport: $viewport,
                                layers: studies.layers(timeframe: timeframe),
                                panes: studies.panes(timeframe: timeframe, unit: symbol),
                                crosshair: $crosshair)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            StudyChips(studies: studies, timeframe: timeframe)
                .padding(.bottom, 8)
        }
        .padding(.top, 8)
        .background(Palette.background.ignoresSafeArea())
        .task {
            do {
                candles = try await APIClient.shared.candles(symbol: symbol, timeframe: timeframe).candles.sorted { $0.t < $1.t }
                // With the stand-in canvas, `-chartCrosshair N` (the engine's argument: a candle
                // index, negative from the end) sets the crosshair here; the engine sets its own.
                if UserDefaults.standard.bool(forKey: "studiesPlain"), let n = DebugLaunch.chartCrosshair {
                    let i = n < 0 ? candles.count + n : n
                    if candles.indices.contains(i) { crosshair = Crosshair(index: i, price: candles[i].c, location: .zero) }
                }
            } catch {
                failure = "Could not load \(symbol) candles."
            }
        }
    }
}

/// `-studiesPlain YES`: draws plain candles with the studies through the engine contract,
/// for checking the studies when the engine is not there. Not the engine; debug only.
private struct StudiesPlainCanvas: View {
    let candles: [Candle]
    let layers: [any ChartLayer]
    let panes: [any ChartPane]
    var visible: Double
    var crosshairAt: Int?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Canvas { ctx, size in
            let count = visible >= 12 ? min(visible, Double(candles.count)) : 60
            let first = Double(candles.count) - count
            let paneTotal = panes.reduce(0) { $0 + $1.height + 8 }
            let plot = CGRect(x: 0, y: 8, width: size.width - 56, height: size.height - paneTotal - 16)
            var vp = ChartViewport(firstIndex: first, visibleCount: count, priceRange: 0...1, plot: plot, scale: .linear, candleCount: candles.count)
            let vis = vp.visibleIndices
            var lo = candles[vis].map(\.l).min() ?? 0, hi = candles[vis].map(\.h).max() ?? 1
            for layer in layers {
                if let e = layer.priceExtent(candles: candles, visible: vis) { lo = min(lo, e.lowerBound); hi = max(hi, e.upperBound) }
            }
            let pad = (hi - lo) * 0.04
            vp.priceRange = (lo - pad)...(hi + pad)
            let env = ChartEnv(colorScheme: scheme, displayScale: displayScale, reduceMotion: false)
            for layer in layers where layer.z < 0 { layer.draw(&ctx, viewport: vp, candles: candles, env: env) }
            let w = vp.slotWidth * 0.62
            for i in vis {
                let c = candles[i]
                let x = vp.x(index: Double(i))
                let color = c.isUp ? Palette.up : Palette.down
                ctx.fill(Path(CGRect(x: x - 0.5, y: vp.y(price: c.h), width: 1, height: vp.y(price: c.l) - vp.y(price: c.h))), with: .color(color))
                let top = vp.y(price: max(c.o, c.c)), bottom = vp.y(price: min(c.o, c.c))
                ctx.fill(Path(CGRect(x: x - w / 2, y: top, width: w, height: max(1, bottom - top))), with: .color(color))
            }
            for layer in layers where layer.z >= 0 { layer.draw(&ctx, viewport: vp, candles: candles, env: env) }
            for (p, label) in [(hi, Format.axisPrice(hi)), (lo, Format.axisPrice(lo))] {
                ctx.draw(Text(label).font(.mono(.caption2)).foregroundStyle(Palette.label), at: CGPoint(x: size.width - 2, y: vp.y(price: p)), anchor: .trailing)
            }
            var y = plot.maxY + 8
            let xh = crosshairAt
            for pane in panes {
                let rect = CGRect(x: 0, y: y, width: plot.width, height: pane.height)
                ctx.fill(Path(CGRect(x: 0, y: y - 4, width: size.width, height: 1)), with: .color(Palette.hairline))
                pane.draw(&ctx, viewport: vp, rect: rect, candles: candles, env: env)
                let text = pane.title + (xh.flatMap { " " + (pane.readout(at: $0, candles: candles) ?? "") } ?? "")
                ctx.draw(Text(text).font(.mono(.caption2)).foregroundStyle(Palette.label), at: CGPoint(x: 4, y: y + 2), anchor: .topLeading)
                y += pane.height + 8
            }
            if let xh, candles.indices.contains(xh) {
                let x = vp.x(index: Double(xh))
                ctx.fill(Path(CGRect(x: x - 0.5, y: 0, width: 1, height: size.height)), with: .color(Palette.violet))
            }
        }
    }
}
#endif
