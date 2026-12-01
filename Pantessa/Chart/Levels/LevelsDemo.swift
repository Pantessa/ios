#if DEBUG
import SwiftUI

/// The levels harness (debug only): the engine's `ChartCanvas` with the levels layer,
/// the action card, the measure tool, the crossing banner and the list, over real
/// candles. The round 2 screen lane mounts the same pieces on the real chart screen.
///
///     xcrun simctl launch <udid> com.pantessa.app -onboarding off -skipLaunch YES \
///         -levelsDemo YES -levelsSymbol ETH -levelsTF 1h -levels 1600,1650,1725 -pricePress 1650
///
/// `-levelsOwnCanvas YES` draws the candles and the layers with a plain Canvas here
/// instead of the engine (for screenshots while the engine is a stub).
struct LevelsDemo: View {
    @State private var model = LevelsModel(symbol: DebugLaunch.levelsSymbol, store: LevelStore())
    @State private var timeframe = DebugLaunch.levelsTimeframe
    @State private var candles: [Candle] = []
    @State private var last: Double?
    @State private var viewport: ChartViewport?
    @State private var crosshair: Crosshair?
    @State private var failed: String?
    private let catalog = MarketCatalog.bundled
    private var ownCanvas: Bool { UserDefaults.standard.bool(forKey: "levelsOwnCanvas") }
    private var isStock: Bool { catalog.kind(of: model.symbol) == .equities }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text(model.symbol).font(.mono(.headline, weight: .semibold)).foregroundStyle(Palette.text)
                    Text(timeframe.label).kitLabel()
                    Spacer()
                    Text(last.map(Format.price) ?? "–").font(.mono(.title3)).foregroundStyle(Palette.text)
                }
                CrossingBanner(model: model)
                MeasureReadout(model: model, candles: candles, timeframe: timeframe, showsCalendar: isStock)
                chart
                LevelsList(model: model, last: last)
                Text("Levels are prices you are watching, kept on this iPhone. Nothing here is investment advice.")
                    .font(.ui(.footnote)).foregroundStyle(Palette.muted)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .background(Palette.background.ignoresSafeArea())
        .animation(Motion.lock, value: model.press)
        .animation(Motion.lock, value: model.banner)
        .animation(Motion.lock, value: model.measure)
        .task(id: timeframe) { await load() }
        .onChange(of: crosshair) { _, c in model.follow(c) }
        .onChange(of: timeframe) { _, _ in model.timeframeChanged() }
    }

    private var chart: some View {
        GeometryReader { geo in
            let fitted = viewport ?? fit(size: geo.size)
            ZStack {
                if candles.isEmpty {
                    if let failed { Text(failed).font(.ui(.footnote)).foregroundStyle(Palette.muted) } else { MosaicLoader() }
                } else if ownCanvas {
                    DemoCanvas(candles: candles, viewport: fitted, last: last, layers: model.layers(last: last))
                } else {
                    ChartCanvas(candles: candles, timeframe: timeframe, viewport: $viewport,
                                layers: model.layers(last: last, candleCount: candles.count, viewport: viewport), marks: model.marks(candleCount: candles.count, viewport: viewport),
                                crosshair: $crosshair,
                                onPressPrice: { price, index in
                                    model.pressed(price: price, index: index, candles: candles, viewport: viewport ?? fitted, last: last)
                                },
                                onTapMark: { mark in model.tapped(mark, candleCount: candles.count) },
                                onDragMark: { mark, price, phase in
                                    model.dragged(mark, price: price, phase: phase, candles: candles, viewport: viewport ?? fitted, last: last)
                                },
                                onTwoFingerTap: { index, price in model.twoFingerTapped(index: index, price: price) })
                    .chartPriceScale(DebugLaunch.chartLog ? .log : .linear)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .overlay(alignment: .topLeading) {
                // For UI tests: where the first level's flag is (the engine's drag target).
                if let v = viewport, let m = model.marks(candleCount: candles.count, viewport: v).first {
                    let c = ChartRender.flagCenter(for: m, viewport: v)
                    Rectangle().fill(Color.white.opacity(0.01)).frame(width: 4, height: 4)
                        .position(c)
                        .allowsHitTesting(false)
                        .accessibilityElement()
                        .accessibilityIdentifier("level-flag-0")
                        .accessibilityValue(Format.price(m.price))
                }
            }
            .overlay(alignment: .bottom) {
                PriceActionCard(model: model, last: last, visibleRange: (viewport ?? fitted).priceRange)
                    .padding(6)
            }
            .accessibilityElement(children: .contain)
            .accessibilityAction(named: "Keep a level at the last price") {
                if let last { model.store.add(last, for: model.symbol) }
            }
            .accessibilityAction(named: "Measure from the last price") {
                if let last, !candles.isEmpty {
                    model.press = .init(price: last, index: candles.count - 1)
                    model.measureFromHere()
                }
            }
        }
        .frame(height: 380)
    }

    /// The latest 60 candles, padded 6% top and bottom; the price axis on the right.
    private func fit(size: CGSize) -> ChartViewport {
        let plot = CGRect(x: 0, y: 8, width: max(size.width - 70, 10), height: max(size.height - 30, 10))
        let count = 60.0
        let first = max(Double(candles.count) - count, 0)
        var vp = ChartViewport(firstIndex: first, visibleCount: count, priceRange: 0...1, plot: plot, scale: .linear, candleCount: candles.count)
        let slice = candles.isEmpty ? [] : Array(candles[vp.visibleIndices])
        let lo = slice.map(\.l).min() ?? 0, hi = slice.map(\.h).max() ?? 1
        let pad = (hi - lo) * 0.06
        vp.priceRange = (lo - pad)...(hi + pad)
        return vp
    }

    private func load() async {
        do {
            let response = try await APIClient.shared.candles(symbol: model.symbol, timeframe: timeframe)
            candles = response.candles
            let quote = try? await APIClient.shared.quotes(for: [model.symbol])[model.symbol]
            last = quote?.last ?? response.last ?? candles.last?.c
        } catch {
            failed = "Candles did not load."
            return
        }
        seed()
        if DebugLaunch.chartPrependTest { schedulePrepend() }
    }

    /// `-chartPrependTest YES`: what history paging does. 300 older candles arrive at the front
    /// and the engine shifts `firstIndex` by itself; the candles on screen must not move.
    private func schedulePrepend() {
        Task {
            try? await Task.sleep(for: .seconds(2))
            guard let first = candles.first else { return }
            let step = candles.count > 1 ? candles[1].t - first.t : 3600
            let n = 300
            var older: [Candle] = []
            var price = first.o
            for i in 0..<n {
                let k = Double(n - i)
                let drift = sin(k / 9) * price * 0.004
                let o = price, c = price - drift
                older.append(Candle(t: first.t - k * step, o: o, h: max(o, c) * 1.002, l: min(o, c) * 0.998, c: c, v: 10))
                price = c
            }
            // Join the synthetic run onto the real first open so the seam is quiet.
            let scale = first.o / max(price, 1e-9)
            older = older.map { Candle(t: $0.t, o: $0.o * scale, h: $0.h * scale, l: $0.l * scale, c: $0.c * scale, v: $0.v) }
            // Like the history paging: only the candles change; the engine moves its own indices
            // and publishes the shifted viewport.
            candles = older + candles
            NSLog("chartPrependTest: prepended %d candles", n)
        }
    }

    private func seed() {
        let store = model.store
        if !DebugLaunch.levels.isEmpty {
            store.removeAll(for: model.symbol)
            for p in DebugLaunch.levels { store.add(p, for: model.symbol, at: Date().addingTimeInterval(-86_400 * 2)) }
        }
        // engine2 UI tests: one level just above the last price, so its tag is on the chart.
        if UserDefaults.standard.bool(forKey: "levelsNearLast"), let last {
            store.removeAll(for: model.symbol)
            store.add(last * 1.006, for: model.symbol)
        }
        if let last { model.live(last) }
        let vp = viewport ?? fit(size: CGSize(width: 360, height: 380))
        if let p = DebugLaunch.pricePress, !candles.isEmpty {
            model.pressed(price: p, index: candles.count - 8, candles: candles, viewport: vp, last: last)
            if DebugLaunch.levelsMove { model.startMoving() }
        }
        if let (a, b) = DebugLaunch.measure {
            model.measure = .init(from: a, to: b)
        }
        if let cross = DebugLaunch.crossPrice {
            Task {
                try? await Task.sleep(for: .seconds(1.2))
                last = cross
                model.live(cross)
            }
        }
    }
}

/// A plain drawing of candles and the given layers, for the harness only.
private struct DemoCanvas: View {
    let candles: [Candle]
    let viewport: ChartViewport
    let last: Double?
    let layers: [any ChartLayer]
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var scale

    var body: some View {
        Canvas { ctx, size in
            let vp = viewport
            for i in vp.visibleIndices {
                let c = candles[i]
                let x = vp.x(index: Double(i))
                let color = c.isUp ? Palette.up : Palette.down
                var wick = Path()
                wick.move(to: CGPoint(x: x, y: vp.y(price: c.h))); wick.addLine(to: CGPoint(x: x, y: vp.y(price: c.l)))
                ctx.stroke(wick, with: .color(color), lineWidth: 1)
                let top = vp.y(price: max(c.o, c.c)), bottom = vp.y(price: min(c.o, c.c))
                let w = max(vp.slotWidth * 0.66, 1)
                ctx.fill(Path(CGRect(x: x - w / 2, y: top, width: w, height: max(bottom - top, 1))), with: .color(color))
            }
            if let last {
                var line = Path()
                let y = vp.y(price: last)
                line.move(to: CGPoint(x: vp.plot.minX, y: y)); line.addLine(to: CGPoint(x: vp.plot.maxX, y: y))
                ctx.stroke(line, with: .color(Palette.muted), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
            }
            // Axis prices.
            let range = vp.priceRange
            let step = LevelMath.roundStep(span: range.upperBound - range.lowerBound) * 2
            var p = (range.lowerBound / step).rounded(.up) * step
            while p < range.upperBound {
                let t = ctx.resolve(Text(Format.axisPrice(p)).font(.mono(.caption2)).foregroundColor(Palette.label))
                ctx.draw(t, at: CGPoint(x: size.width - 4, y: vp.y(price: p)), anchor: .trailing)
                p += step
            }
            let env = ChartEnv(colorScheme: scheme, displayScale: scale, reduceMotion: false)
            for layer in layers.sorted(by: { $0.z < $1.z }) {
                var c = ctx
                layer.draw(&c, viewport: vp, candles: candles, env: env)
            }
        }
    }
}
#endif
