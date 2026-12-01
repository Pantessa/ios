import SwiftUI
import Observation

/// Everything the levels lane adds to one chart, in one object the screen owns:
/// the pressed price (for the action card), the measure tool, the level being moved,
/// and the crossing banner. The screen feeds it presses, the crosshair and live prices,
/// and reads back layers, marks and state. Nothing here builds, signs or sends a trade.
@MainActor
@Observable
final class LevelsModel {
    let symbol: String
    let store: LevelStore

    /// A pressed price waiting for an action (the card).
    struct Press: Equatable {
        /// The price the card offers (snapped when a snap was close).
        var price: Double
        /// What the finger was on, when a snap moved it.
        var pressed: Double?
        var index: Int
        /// The kept level this card is about, if any.
        var level: UUID?
        /// Moving the level with − / +.
        var moving = false
    }

    struct Measure: Equatable {
        var from: MeasurePoint
        var to: MeasurePoint?
    }

    /// A level being dragged by its tag: drawn at `price` until the finger lifts.
    struct Drag: Equatable {
        var id: UUID
        var price: Double
        var snapped: Bool
    }

    var press: Press?
    var measure: Measure?
    private(set) var drag: Drag?
    @ObservationIgnored private lazy var snapTick = UISelectionFeedbackGenerator()
    /// "12 levels is the most…", shown on the card.
    var message: String?
    private(set) var banner: String?
    private(set) var locked: Set<UUID> = []
    private var watch = CrossingWatch()
    private var bannerTask: Task<Void, Never>?

    init(symbol: String, store: LevelStore) {
        self.symbol = symbol.uppercased()
        self.store = store
    }

    var levels: [Level] { store.levels(for: symbol) }

    /// The levels as drawn: a dragged one at its live price.
    var shownLevels: [Level] {
        guard let drag else { return levels }
        return levels.map { var l = $0; if l.id == drag.id { l.price = drag.price }; return l }
    }

    // MARK: What the chart draws

    /// Pass the same `candleCount` and `viewport` as to `marks`, so the tag makes room for the flag.
    func layers(last: Double?, candleCount: Int? = nil, viewport: ChartViewport? = nil) -> [any ChartLayer] {
        // Lane qa: the tag always sits against the axis. `LevelsLayer` steps the tag left of the
        // flag when `fx > tagX - flagGap/2 - 8`, but `marks` puts the flag at exactly
        // `tagX - flagGap/2`, so that test was ALWAYS true and every tag was drawn left of its
        // flag, mid-chart (seen on the real screen at 12 s, not only for an instant). With no
        // flag index the layer keeps the tag at the axis and the flag lands just left of it.
        // Without a viewport there is no flag at all (see `marks`).
        let flag: Double? = nil
        _ = (candleCount, viewport)
        var out: [any ChartLayer] = [LevelsLayer(levels: shownLevels, last: last, editing: drag?.id ?? press?.level, locked: locked, flagIndex: flag)]
        if let measure { out.append(MeasureLayer(from: measure.from, to: measure.to)) }
        return out
    }

    /// One mark per kept level, its flag just left of the level's price tag (the engine gives
    /// a flag a 44 pt target), so a tap on a level opens its card. Without a viewport yet (the
    /// engine publishes one on its first frame) there is no flag: where it would land is not
    /// known, and a guess drew it mid-chart for a frame (lane qa).
    func marks(candleCount: Int, viewport: ChartViewport? = nil) -> [ChartMark] {
        guard let viewport else { return [] }
        let index = LevelsLayer.markIndex(viewport: viewport)
        // Draggable: with `ChartCanvas(onDragMark:)` wired to `dragged(…)`, the tag moves the level.
        // Lane finish: anchored to the plot's right edge in points (the tag on the axis), so the
        // target holds still while the candles pan between viewport publishes.
        return shownLevels.map { ChartMark(id: "level-\($0.id.uuidString)", index: index, price: $0.price, kind: "level",
                                           isDraggable: true, anchor: .trailingEdge) }
    }

    // MARK: Input

    /// A deliberate press on the chart at a price and candle.
    func pressed(price: Double, index: Int, candles: [Candle], viewport: ChartViewport?, last: Double?) {
        message = nil
        if let existing = store.level(near: price, for: symbol) ?? nearbyLevel(price, viewport: viewport) {
            press = Press(price: existing.price, pressed: nil, index: index, level: existing.id)
            Haptics.tap()
            return
        }
        var snapped: Double?
        if let viewport {
            snapped = LevelMath.snap(price: price, candles: candles, visible: viewport.visibleIndices,
                                     visibleRange: viewport.priceRange, last: last)
        }
        press = Press(price: snapped ?? price, pressed: snapped == nil ? nil : price, index: index, level: nil)
        Haptics.tap()
    }

    /// A tap on a level's mark.
    func tapped(_ mark: ChartMark, candleCount: Int) {
        guard mark.kind == "level", let level = levels.first(where: { "level-\($0.id.uuidString)" == mark.id }) else { return }
        message = nil
        press = Press(price: level.price, pressed: nil, index: max(candleCount - 1, 0), level: level.id)
        Haptics.tap()
    }

    /// A press within 8 points of a kept level's line picks that level.
    private func nearbyLevel(_ price: Double, viewport: ChartViewport?) -> Level? {
        guard let viewport else { return nil }
        let y = viewport.y(price: price)
        return levels.min { abs(viewport.y(price: $0.price) - y) < abs(viewport.y(price: $1.price) - y) }
            .flatMap { abs(viewport.y(price: $0.price) - y) <= 8 ? $0 : nil }
    }

    // MARK: Card actions

    func keep() {
        guard let press else { return }
        switch store.add(press.price, for: symbol) {
        case .added(let level):
            Haptics.lock()
            self.press = nil
            _ = level
        case .exists(let level):
            self.press?.level = level.id
        case .atCap:
            message = LevelStore.capMessage
        }
    }

    func usePressedPrice() {
        guard let pressed = press?.pressed else { return }
        press?.price = pressed
        press?.pressed = nil
    }

    func remove() {
        guard let id = press?.level else { return }
        store.remove(id, for: symbol)
        locked.remove(id)
        press = nil
        Haptics.tap()
    }

    func remove(_ id: UUID) {
        store.remove(id, for: symbol)
        locked.remove(id)
        if press?.level == id { press = nil }
    }

    func startMoving() { press?.moving = true }

    /// One step up (+1) or down (−1) on the visible range's round grid.
    func nudge(_ direction: Int, visibleRange: ClosedRange<Double>) {
        guard let id = press?.level, let price = press?.price else { return }
        let next = LevelMath.nudge(price: price, by: direction, visibleRange: visibleRange)
        store.move(id, to: next, for: symbol)
        press?.price = next
        locked.remove(id)
        Haptics.tap()
    }

    /// A level's tag dragged up or down (`ChartCanvas(onDragMark:)`). It snaps like a press,
    /// with a tick on each snap point, shows its price live in the tag, and is stored on lift.
    /// The − / + buttons in the card stay as the accessible way to move a level.
    func dragged(_ mark: ChartMark, price: Double, phase: DragPhase, candles: [Candle],
                 viewport: ChartViewport?, last: Double?) {
        guard mark.kind == "level", let level = levels.first(where: { "level-\($0.id.uuidString)" == mark.id }) else { return }
        switch phase {
        case .began:
            message = nil
            press = nil
            drag = Drag(id: level.id, price: level.price, snapped: false)
            snapTick.prepare()
        case .changed, .ended:
            let target: (price: Double, snapped: Bool)
            if let viewport {
                target = LevelMath.dragTarget(price: price, candles: candles, visible: viewport.visibleIndices,
                                              visibleRange: viewport.priceRange, last: last)
            } else {
                target = (price, false)
            }
            if target.snapped, target.price != drag?.price { snapTick.selectionChanged(); snapTick.prepare() }
            drag = Drag(id: level.id, price: target.price, snapped: target.snapped)
            if phase == .ended {
                store.move(level.id, to: target.price, for: symbol)
                locked.remove(level.id)
                drag = nil
            }
        case .cancelled:
            drag = nil
        }
    }

    func measureFromHere() {
        guard let press else { return }
        measure = Measure(from: MeasurePoint(index: press.index, price: press.price), to: nil)
        self.press = nil
        Haptics.tap()
    }

    /// While measuring, the second point follows the crosshair; when the finger lifts it stays.
    func follow(_ crosshair: Crosshair?) {
        guard measure != nil, let crosshair else { return }
        measure?.to = MeasurePoint(index: crosshair.index, price: crosshair.price)
    }

    func clearMeasure() { measure = nil }

    /// A two-finger tap on the chart (`ChartCanvas(onTwoFingerTap:)`): a measure starts there,
    /// and its second point follows the crosshair like "Measure from here".
    func twoFingerTapped(index: Int, price: Double) {
        press = nil
        message = nil
        measure = Measure(from: MeasurePoint(index: index, price: price), to: nil)
        Haptics.tap()
    }

    func dismissCard() { press = nil; message = nil }

    /// The timeframe changed: candle indices mean something else now.
    func timeframeChanged() {
        measure = nil
        press = nil
    }

    // MARK: Live price

    /// Feed every new live price. A crossing locks the level's tag and says so once.
    func live(_ price: Double) {
        let crossings = watch.update(price: price, levels: levels)
        guard let sentence = CrossingWatch.sentence(symbol: symbol, crossings) else { return }
        for c in crossings { locked.insert(c.level.id) }
        Haptics.lock()
        show(sentence)
    }

    private func show(_ sentence: String) {
        banner = sentence
        bannerTask?.cancel()
        bannerTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            self?.banner = nil
        }
    }

    func dismissBanner() { banner = nil; bannerTask?.cancel() }
}
