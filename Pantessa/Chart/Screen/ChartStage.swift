import SwiftUI

/// The chart itself as the screen mounts it (lane screen): the engine's canvas with the
/// composer's one list of layers, panes and marks. Used by the chart screen and by the
/// full-screen chart, never both at once (two canvases would fight over one viewport).
struct ChartStage: View {
    @Bindable var composer: ChartComposer
    let store: ChartStore
    let timeframe: Timeframe
    let quote: Quote?
    let pinsHidden: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false
    @State private var pinsIn = false
    /// Lane polish: one short motion at a time inside the canvas (a call's outcome region growing
    /// forward, a kept level's hairline drawing in). 1 = at rest.
    @State private var motion: Double = 1
    @State private var drawingLevel: UUID?

    var body: some View {
        GeometryReader { geo in
            let candles = store.candles
            let made = composer.compose(candles: candles, timeframe: timeframe, last: quote?.last,
                                        showCalls: !pinsHidden && pinsIn, fallbackWidth: geo.size.width)
            ChartMotion(progress: motion) { t in
            ChartCanvas(candles: candles, timeframe: timeframe, viewport: $composer.viewport,
                        layers: Self.moving(made.layers, t, level: drawingLevel), panes: made.panes, marks: made.marks,
                        crosshair: $composer.crosshair,
                        lastPrice: quote?.last, dayChange: quote?.chg, includeLastPriceInRange: true,
                        onPressPrice: { price, index in
                            composer.pressPrice(price, index: index, candles: candles, last: quote?.last)
                        },
                        onTapMark: { mark in composer.tapMark(mark, candleCount: candles.count) },
                        onDragMark: { mark, price, phase in
                            composer.dragMark(mark, price: price, phase: phase, candles: candles, last: quote?.last)
                        },
                        onTwoFingerTap: { index, price in composer.twoFingerTap(index: index, price: price) })
                .chartSymbol(composer.symbol)
                .onChartTouching { composer.isTouching = $0 }   // lane finish
                .chartPriceScale(composer.scale.scale)
            }
                // Lane history: "Older candles…" while a page loads, and why it stopped.
                .overlay(alignment: .topLeading) {
                    HistoryEdgeView(edge: store.historyEdge, atOldest: (composer.viewport?.firstIndex ?? 1) < 1)
                        .padding(.leading, 8)
                        .padding(.top, 30)
                        .allowsHitTesting(false)
                }
                // The candles assemble left to right, then the people land on them.
                .mask(alignment: .leading) {
                    Rectangle().frame(width: revealed ? geo.size.width : 0)
                }
                #if DEBUG
                // `-chartProbes YES`: an invisible element over the last call flag in view, so a
                // UI test can tap a real pin through the engine's own gesture recognizers.
                .overlay(alignment: .topLeading) {
                    if UserDefaults.standard.bool(forKey: "chartProbes"), let v = composer.viewport,
                       let c = zip(made.marks, ChartRender.flagCenters(made.marks, viewport: v))
                        .filter({ $0.0.kind != "level" }).map(\.1)
                        .last(where: { v.plot.insetBy(dx: 24, dy: 24).contains($0) }) {
                        Color.clear.frame(width: 4, height: 4)
                            .accessibilityElement()
                            .accessibilityLabel("Call flag probe")
                            .accessibilityIdentifier("probe.call")
                            .offset(x: c.x - 2, y: c.y - 2)
                            .allowsHitTesting(false)
                    }
                }
                #endif
                .accessibilityAction(named: "Keep a level at the last price") {
                    if let last = quote?.last { composer.levels.store.add(last, for: composer.symbol) }
                }
                .accessibilityAction(named: "Measure from the last price") {
                    if let last = quote?.last, !candles.isEmpty {
                        composer.levels.press = .init(price: last, index: candles.count - 1)
                        composer.levels.measureFromHere()
                    }
                }
        }
        .onAppear {
            if reduceMotion {
                revealed = true
                pinsIn = true
            } else {
                withAnimation(.easeOut(duration: 0.32)) { revealed = true }
                Task {
                    try? await Task.sleep(for: .milliseconds(360))
                    pinsIn = true
                }
            }
        }
        .onChange(of: composer.calls.selection) { _, selection in
            guard selection != nil, !reduceMotion else { return }
            drawingLevel = nil
            motion = 0
            withAnimation(.easeOut(duration: 0.3)) { motion = 1 }
        }
        .onChange(of: composer.levels.levels.map(\.id)) { old, new in
            guard !reduceMotion, new.count == old.count + 1, let added = new.first(where: { !old.contains($0) }) else { return }
            drawingLevel = added
            motion = 0
            withAnimation(.easeOut(duration: 0.26)) { motion = 1 }
        }
        // Lane history: as the left edge nears the oldest candle held, the store loads one
        // older page (it decides when). The engine keeps the same candles in view when the
        // series grows at the front, so the viewport is left alone; only the indices the
        // levels keep (a measure, a pressed price) move by the count.
        // Lane qa: a new series in place of the old one (the app slept an hour, another feed):
        // indices held for the old candles are dropped (crosshair, measure, price card).
        .onAppear { composer.seriesReplaced(version: store.seriesVersion, candles: store.candles, timeframe: timeframe) }
        .onChange(of: store.seriesVersion) { _, version in
            composer.seriesReplaced(version: version, candles: store.candles, timeframe: timeframe)
        }
        .onChange(of: composer.viewport) { _, viewport in
            guard let viewport else { return }
            Task {
                let added = await store.ensureHistory(for: viewport)
                composer.historyPrepended(added)
            }
        }
    }
}

extension ChartStage {
    /// The composer's layers with the motion's progress handed to the two that move.
    static func moving(_ layers: [any ChartLayer], _ t: Double, level: UUID?) -> [any ChartLayer] {
        guard t < 1 else { return layers }
        return layers.map { layer in
            if level == nil, var outcome = layer as? CallOutcomeLayer {
                outcome.progress = t
                return outcome
            }
            if let level, var levels = layer as? LevelsLayer {
                levels.drawingIn = level
                levels.drawProgress = t
                return levels
            }
            return layer
        }
    }
}

/// Hands an animated 0...1 to its content, so a canvas layer can move with a SwiftUI animation.
private struct ChartMotion<Content: View>: View, Animatable {
    var progress: Double
    @ViewBuilder let content: (Double) -> Content
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }
    var body: some View { content(progress) }
}

/// The one space under the chart: a call's card, a stack's list, the price card, or the
/// measure readout. Never two. The composer decides which.
struct ChartDock: View {
    @Bindable var composer: ChartComposer
    let candles: [Candle]
    let timeframe: Timeframe
    let quote: Quote?
    let isStock: Bool

    var body: some View {
        Group {
            switch composer.dock {
            case .none:
                EmptyView()
            case .call:
                if case .call(let handle, _)? = composer.calls.selection,
                   let placed = composer.calls.selectedPlaced(candles: candles, timeframe: timeframe),
                   let record = composer.calls.record(handle) {
                    CallCard(record: record, placed: placed,
                             position: composer.calls.position(candles: candles, timeframe: timeframe),
                             onStep: { composer.calls.step($0, candles: candles, timeframe: timeframe) },
                             onClose: { composer.closeDock() })
                        .accessibilityIdentifier("dock.call")
                }
            case .stack:
                if case .stack(let ids)? = composer.calls.selection {
                    CallStackList(members: composer.calls.stackMembers(ids, candles: candles, timeframe: timeframe),
                                  onPick: { composer.calls.selection = .call(handle: $0.handle, postId: $0.call.postId) },
                                  onClose: { composer.closeDock() })
                        .accessibilityIdentifier("dock.stack")
                }
            case .price:
                PriceActionCard(model: composer.levels, last: quote?.last, visibleRange: composer.viewport?.priceRange)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("dock.price")
            case .measure:
                MeasureReadout(model: composer.levels, candles: candles, timeframe: timeframe, showsCalendar: isStock)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("dock.measure")
            }
        }
        .transition(.opacity)
        // Lane finish: VoiceOver's scrub (two-finger Z) closes the card.
        .accessibilityAction(.escape) { composer.closeDock() }
    }
}

/// The chart alone, edge to edge (lane screen): the chart with its panes, the price in a
/// slim line, the timeframes and a close button. Same gestures; a tapped mark's card sits
/// over the bottom of the chart. The app is portrait-only, so this is "expand", not a turn
/// of the phone.
struct ChartFullScreen: View {
    @Bindable var composer: ChartComposer
    let store: ChartStore
    let quote: Quote?
    let timeframes: [Timeframe]
    @Binding var timeframe: Timeframe
    let pinsHidden: Bool
    let isStock: Bool
    @Environment(\.dismiss) private var dismiss
    /// The candles the read is written from: it follows the chart once the chart has rested.
    @State private var readRange: ClosedRange<Int>?

    private static func bare(_ price: Double) -> String { Format.price(price).replacingOccurrences(of: "$", with: "") }

    var body: some View {
        let candles = store.candles
        // Lane polish: the showpiece. One slim readout line with the way out, the read as one
        // line under it, the chart from edge to edge, and the timeframes at the thumb. A card is
        // a compact overlay on the bottom; the chart has already brought its candle into view above.
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                ZStack(alignment: .leading) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(composer.symbol).font(.mono(.subheadline, weight: .semibold)).foregroundStyle(Palette.text)
                        Text(quote.map { Format.price($0.last) } ?? "–")
                            .font(.mono(.subheadline)).monospacedDigit().foregroundStyle(Palette.text)
                            .contentTransition(.numericText())
                        if let quote { Delta(quote.chgPct) }
                    }
                    .opacity(held == nil ? 1 : 0)
                    .accessibilityHidden(held != nil)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(held.map { Format.candleTime($0.date, timeframe: timeframe) } ?? " ")
                            .font(.mono(.caption)).foregroundStyle(Palette.violet)
                        Text(held.map { "O \(Self.bare($0.o))  H \(Self.bare($0.h))  L \(Self.bare($0.l))  C \(Self.bare($0.c))" } ?? " ")
                            .font(.mono(.caption)).monospacedDigit().foregroundStyle(Palette.text)
                            .minimumScaleFactor(0.6)
                    }
                    .lineLimit(1)
                    .opacity(held == nil ? 0 : 1)
                    .accessibilityHidden(held == nil)
                }
                .animation(Motion.lock, value: held == nil)
                Spacer(minLength: 4)
                Button { dismiss() } label: {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.text)
                        .frame(width: 30, height: 30)
                        .overlay { CutCorner(cut: 6).strokeBorder(Palette.line, lineWidth: 1) }
                        .frame(width: 44, height: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Close the full-screen chart")
                .accessibilityIdentifier("chart.collapse")
            }
            .padding(.horizontal, 16)
            .frame(height: 44)

            ReadStrip(symbol: composer.symbol, timeframe: timeframe, candles: candles,
                      visible: readRange ?? composer.viewport?.visibleIndices, quote: quote,
                      highlight: $composer.readHighlight, compact: true)
                .padding(.horizontal, 16)
                .padding(.bottom, 6)

            // The card lies over the chart's foot and the timeframes, whole (a call always shows
            // its tally); the chart keeps its size under it.
            VStack(spacing: 0) {
                ZStack {
                    if candles.isEmpty {
                        MosaicLoader()
                    } else {
                        ChartStage(composer: composer, store: store, timeframe: timeframe, quote: quote, pinsHidden: pinsHidden)
                            .id(timeframe)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                SectionSwitch(title: "Timeframe", options: timeframes, selection: $timeframe, uppercase: false) { $0.label }
                    .padding(.horizontal, 16)
            }
            .overlay(alignment: .bottom) {
                if composer.dock != .none {
                    ScrollView {
                        ChartDock(composer: composer, candles: candles, timeframe: timeframe, quote: quote, isStock: isStock)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(maxHeight: 360)
                    .fixedSize(horizontal: false, vertical: true)
                    .background(Palette.background.opacity(0.94))
                    .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .task(id: composer.viewport?.visibleIndices) {
            let now = composer.viewport?.visibleIndices
            guard now != readRange else { return }
            if readRange != nil {
                try? await Task.sleep(for: .milliseconds(450))
                while composer.crosshair != nil, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(200)) }
            }
            guard !Task.isCancelled else { return }
            readRange = now
        }
        .background(Palette.background.ignoresSafeArea())
        .animation(Motion.lock, value: composer.dock)
        .onChange(of: composer.calls.selection) { composer.sync() }
        .onChange(of: composer.levels.press) { composer.sync() }
        .onChange(of: composer.levels.measure) { composer.sync() }
    }

    private var held: Candle? {
        guard let i = composer.crosshair?.index, store.candles.indices.contains(i) else { return nil }
        return store.candles[i]
    }
}
