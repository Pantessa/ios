#if DEBUG
import SwiftUI

// Lane calls (squad ios-chart, 2026-11-30). `-callsDemo YES`: the engine's ChartCanvas over
// real candles with the call pins, the outcome layer, the filter row and the card, as the
// round 2 screen will mount them. Also the reference for that mounting.
//
//   -callsDemo YES -chart ETH -callsTf 4h -chartCalls dcinvestor -chartCall <postId>|hit|miss|stack

struct CallsDemo: View {
    let symbol: String
    @State private var timeframe: Timeframe
    @State private var candles: [Candle] = []
    @State private var viewport: ChartViewport?
    @State private var crosshair: Crosshair?
    @State private var store: ChartCallsStore
    @AppStorage("chartCalls.pinsHidden") private var pinsHidden = false

    init(symbol: String) {
        self.symbol = symbol.uppercased()
        _timeframe = State(initialValue: Timeframe(rawValue: DebugLaunch.callsTimeframe ?? "1d") ?? .d1)
        _store = State(initialValue: ChartCallsStore.shared(for: symbol))
    }

    /// The candle width the pins cluster at: the engine's plot width over the candles across.
    /// The binding is nil (fit latest, the engine's default count) until a gesture ends.
    private func slotWidth(_ width: CGFloat) -> CGFloat {
        let count = viewport?.visibleCount ?? ChartViewport.defaultVisible
        let plotWidth = (viewport?.plot.width).flatMap { $0 > 0 ? $0 : nil } ?? (width - 60)
        return plotWidth / CGFloat(max(1, min(count, Double(max(candles.count, 1)))))
    }

    /// Brings the selected call (and its 30 days) into view by asking the engine for a first index.
    private func reveal(_ placed: PlacedCall?) {
        guard let placed else { return }
        let count = viewport?.visibleCount ?? ChartViewport.defaultVisible
        let first = viewport?.firstIndex ?? Double(candles.count) - count
        let idx = Double(placed.index)
        if idx >= first + 1, idx <= first + count - 4 { return }
        viewport = ChartViewport(firstIndex: idx - count / 4, visibleCount: count, priceRange: 0...1,
                                 plot: viewport?.plot ?? .zero, scale: viewport?.scale ?? .linear, candleCount: candles.count)
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let placed = pinsHidden ? [] : store.placed(candles: candles, timeframe: timeframe)
                // The selected call's flag last, so it draws on top of a stack on the same candle.
                let pins = CallPlacement.cluster(placed, slotWidth: slotWidth(geo.size.width), selected: store.selectedPostId)
                    .sorted { a, _ in a.isStack || a.members[0].call.postId != store.selectedPostId }
                let selected = store.selectedPlaced(candles: candles, timeframe: timeframe)
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("\(symbol) \(timeframe.label)").font(.mono(.headline)).foregroundStyle(Palette.text)
                        Spacer()
                        Text("\(placed.count) calls on \(candles.count) candles · \(pins.count) pins")
                            .font(.mono(.caption)).foregroundStyle(Palette.muted)
                    }
                    .padding(.horizontal, 16)
                    CallsFilterRow(store: store, pinsHidden: $pinsHidden)
                    Group {
                        if DebugLaunch.callsStandIn {
                            CallsStandInCanvas(candles: candles, visible: DebugLaunch.callsVisible ?? 180,
                                               layers: layers(pins: pins, selected: selected),
                                               marks: pins.map(\.mark),
                                               focus: selected?.index ?? store.stackFocus(candles: candles, timeframe: timeframe), viewport: $viewport)
                        } else {
                            ChartCanvas(
                                candles: candles, timeframe: timeframe, viewport: $viewport,
                                layers: layers(pins: pins, selected: selected),
                                marks: pins.map(\.mark), crosshair: $crosshair,
                                onTapMark: { store.tap($0) })
                        }
                    }
                    .frame(height: 340)
                    if let note = store.note(candles: candles, timeframe: timeframe, visible: viewport?.visibleIndices) {
                        CallsNoteView(note: note)
                    }
                    card(selected: selected).padding(.horizontal, 12)
                    Spacer(minLength: 0)
                }
                .padding(.top, 8)
            }
            .background(Palette.background)
            .toolbar(.hidden, for: .navigationBar)
        }
        .task(id: timeframe) { await load() }
        .onChange(of: store.selection) { reveal(store.selectedPlaced(candles: candles, timeframe: timeframe)) }
    }

    private func layers(pins: [CallPin], selected: PlacedCall?) -> [any ChartLayer] {
        var openStack: String?
        if case .stack(let ids)? = store.selection { openStack = CallMarkID.stack(ids) }
        var out: [any ChartLayer] = [CallPinsLayer(pins: pins, selected: store.selectedPostId, openStack: openStack)]
        if let selected, !pinsHidden, let outcome = CallOutcome.make(for: selected, candles: candles, timeframe: timeframe) {
            out += CallOutcomeLayer.pair(outcome)
        }
        return out
    }

    @ViewBuilder private func card(selected: PlacedCall?) -> some View {
        switch store.selection {
        case .call(let handle, _)?:
            if let selected, let record = store.record(handle) {
                CallCard(record: record, placed: selected,
                         position: store.position(candles: candles, timeframe: timeframe),
                         onStep: { store.step($0, candles: candles, timeframe: timeframe) },
                         onClose: { store.selection = nil })
            }
        case .stack(let ids)?:
            CallStackList(members: store.stackMembers(ids, candles: candles, timeframe: timeframe),
                          onPick: { store.selection = .call(handle: $0.handle, postId: $0.call.postId) },
                          onClose: { store.selection = nil })
        case nil:
            EmptyView()
        }
    }

    private func load() async {
        if let response = try? await APIClient.shared.candles(symbol: symbol, timeframe: timeframe) {
            candles = response.candles
        }
        await store.open(prefer: DebugLaunch.chartCalls)
        if let handle = DebugLaunch.chartCalls, !store.chosen.contains(handle) { await store.choose(handle) }
        applyDebugSelection()
    }

    /// `-chartCall <postId>`, or `hit` / `miss` (the latest of each on this chart), or `stack`.
    private func applyDebugSelection() {
        guard let want = DebugLaunch.chartCall, store.selection == nil else { return }
        let placed = store.placed(candles: candles, timeframe: timeframe)
        switch want {
        case "hit", "miss":
            let verdict: CallVerdict = want == "hit" ? .right : .wrong
            if let p = placed.last(where: { $0.call.verdict == verdict }) {
                store.selection = .call(handle: p.handle, postId: p.call.postId)
            }
        case "stack":
            let pins = CallPlacement.cluster(placed, slotWidth: viewport?.slotWidth ?? 5.5)
            if let s = pins.last(where: \.isStack) { store.tap(s.mark) }
        default:
            if let p = placed.first(where: { $0.call.postId == want }) {
                store.selection = .call(handle: p.handle, postId: p.call.postId)
            }
        }
    }
}
#endif

#if DEBUG
/// `-callsStandIn YES`: until the engine's canvas draws, a plain stand-in that draws flat
/// candles and then the given layers through the same `ChartViewport` math, so the pins and
/// the outcome layer can be looked at. Debug only; the screen uses `ChartCanvas`.
struct CallsStandInCanvas: View {
    let candles: [Candle]
    let visible: Double
    let layers: [any ChartLayer]
    var marks: [ChartMark] = []
    /// Keep this candle in view (the selected call), a quarter in from the left.
    var focus: Int?
    @Binding var viewport: ChartViewport?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { ctx, size in
            guard !candles.isEmpty else { return }
            let count = min(visible, Double(candles.count))
            var first = Double(candles.count) - count
            if let focus { first = max(0, min(first, Double(focus) - count / 4)) }
            let range = Int(first)..<min(candles.count, Int(first + count))
            var lo = candles[range].map(\.l).min()!, hi = candles[range].map(\.h).max()!
            for layer in layers {
                if let e = layer.priceExtent(candles: candles, visible: range.lowerBound...(range.upperBound - 1)) {
                    lo = min(lo, e.lowerBound); hi = max(hi, e.upperBound)
                }
            }
            let pad = (hi - lo) * 0.14
            let vp = ChartViewport(firstIndex: first, visibleCount: count, priceRange: (lo - pad)...(hi + pad),
                                   plot: CGRect(x: 8, y: 8, width: size.width - 64, height: size.height - 16),
                                   scale: .linear, candleCount: candles.count)
            let env = ChartEnv(colorScheme: scheme, displayScale: 3, reduceMotion: false)
            for layer in layers where layer.z < 0 { layer.draw(&ctx, viewport: vp, candles: candles, env: env) }
            let w = max(1, vp.slotWidth * 0.7)
            for i in range {
                let c = candles[i]
                let x = vp.x(index: Double(i))
                let ink = c.isUp ? Palette.up : Palette.down
                var wick = Path(); wick.move(to: CGPoint(x: x, y: vp.y(price: c.h))); wick.addLine(to: CGPoint(x: x, y: vp.y(price: c.l)))
                ctx.stroke(wick, with: .color(ink), lineWidth: 1)
                let top = vp.y(price: max(c.o, c.c)), bottom = vp.y(price: min(c.o, c.c))
                ctx.fill(Path(CGRect(x: x - w / 2, y: top, width: w, height: max(1, bottom - top))), with: .color(ink))
            }
            for layer in layers where layer.z >= 0 { layer.draw(&ctx, viewport: vp, candles: candles, env: env) }
            for m in marks { ChartRender.drawMark(&ctx, m, vp) }
            for p in [hi, lo] {
                ctx.draw(Text(Format.price(p)).font(.mono(.caption2)).foregroundStyle(Palette.muted),
                         at: CGPoint(x: size.width - 28, y: vp.y(price: p)))
            }
            DispatchQueue.main.async { if viewport != vp { viewport = vp } }
        }
    }
}
#endif
