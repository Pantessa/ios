import SwiftUI
import Observation

/// The chart screen's one composer (lane screen, squad ios-chart round 2).
///
/// It holds every piece the round 1 lanes built (the studies, the public calls, the levels
/// and the measure, the read's highlight) beside the viewport and the crosshair, and does
/// three jobs for the screen:
///
/// 1. **One list** of layers, panes and marks for `ChartCanvas` (`compose`).
/// 2. **Routing**: a tapped mark goes to the calls first (`ChartCallsStore.tap` returns false
///    for a mark that is not its own), then to the levels; a deliberate press on a price goes
///    to the levels' card.
/// 3. **One owner of the space under the chart**: nothing, a call's card, a stack's list, the
///    price card, or the measure readout. Opening one closes the others (`sync`).
@MainActor
@Observable
final class ChartComposer {
    /// Lane finish: a finger is on the chart (pan or pinch). Not observed on purpose: written at
    /// the gesture's first frame it would re-render the screen; the read's wait polls it.
    @ObservationIgnored var isTouching = false
    /// What owns the space under the chart.
    enum Dock: Equatable { case none, call, stack, price, measure }

    let symbol: String
    let studies: StudySet
    let calls: ChartCallsStore
    let levels: LevelsModel
    /// Linear or log prices (engine2's setting; saved per app, off by default).
    let scale = ChartScaleSetting()

    /// nil = the engine fits the latest candles.
    var viewport: ChartViewport?
    var crosshair: Crosshair? {
        didSet { if crosshair != oldValue { levels.follow(crosshair); sync() } }
    }
    var readHighlight: ReadHighlight?
    private(set) var dock: Dock = .none

    init(symbol: String, studies: StudySet? = nil, calls: ChartCallsStore? = nil, levels: LevelsModel? = nil) {
        let symbol = symbol.uppercased()
        self.symbol = symbol
        self.studies = studies ?? StudySet()
        self.calls = calls ?? ChartCallsStore.shared(for: symbol)
        self.levels = levels ?? LevelsModel(symbol: symbol, store: LevelStore())
        sync()
    }

    // MARK: What the chart draws

    struct Composition {
        var layers: [any ChartLayer] = []
        var panes: [any ChartPane] = []
        var marks: [ChartMark] = []
        /// The selected call as placed on these candles (the card needs it).
        var selected: PlacedCall?
    }

    /// The candle width the call pins cluster at. The viewport binding carries the engine's
    /// plot once it has fitted; before that, the default count over a guessed plot width.
    func slotWidth(candleCount: Int, fallbackWidth: CGFloat) -> CGFloat {
        let count = viewport?.visibleCount ?? ChartViewport.defaultVisible
        let plot = (viewport?.plot.width).flatMap { $0 > 0 ? $0 : nil } ?? max(fallbackWidth - 60, 10)
        return plot / CGFloat(max(1, min(count, Double(max(candleCount, 1)))))
    }

    /// Everything for one `ChartCanvas`, in drawing order: studies under the candles, the
    /// read's highlight, the levels and the measure, then the people.
    func compose(candles: [Candle], timeframe: Timeframe, last: Double?,
                 showCalls: Bool, fallbackWidth: CGFloat = 390) -> Composition {
        #if DEBUG
        let started = CACurrentMediaTime()
        defer { ComposeTiming.record(CACurrentMediaTime() - started, candles: candles.count) }
        #endif
        var out = Composition()
        out.layers = studies.layers(timeframe: timeframe)
        out.panes = studies.panes(timeframe: timeframe, unit: symbol)
        if readHighlight != nil { out.layers.append(ReadHighlightLayer(highlight: readHighlight)) }
        out.layers += levels.layers(last: last, candleCount: candles.count, viewport: viewport)

        if showCalls, !candles.isEmpty {
            let placed = calls.placed(candles: candles, timeframe: timeframe)
            let width = slotWidth(candleCount: candles.count, fallbackWidth: fallbackWidth)
            // The selected call's flag last, so it draws over a stack on the same candle.
            let pins = CallPlacement.cluster(placed, slotWidth: width, selected: calls.selectedPostId)
                .sorted { a, _ in a.isStack || a.members[0].call.postId != calls.selectedPostId }
            var openStack: String?
            if case .stack(let ids)? = calls.selection { openStack = CallMarkID.stack(ids) }
            out.layers.append(CallPinsLayer(pins: pins, selected: calls.selectedPostId, openStack: openStack))
            out.selected = calls.selectedPlaced(candles: candles, timeframe: timeframe)
            if let selected = out.selected,
               let outcome = CallOutcome.make(for: selected, candles: candles, timeframe: timeframe) {
                out.layers += CallOutcomeLayer.pair(outcome)
            }
            out.marks += pins.map(\.mark)
        } else {
            out.selected = calls.selectedPlaced(candles: candles, timeframe: timeframe)
        }
        out.marks += levels.marks(candleCount: candles.count, viewport: viewport)
        return out
    }

    // MARK: Routing

    /// A tapped flag: the calls first, then the levels.
    func tapMark(_ mark: ChartMark, candleCount: Int) {
        if calls.tap(mark) {
            Haptics.tap()
        } else {
            levels.tapped(mark, candleCount: candleCount)
        }
        sync()
    }

    /// A deliberate press on a price. While a measure is open the finger is placing its
    /// second point, so a long hold does not swap the readout for the card.
    func pressPrice(_ price: Double, index: Int, candles: [Candle], last: Double?) {
        guard levels.measure == nil else { return }
        levels.pressed(price: price, index: index, candles: candles, viewport: viewport, last: last)
        sync()
    }

    /// A level dragged by its flag (the engine reports only draggable marks: the levels').
    func dragMark(_ mark: ChartMark, price: Double, phase: DragPhase, candles: [Candle], last: Double?) {
        levels.dragged(mark, price: price, phase: phase, candles: candles, viewport: viewport, last: last)
        sync()
    }

    /// Two fingers tapped the chart: a measure starts there, and takes the space under the chart.
    func twoFingerTap(index: Int, price: Double) {
        levels.twoFingerTapped(index: index, price: price)
        sync()
    }

    /// The timeframe changed: candle indices mean something else now.
    func timeframeChanged() {
        viewport = nil
        crosshair = nil
        readHighlight = nil
        calls.selection = nil
        levels.timeframeChanged()
        sync()
    }

    /// Closes whatever owns the space under the chart.
    func closeDock() {
        calls.selection = nil
        levels.dismissCard()
        levels.clearMeasure()
        sync()
    }

    /// Older candles were put in front of the series (lane history): what the levels keep as
    /// a candle index moves right by that many. The viewport is NOT touched: the engine
    /// anchors by candle time and moves its own indices, and adding the count here as well
    /// can make the chart jump depending on update order.
    func historyPrepended(_ count: Int) {
        guard count > 0 else { return }
        if var m = levels.measure {
            m.from.index += count
            // Lane qa: while a finger is down the second point follows the crosshair, which the
            // ENGINE shifts by the same count (and writes back) on its next update. Shifting `to`
            // here as well double-shifted it whenever the engine's write came first; taking it
            // from the crosshair is right in either order (tested both ways).
            if crosshair == nil { m.to?.index += count }
            levels.measure = m
            if let crosshair { levels.follow(crosshair) }
        }
        if levels.press != nil { levels.press?.index += count }
        readHighlight = nil
    }

    /// Lane qa: the store took a NEW series in place of the old one (`ChartStore.seriesVersion`:
    /// a reload after the app slept, another feed, a new timeframe), not a poll or a prepend.
    /// Every candle index held here meant a candle of the old series, so the crosshair, an open
    /// measure, the price card and the read's highlight go; a selected call stays only if it is
    /// still on these candles. The first series a composer sees clears nothing.
    func seriesReplaced(version: Int, candles: [Candle], timeframe: Timeframe) {
        defer { seriesSeen = version }
        guard let seen = seriesSeen, seen != version else { return }
        crosshair = nil
        readHighlight = nil
        levels.clearMeasure()
        levels.dismissCard()
        if calls.selection != nil {
            switch calls.selection {
            case .call?: if calls.selectedPlaced(candles: candles, timeframe: timeframe) == nil { calls.selection = nil }
            case .stack(let ids)?: if calls.stackMembers(ids, candles: candles, timeframe: timeframe).isEmpty { calls.selection = nil }
            case nil: break
            }
        }
        sync()
    }

    @ObservationIgnored private var seriesSeen: Int?

    // MARK: One owner under the chart

    private var seen: Set<Dock> = []

    private var open: Set<Dock> {
        var now: Set<Dock> = []
        switch calls.selection {
        case .call?: now.insert(.call)
        case .stack?: now.insert(.stack)
        case nil: break
        }
        if levels.press != nil { now.insert(.price) }
        if levels.measure != nil { now.insert(.measure) }
        return now
    }

    /// Settles who owns the space under the chart. The pieces change their own state (a
    /// stack's row picks a call, the price card starts a measure), so the screen calls this
    /// whenever one of them changes; the one that just opened wins and the rest are closed.
    func sync() {
        let now = open
        let order: [Dock] = [.measure, .price, .call, .stack]
        let fresh = now.subtracting(seen)
        let winner = order.first(where: fresh.contains)
            ?? (now.contains(dock) ? dock : order.first(where: now.contains))
            ?? .none
        if winner != .call, winner != .stack, calls.selection != nil { calls.selection = nil }
        if winner != .price, levels.press != nil { levels.dismissCard() }
        if winner != .measure, levels.measure != nil { levels.clearMeasure() }
        seen = winner == .none ? [] : [winner]
        if dock != winner {
            dock = winner
            // Lane qa: what just opened under the chart is said aloud (VoiceOver), since focus
            // stays on the chart. Each card has its own close button.
            if let words = announcement, UIAccessibility.isVoiceOverRunning {
                UIAccessibility.post(notification: .announcement, argument: words)
            }
        }
    }

    /// What VoiceOver says when the space under the chart changes owner (nil: say nothing).
    var announcement: String? {
        switch dock {
        case .none:
            return nil
        case .call:
            guard case .call(let handle, let postId)? = calls.selection else { return nil }
            let verdict = calls.record(handle)?.calls.first { $0.postId == postId }?.verdict.label
            return "Call by @\(handle)" + (verdict.map { ", \($0)" } ?? "") + ". The card is below the chart."
        case .stack:
            guard case .stack(let ids)? = calls.selection else { return nil }
            return "\(ids.count) calls on this candle, listed below the chart."
        case .price:
            guard let p = levels.press else { return nil }
            return "\(Format.price(p.price, symbol: symbol)). Keep it as a level, measure from it, or trade, below the chart."
        case .measure:
            guard let m = levels.measure else { return nil }
            return "Measuring from \(Format.price(m.from.price, symbol: symbol)). The readout is below the chart."
        }
    }
}

#if DEBUG
/// Lane qa: with `-chartFPS YES`, how long `compose` takes per screen render (it runs in the
/// stage's body: on every viewport publish and crosshair move). One line per 2 s with calls to
/// `tmp/chart-compose.log` in the app's data container.
@MainActor
enum ComposeTiming {
    private static var samples: [Double] = []
    private static var since = CACurrentMediaTime()

    static func record(_ seconds: Double, candles: Int) {
        guard DebugLaunch.chartFPS else { return }
        samples.append(seconds)
        let now = CACurrentMediaTime()
        guard now - since >= 2 else { return }
        let avg = samples.reduce(0, +) / Double(samples.count)
        let line = String(format: "%.3f composes=%d avg=%.3fms max=%.3fms candles=%d\n",
                          now, samples.count, avg * 1000, (samples.max() ?? 0) * 1000, candles)
        samples.removeAll(keepingCapacity: true)
        since = now
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("chart-compose.log")
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close()
        } else {
            try? Data(line.utf8).write(to: url)
        }
    }
}
#endif
