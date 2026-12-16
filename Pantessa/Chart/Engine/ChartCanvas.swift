import SwiftUI

/// The chart itself. Owns the gestures: one-finger pan with inertia, pinch to zoom around the
/// pinch centre, press-and-hold for the crosshair with a selection tick as it crosses candles,
/// a longer still hold for a price press, double-tap to return to the latest candle.
/// See `ChartGestureLayer` for the exact rules and `engine.md` for why.
///
/// Bindings: `viewport` is written when a gesture or its motion ends (never per frame);
/// nil fits the latest candles, and setting a value from outside shows it. `crosshair` is
/// written when the crosshair appears, moves to another candle, and lifts (nil).
struct ChartCanvas: View {
    let candles: [Candle]
    let timeframe: Timeframe
    @Binding var viewport: ChartViewport?
    let layers: [any ChartLayer]
    let panes: [any ChartPane]
    let marks: [ChartMark]
    @Binding var crosshair: Crosshair?
    let onPressPrice: ((Double, Int) -> Void)?
    let onTapMark: ((ChartMark) -> Void)?
    let onDragMark: ((ChartMark, _ price: Double, _ phase: DragPhase) -> Void)?
    let onTwoFingerTap: ((_ index: Int, _ price: Double) -> Void)?
    let includeLastPriceInRange: Bool
    private var symbol: String?
    private var priceScale: PriceScale?
    private var livePrice: Double?
    private var dayChange: Double?
    private var onTouching: ((Bool) -> Void)?

    @State private var engine = ChartEngine()
    @State private var spokenIndex: Int?
    /// Lane finish: the spoken summary walks every candle; computed per series change, not per body pass.
    @State private var summary = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Axis labels follow Dynamic Type a little, then stop: past 13 points they collide.
    @ScaledMetric(relativeTo: .caption2) private var axisSize: CGFloat = 11

    init(candles: [Candle], timeframe: Timeframe,
         viewport: Binding<ChartViewport?>,
         layers: [any ChartLayer] = [], panes: [any ChartPane] = [], marks: [ChartMark] = [],
         crosshair: Binding<Crosshair?>,
         lastPrice: Double? = nil,
         dayChange: Double? = nil,
         includeLastPriceInRange: Bool = false,
         onPressPrice: ((Double, Int) -> Void)? = nil,
         onTapMark: ((ChartMark) -> Void)? = nil,
         onDragMark: ((ChartMark, _ price: Double, _ phase: DragPhase) -> Void)? = nil,
         onTwoFingerTap: ((_ index: Int, _ price: Double) -> Void)? = nil) {
        self.includeLastPriceInRange = includeLastPriceInRange
        self.onDragMark = onDragMark
        self.onTwoFingerTap = onTwoFingerTap
        self.livePrice = lastPrice
        self.dayChange = dayChange
        self.candles = candles
        self.timeframe = timeframe
        self._viewport = viewport
        self.layers = layers
        self.panes = panes
        self.marks = marks
        self._crosshair = crosshair
        self.onPressPrice = onPressPrice
        self.onTapMark = onTapMark
    }

    /// The market's name for VoiceOver ("ETH, 1 hour candles, …").
    /// Lane finish: called with true when a finger lands on the chart (pan or pinch) and false
    /// when the last one lifts. The screen holds the read while a finger is down.
    func onChartTouching(_ action: @escaping (Bool) -> Void) -> ChartCanvas {
        var copy = self
        copy.onTouching = action
        return copy
    }

    func chartSymbol(_ symbol: String) -> ChartCanvas {
        var copy = self
        copy.symbol = symbol
        return copy
    }

    /// The price scale (`ChartScaleSetting.scale`). Without it the scale comes from the
    /// viewport binding (linear by default).
    func chartPriceScale(_ scale: PriceScale) -> ChartCanvas {
        var copy = self
        copy.priceScale = scale
        return copy
    }

    /// A live price newer than the last candle (the quote): the last-price line and tag use it.
    func chartLastPrice(_ price: Double?, dayChange: Double? = nil) -> ChartCanvas {
        var copy = self
        copy.livePrice = price
        if let dayChange { copy.dayChange = dayChange }
        return copy
    }

    var body: some View {
        let _ = configure()
        ChartSurface(engine: engine, layers: layers.sorted { $0.z < $1.z }, panes: panes, marks: marks,
                     timeframe: timeframe, fontSize: min(max(axisSize, 10), 13))
            .onAppear { engine.update(candles: candles, timeframe: timeframe, requested: viewport) }
            .onChange(of: candles) { _, new in engine.update(candles: new, timeframe: timeframe, requested: viewport) }
            .onChange(of: timeframe) { _, tf in engine.update(candles: candles, timeframe: tf, requested: viewport) }
            .onChange(of: viewport) { _, v in
                // A prepend changes the candles and the binding in one update; take the candles
                // first, whichever onChange SwiftUI runs first, so the shifted binding is not clamped
                // to the old series.
                engine.update(candles: candles, timeframe: timeframe, requested: v)
                engine.adopt(v)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(summary)
            .onAppear { summary = speak(candles, timeframe) }
            .onChange(of: candles) { _, new in summary = speak(new, timeframe) }
            .onChange(of: timeframe) { _, tf in summary = speak(candles, tf) }
            .accessibilityValue(spokenIndex.map { ChartSpeech.candle(candles, $0, timeframe: timeframe) } ?? "")
            .accessibilityHint("Swipe up or down to read the candles one by one.")
            .accessibilityAdjustableAction { direction in
                guard !candles.isEmpty else { return }
                let now = spokenIndex ?? candles.count
                let next = direction == .increment ? now + 1 : now - 1
                let i = min(max(next, 0), candles.count - 1)
                spokenIndex = i
                engine.reveal(index: i)
                engine.showCross(index: i)
            }
            .accessibilityAction(named: "Latest candles") {
                spokenIndex = nil
                engine.clearCross()
                engine.doubleTapped()
            }
            .accessibilityIdentifier("candle-chart")
    }

    private func speak(_ candles: [Candle], _ timeframe: Timeframe) -> String {
        ChartSpeech.summary(symbol: symbol, candles: candles, timeframe: timeframe,
                            reference: ChartAxis.dayReference(candles, timeframe: timeframe))
    }

    /// Hands the engine this render's inputs (none of these redraw anything by themselves).
    private func configure() {
        engine.layers = layers
        engine.marks = marks
        engine.reduceMotion = reduceMotion
        engine.livePrice = livePrice.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        engine.dayChange = dayChange.flatMap { $0.isFinite ? $0 : nil }
        engine.priceDecimals = PriceTicks.decimals(for: symbol)
        engine.onPressPrice = onPressPrice
        engine.onTapMark = onTapMark
        engine.onDragMark = onDragMark
        engine.onTouching = onTouching
        engine.onTwoFingerTap = onTwoFingerTap
        engine.includeLastPriceInRange = includeLastPriceInRange
        if let priceScale, engine.scale != priceScale {
            engine.scale = priceScale
            Task { @MainActor [engine] in engine.publish() }
        }
        let vp = $viewport, ch = $crosshair
        engine.writeViewport = { vp.wrappedValue = $0 }
        engine.writeCrosshair = { ch.wrappedValue = $0 }
    }
}

/// The part that redraws while a finger moves: it alone reads the engine's live state.
private struct ChartSurface: View {
    let engine: ChartEngine
    let layers: [any ChartLayer]
    let panes: [any ChartPane]
    let marks: [ChartMark]
    let timeframe: Timeframe
    let fontSize: CGFloat
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let layout = ChartLayout.make(size: geo.size, axisWidth: engine.axisWidth(fontSize: fontSize),
                                          paneHeights: panes.map(\.height), fontSize: fontSize)
            let _ = engine.layout = layout
            let frame = ChartFrame(
                candles: engine.candles, viewport: engine.viewport(), layout: layout,
                layers: layers, panes: panes, marks: marks, cross: engine.cross,
                timeTicks: engine.candles.isEmpty ? [] : engine.timeTicks(),
                dayReference: engine.dayReference, dayChange: engine.dayChange, lastPrice: engine.livePrice ?? engine.candles.last?.c,
                priceDecimals: engine.priceDecimals,
                timeframe: timeframe,
                env: ChartEnv(colorScheme: colorScheme, displayScale: displayScale, reduceMotion: reduceMotion))
            #if DEBUG
            let meter = engine.meter
            #endif
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    var c = ctx
                    #if DEBUG
                    let t0 = CACurrentMediaTime()
                    ChartRender.draw(&c, frame)
                    meter.recordDraw(CACurrentMediaTime() - t0)
                    #else
                    ChartRender.draw(&c, frame)
                    #endif
                }
                ChartGestureLayer(engine: engine)
                #if DEBUG
                if DebugLaunch.chartFPS {
                    FPSOverlay(meter: meter).padding(6)
                }
                #endif
            }
        }
    }
}

#if DEBUG
private struct FPSOverlay: View {
    let meter: FrameMeter
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let _ = context.date   // each tick: log the window that just ended
            let _ = meter.flushWindow()
            Text(meter.summary)
                .font(.custom(KitFonts.mono, fixedSize: 10))
                .foregroundStyle(Palette.text)
                .padding(4)
                .background(Palette.surface.opacity(0.9))
        }
        .allowsHitTesting(false)
        .onAppear { meter.start() }
    }
}
#endif

/// What VoiceOver says.
enum ChartSpeech {
    static func timeframeWords(_ tf: Timeframe) -> String {
        switch tf {
        case .m1: return "1 minute"
        case .m15: return "15 minute"
        case .h1: return "1 hour"
        case .h4: return "4 hour"
        case .d1: return "daily"
        case .w1: return "weekly"
        case .mo1: return "monthly"
        }
    }

    static func number(_ v: Double) -> String {
        let p = Format.price(v)
        return p.hasPrefix("$") ? String(p.dropFirst()) : p
    }

    static func summary(symbol: String?, candles: [Candle], timeframe: Timeframe, reference: Double?) -> String {
        var parts = [symbol ?? "Price chart", "\(timeframeWords(timeframe)) candles"]
        guard let last = candles.last, let lo = candles.map(\.l).min(), let hi = candles.map(\.h).max() else {
            return (parts + ["no candles yet"]).joined(separator: ", ")
        }
        parts.append("\(candles.count) candles")
        parts.append("last \(number(last.c)) dollars")
        if let reference, reference > 0 {
            let pct = (last.c - reference) / reference * 100
            if abs(pct) < 0.05 {
                parts.append("unchanged today")
            } else {
                parts.append("\(pct > 0 ? "up" : "down") \(Format.number(abs(pct), decimals: 1)) percent today")
            }
        }
        parts.append("range \(number(lo)) to \(number(hi))")
        return parts.joined(separator: ", ")
    }

    static func candle(_ candles: [Candle], _ i: Int, timeframe: Timeframe) -> String {
        guard candles.indices.contains(i) else { return "" }
        let c = candles[i]
        let move = c.c > c.o ? "up" : c.c < c.o ? "down" : "flat"
        return "\(Format.candleTime(c.date, timeframe: timeframe)), \(move), open \(number(c.o)), high \(number(c.h)), low \(number(c.l)), close \(number(c.c)) dollars"
    }
}
