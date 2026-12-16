import QuartzCore
import SwiftUI
import UIKit

/// Where everything sits inside the canvas. Pure.
struct ChartLayout: Equatable {
    var size: CGSize
    /// The price pane (candles, layers, marks).
    var plot: CGRect
    /// One strip per `ChartPane`, under the price pane, sharing its x range.
    var panes: [CGRect]
    /// The strip of time labels at the very bottom.
    var timeAxis: CGRect
    var axisWidth: CGFloat
    var fontSize: CGFloat

    static func make(size: CGSize, axisWidth: CGFloat, paneHeights: [CGFloat], fontSize: CGFloat) -> ChartLayout {
        let timeH = ceil(fontSize + 12)
        let top: CGFloat = 8
        let plotW = max(1, size.width - axisWidth)
        // Panes never take more than 45% of the chart.
        let wanted = paneHeights.reduce(0, +)
        let room = max(0, (size.height - timeH - top) * 0.45)
        let k = wanted > room && wanted > 0 ? room / wanted : 1
        let heights = paneHeights.map { floor($0 * k) }
        let plotBottom = size.height - timeH - heights.reduce(0, +)
        let plot = CGRect(x: 0, y: top, width: plotW, height: max(1, plotBottom - top))
        var y = plotBottom
        var panes: [CGRect] = []
        for h in heights {
            panes.append(CGRect(x: 0, y: y, width: plotW, height: h))
            y += h
        }
        return ChartLayout(size: size, plot: plot, panes: panes,
                           timeAxis: CGRect(x: 0, y: y, width: plotW, height: timeH),
                           axisWidth: axisWidth, fontSize: fontSize)
    }
}

/// The crosshair as the engine draws it (the binding carries the public `Crosshair`).
struct CrossState: Equatable {
    var index: Int
    var location: CGPoint
    /// Held still long enough that lifting will report `onPressPrice`.
    var armed: Bool = false
}

/// The live state of one chart: what is on screen, the crosshair, and the motion. Gesture
/// state lives here, not in the screen, so panning redraws only the canvas.
@MainActor
@Observable
final class ChartEngine {
    // Observed: a change redraws the canvas (and only the canvas).
    private(set) var firstIndex: Double = 0
    private(set) var visibleCount: Double = ChartViewport.defaultVisible
    var scale: PriceScale = .linear
    private(set) var cross: CrossState?
    /// Bumped when the series changes shape, so cached axis work is redone.
    private(set) var seriesVersion = 0

    // Not observed.
    @ObservationIgnored var candles: [Candle] = []
    @ObservationIgnored var timeframe: Timeframe = .d1
    @ObservationIgnored var layout = ChartLayout.make(size: CGSize(width: 320, height: 320), axisWidth: 48, paneHeights: [], fontSize: 11) {
        // Lane qa: the plot is known only once the canvas lays out (and changes when a pane
        // comes or goes, or the axis widens). The screen places level flags and clusters call
        // pins from the PUBLISHED viewport's plot, so a plot change must be published, or those
        // stay where the 320 pt placeholder plot put them (level flags parked mid-chart until
        // the first gesture). Deferred: this is set from inside the canvas's body.
        didSet {
            guard started, layout.plot != oldValue.plot, !layoutPublishPending else { return }
            layoutPublishPending = true
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.layoutPublishPending = false
                self.publish()
            }
        }
    }
    @ObservationIgnored private var layoutPublishPending = false
    @ObservationIgnored var layers: [any ChartLayer] = []
    @ObservationIgnored var marks: [ChartMark] = []
    @ObservationIgnored var reduceMotion = false
    /// A live price newer than the last candle's close (the quote), for the last-price line.
    @ObservationIgnored var livePrice: Double?
    /// The day's change from the screen's quote; its sign colours the last-price tag.
    @ObservationIgnored var dayChange: Double?
    /// The decimals the venue prints this market at (`PriceTicks`), for the tags on the price
    /// axis. Nil: the tags follow the grid, as before.
    @ObservationIgnored var priceDecimals: Int? {
        didSet { if priceDecimals != oldValue { axisChars = Self.axisChars(candles, decimals: priceDecimals) } }
    }
    @ObservationIgnored var onPressPrice: ((Double, Int) -> Void)?
    @ObservationIgnored var onTapMark: ((ChartMark) -> Void)?
    @ObservationIgnored var onDragMark: ((ChartMark, Double, DragPhase) -> Void)?
    /// Lane finish: told when the first finger lands on the chart (pan or pinch) and when the last
    /// one lifts (inertia after a pan does not count as a finger). Additive; nil does nothing.
    @ObservationIgnored var onTouching: ((Bool) -> Void)?
    @ObservationIgnored private(set) var touches = 0 {
        didSet { if (oldValue > 0) != (touches > 0) { onTouching?(touches > 0) } }
    }
    var isTouching: Bool { touches > 0 }
    @ObservationIgnored var onTwoFingerTap: ((Int, Double) -> Void)?
    /// Widen the fitted range to include the live price when the latest candles show.
    @ObservationIgnored var includeLastPriceInRange = false
    @ObservationIgnored var writeViewport: (ChartViewport?) -> Void = { _ in }
    @ObservationIgnored var writeCrosshair: (Crosshair?) -> Void = { _ in }
    /// The last viewport this engine wrote to the binding (to tell our writes from the screen's).
    @ObservationIgnored var lastWritten: ChartViewport?
    @ObservationIgnored private(set) var ranks: [ChartAxis.Rank] = []
    @ObservationIgnored private(set) var labels: [String] = []
    @ObservationIgnored private(set) var dayReference: Double?
    @ObservationIgnored private var tickCache: (key: Int, ticks: [ChartAxis.TimeTick])?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var axisChars = 6

    // Motion.
    @ObservationIgnored private var link: DisplayLinkDriver?
    @ObservationIgnored private var velocity: Double = 0          // candles per second
    @ObservationIgnored private var target: (first: Double, count: Double)?
    @ObservationIgnored private var dragStart: Double = 0
    @ObservationIgnored private var pinchStart: (count: Double, anchor: Double) = (60, 0)
    @ObservationIgnored private var crossStart: CGPoint = .zero
    @ObservationIgnored private var crossMoved = false
    @ObservationIgnored private var armTask: Task<Void, Never>?
    @ObservationIgnored private lazy var tick = UISelectionFeedbackGenerator()
    #if DEBUG
    @ObservationIgnored let meter = FrameMeter()
    #endif

    // MARK: The viewport

    var bounds: ClosedRange<Double> {
        ChartViewport.firstIndexBounds(count: candles.count, visibleCount: visibleCount)
    }

    /// The full viewport for the current layout, with the price range fitted to what shows.
    func viewport() -> ChartViewport {
        var v = ChartViewport(firstIndex: firstIndex, visibleCount: visibleCount, priceRange: 0...1,
                              plot: layout.plot, scale: scale, candleCount: candles.count)
        if let frozen = dragging?.viewport, frozen.firstIndex == firstIndex, frozen.visibleCount == visibleCount,
           frozen.plot == layout.plot, frozen.scale == scale {
            v.priceRange = frozen.priceRange
            return v
        }
        if !candles.isEmpty {
            v.priceRange = ChartViewport.fitPrice(candles: candles, visible: v.visibleIndices, layers: layers, scale: scale,
                                                  include: includeLastPriceInRange ? Self.lastInRange(livePrice, candles: candles, visible: v.visibleIndices) : nil)
        }
        return v
    }

    /// The live price, when the latest candle is on screen (else nil: nothing to widen for).
    nonisolated static func lastInRange(_ live: Double?, candles: [Candle], visible: ClosedRange<Int>) -> Double? {
        guard let live, live.isFinite, live > 0, !candles.isEmpty, visible.upperBound >= candles.count - 1 else { return nil }
        return live
    }

    private func set(first: Double, count: Double? = nil) {
        if let count, count != visibleCount { visibleCount = count }
        if first != firstIndex { firstIndex = first }
    }

    func publish() {
        lastPublish = CACurrentMediaTime()
        let v = viewport()
        guard v != lastWritten else { return }
        lastWritten = v
        writeViewport(v)
    }

    /// While a finger or the inertia moves the chart: at most ~8 writes a second, so the
    /// screen's lanes (pin clustering, level tags) follow along without re-rendering every frame.
    @ObservationIgnored private var lastPublish: CFTimeInterval = 0
    private func publishLive() {
        if CACurrentMediaTime() - lastPublish >= 0.12 { publish() }
    }

    // MARK: Data

    /// A new or re-read series. Keeps the view still: pinned to the latest candle if it was,
    /// otherwise on the same candle by time. A new timeframe (or a different series) fits latest.
    func update(candles new: [Candle], timeframe tf: Timeframe, requested: ChartViewport?) {
        let old = candles
        // Called again with what it already has (the viewport's onChange runs it first): nothing to do.
        if started, tf == timeframe, old.count == new.count, old.first?.t == new.first?.t, old.last == new.last { return }
        // The same series re-read: its latest candle is still in it (a rolling window drops the oldest).
        let sameSeries = tf == timeframe && !old.isEmpty && !new.isEmpty
            && ChartViewport.index(ofTime: old[old.count - 1].t, in: new).map { abs(new[$0].t - old[old.count - 1].t) < 1 } == true
        let wasLatest = firstIndex >= bounds.upperBound - 0.5
        let anchorOld = min(max(Int(firstIndex.rounded()), 0), max(old.count - 1, 0))
        let shapeChanged = old.count != new.count || old.first?.t != new.first?.t || old.last?.t != new.last?.t || tf != timeframe
        candles = new
        timeframe = tf
        if shapeChanged {
            ranks = ChartAxis.ranks(new, calendar: tf.axisCalendar)
            labels = ChartAxis.labels(new, ranks: ranks, timeframe: tf, calendar: tf.axisCalendar)
            tickCache = nil
            seriesVersion &+= 1
        }
        dayReference = ChartAxis.dayReference(new, timeframe: tf)
        axisChars = Self.axisChars(new, decimals: priceDecimals)
        if !started || !sameSeries {
            started = !new.isEmpty
            stopMotion()
            clearCross()
            if let requested, requested != lastWritten {
                adopt(requested)
            } else {
                fitLatest(animated: false)
            }
            #if DEBUG
            if started { applyDebugLaunch() }
            #endif
            // Tell the screen what it is looking at from the first frame (after layout).
            if started {
                Task { @MainActor [weak self] in self?.publish() }
            }
            return
        }
        // Older candles arrived at the FRONT (history paging while panning left): every index
        // moves by the same count. Everything held in indices moves with it, so the candles on
        // screen stay put and a pan, a pinch, the inertia and the crosshair carry on untouched.
        let firstBefore = firstIndex
        let shift = Self.prependShift(old: old, new: new)
        if shift != 0 { shiftIndices(by: shift) }
        if wasLatest {
            set(first: bounds.upperBound)
        } else if shift == 0, old.indices.contains(anchorOld), let j = ChartViewport.index(ofTime: old[anchorOld].t, in: new) {
            set(first: firstIndex + Double(j - anchorOld))
        }
        if let c = cross, c.index >= new.count { clearCross() }
        // The indices moved under the screen: tell it now (once, not throttled), so whatever
        // reads the binding (pin clustering, level flags) is not stale until the next gesture.
        if firstIndex != firstBefore || shift != 0 { publish() }
    }

    /// How many candles were added in front of `old` (0 when its first candle is not in `new`
    /// at a later index, e.g. a rolling window or an unrelated series).
    nonisolated static func prependShift(old: [Candle], new: [Candle]) -> Int {
        guard let first = old.first, new.count > old.count,
              let j = ChartViewport.index(ofTime: first.t, in: new), abs(new[j].t - first.t) < 1 else { return 0 }
        return j
    }

    /// Moves every index the engine holds by `n` candles (a prepend).
    func shiftIndices(by n: Int) {
        let d = Double(n)
        firstIndex += d
        dragStart += d
        pinchStart.anchor += d
        if let t = target { target = (t.first + d, t.count) }
        // What we last told the screen, re-based: the screen adds the same count to its binding,
        // and that echo must not be read as a new request (it would stop the inertia).
        if var w = lastWritten {
            w.firstIndex += d
            w.candleCount += n
            lastWritten = w
        }
        if var c = cross {
            c.index += n
            cross = c
            writeCross()
        }
    }

    /// Same place and zoom (the price range and plot follow from those).
    nonisolated static func sameView(_ a: ChartViewport?, _ b: ChartViewport?) -> Bool {
        guard let a, let b else { return a == nil && b == nil }
        return abs(a.firstIndex - b.firstIndex) < 1e-6 && a.visibleCount == b.visibleCount && a.scale == b.scale
    }

    /// The screen set the binding: nil fits the latest candles, a value is shown as given.
    func adopt(_ requested: ChartViewport?) {
        guard !Self.sameView(requested, lastWritten) else { lastWritten = requested; return }
        lastWritten = requested
        stopMotion()
        guard let requested else { fitLatest(animated: !reduceMotion && !candles.isEmpty); return }
        scale = requested.scale
        let count = ChartViewport.clampVisible(requested.visibleCount, count: candles.count)
        let b = ChartViewport.firstIndexBounds(count: candles.count, visibleCount: count)
        set(first: min(max(requested.firstIndex, b.lowerBound), b.upperBound), count: count)
    }

    func fitLatest(animated: Bool) {
        let fit = ChartViewport.fitLatest(count: candles.count, plot: layout.plot, scale: scale)
        if animated && !reduceMotion {
            target = (fit.firstIndex, fit.visibleCount)
            velocity = 0
            startLink()
        } else {
            set(first: fit.firstIndex, count: fit.visibleCount)
        }
    }

    // MARK: Axis width

    /// Characters in the widest tag the series can show (its extremes, one digit finer than
    /// the grid). Fixed per series so the plot never changes width while panning.
    static func axisChars(_ candles: [Candle], decimals: Int? = nil) -> Int {
        guard let hi = candles.map(\.h).max(), let lo = candles.map(\.l).min() else { return 6 }
        let step = ChartAxis.niceStep(span: max(hi - lo, abs(hi) * 0.001), target: 8)
        return max(ChartAxis.tagLabel(hi, step: step, decimals: decimals).count,
                   ChartAxis.tagLabel(lo, step: step, decimals: decimals).count, 4)
    }

    func axisWidth(fontSize: CGFloat) -> CGFloat {
        ceil(CGFloat(axisChars) * ChartRender.charWidth(fontSize) + 14)
    }


    /// Scrolls just enough to show that candle (VoiceOver moving through candles).
    func reveal(index i: Int) {
        let d = Double(i)
        guard d < firstIndex + 1 || d > firstIndex + visibleCount - 2 else { return }
        stopMotion()
        let b = bounds
        set(first: min(max(d - visibleCount / 2, b.lowerBound), b.upperBound))
    }

    // MARK: Time labels (cached per zoom)

    func timeTicks() -> [ChartAxis.TimeTick] {
        let slot = layout.plot.width / CGFloat(max(visibleCount, 1))
        // Quantised so a pinch reuses the work for nearby zooms; labels are stable while panning.
        let key = seriesVersion &* 100_003 &+ Int((slot * 8).rounded()) &* 31 &+ Int(layout.fontSize * 10)
        if let tickCache, tickCache.key == key { return tickCache.ticks }
        let charW = ChartRender.charWidth(layout.fontSize)
        let ticks = ChartAxis.timeTicks(ranks: ranks, labels: labels, slotWidth: slot,
                                        minGap: layout.fontSize * 3.2,
                                        width: { CGFloat($0.count) * charW })
        tickCache = (key, ticks)
        return ticks
    }

    // MARK: Pan

    func panBegan() {
        touches += 1
        stopMotion()
        // The first live write waits one interval: written on the gesture's first frame it
        // re-renders the whole screen exactly when the finger starts (see engine2.md, frames).
        lastPublish = CACurrentMediaTime()
        #if DEBUG
        if DebugLaunch.chartFPS { meter.note("pan") }
        #endif
        dragStart = reduceMotion ? firstIndex : ChartViewport.unRubberBand(firstIndex, bounds: bounds, limit: bandLimit)
    }

    private var bandLimit: Double { max(2, visibleCount * 0.12) }

    func panChanged(translation dx: CGFloat) {
        let slot = Double(layout.plot.width) / max(visibleCount, 1)
        let proposed = dragStart - Double(dx) / slot
        let b = bounds
        set(first: reduceMotion ? min(max(proposed, b.lowerBound), b.upperBound)
                                : ChartViewport.rubberBand(proposed, bounds: b, limit: bandLimit))
        publishLive()
    }

    func panEnded(velocity vx: CGFloat) {
        touches = max(touches - 1, 0)
        let slot = Double(layout.plot.width) / max(visibleCount, 1)
        if reduceMotion {
            let b = bounds
            set(first: min(max(firstIndex, b.lowerBound), b.upperBound))
            publish()
            return
        }
        velocity = -Double(vx) / slot
        target = nil
        startLink()
    }

    // MARK: Pinch

    func pinchBegan(centroid: CGPoint) {
        touches += 1
        stopMotion()
        lastPublish = CACurrentMediaTime()
        #if DEBUG
        if DebugLaunch.chartFPS { meter.note("pinch") }
        #endif
        let v = viewport()
        pinchStart = (visibleCount, v.index(x: centroid.x))
    }

    func pinchChanged(scale k: CGFloat, centroid: CGPoint) {
        guard k > 0 else { return }
        let count = ChartViewport.clampVisible(pinchStart.count / Double(k), count: candles.count)
        let slot = Double(layout.plot.width) / count
        // The candle that was under the fingers stays under them (and follows them sideways).
        let first = pinchStart.anchor + 0.5 - Double(centroid.x - layout.plot.minX) / slot
        let b = ChartViewport.firstIndexBounds(count: candles.count, visibleCount: count)
        set(first: min(max(first, b.lowerBound), b.upperBound), count: count)
        publishLive()
    }

    func pinchEnded() { touches = max(touches - 1, 0); publish() }

    // MARK: Crosshair

    private func candleIndex(atX x: CGFloat) -> Int {
        let i = Int(viewport().index(x: x).rounded())
        return min(max(i, viewport().visibleIndices.lowerBound), max(candles.count - 1, 0))
    }

    func crossBegan(at p: CGPoint) {
        guard !candles.isEmpty else { return }
        stopMotion()
        #if DEBUG
        if DebugLaunch.chartFPS { meter.note("press") }
        #endif
        crossStart = p
        crossMoved = false
        let i = candleIndex(atX: p.x)
        cross = CrossState(index: i, location: p)
        tick.prepare()
        tick.selectionChanged()
        writeCross()
        if onPressPrice != nil {
            armTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(380))
                guard let self, !Task.isCancelled, !self.crossMoved, self.cross != nil else { return }
                self.cross?.armed = true
                UIImpactFeedbackGenerator(style: .medium).impactOccurred(intensity: 0.8)
            }
        }
    }

    func crossChanged(at p: CGPoint) {
        guard var c = cross else { return }
        if hypot(p.x - crossStart.x, p.y - crossStart.y) > 8 {
            crossMoved = true
            c.armed = false
            armTask?.cancel()
        }
        let i = candleIndex(atX: p.x)
        let newCandle = i != c.index
        c.index = i
        c.location = p
        cross = c
        if newCandle {
            tick.selectionChanged()
            tick.prepare()
            writeCross()
        }
    }

    func crossEnded() {
        armTask?.cancel()
        if let c = cross, c.armed, !crossMoved, let onPressPrice, layout.plot.contains(c.location) {
            onPressPrice(viewport().price(y: c.location.y), c.index)
        }
        clearCross()
    }

    /// Shows the crosshair on a candle (accessibility, debug screenshots).
    func showCross(index: Int) {
        guard candles.indices.contains(index) else { return }
        reveal(index: index)
        let v = viewport()
        cross = CrossState(index: index, location: CGPoint(x: v.x(index: Double(index)), y: v.y(price: candles[index].c)))
        writeCross()
    }

    func clearCross() {
        armTask?.cancel()
        guard cross != nil else { return }
        cross = nil
        writeCrosshair(nil)
    }

    private func writeCross() {
        guard let c = cross, candles.indices.contains(c.index) else { return }
        let v = viewport()
        let price = layout.plot.contains(c.location) ? v.price(y: c.location.y) : candles[c.index].c
        writeCrosshair(Crosshair(index: c.index, price: price, location: c.location))
    }

    // MARK: Taps

    /// An edge-anchored mark (a level's axis tag) is pressable only while its price is inside the
    /// plot's vertical range: off range its tag is not drawn, so there is nothing to press.
    nonisolated static func pressable(_ m: ChartMark, center: CGPoint, viewport v: ChartViewport) -> Bool {
        m.anchor != .trailingEdge || (center.y >= v.plot.minY && center.y <= v.plot.maxY)
    }

    /// The mark whose flag (a 44-point target) is under the point, nearest first.
    func mark(at p: CGPoint) -> ChartMark? {
        let v = viewport()
        return zip(marks, ChartRender.flagCenters(marks, viewport: v)).map { ($0, $1) }
            .filter { Self.pressable($0.0, center: $0.1, viewport: v) }
            .filter { abs($0.1.x - p.x) <= 22 && abs($0.1.y - p.y) <= 22 && v.plot.insetBy(dx: -22, dy: -22).contains($0.1) }
            .min { hypot($0.1.x - p.x, $0.1.y - p.y) < hypot($1.1.x - p.x, $1.1.y - p.y) }?.0
    }

    func tapped(at p: CGPoint) {
        if let m = mark(at: p), let onTapMark {
            Haptics.tap()
            onTapMark(m)
        }
    }

    // MARK: Dragging a mark (price only)

    /// A mark the owner made draggable whose 44-point target is under the point.
    func draggableMark(at p: CGPoint) -> ChartMark? {
        guard onDragMark != nil else { return nil }
        let v = viewport()
        return zip(marks, ChartRender.flagCenters(marks, viewport: v)).map { ($0, $1) }
            .filter { $0.0.isDraggable && Self.pressable($0.0, center: $0.1, viewport: v) }
            .filter { abs($0.1.x - p.x) <= 22 && abs($0.1.y - p.y) <= 22 }
            .min { hypot($0.1.x - p.x, $0.1.y - p.y) < hypot($1.1.x - p.x, $1.1.y - p.y) }?.0
    }

    @ObservationIgnored private var dragging: (mark: ChartMark, startY: CGFloat, markY: CGFloat, viewport: ChartViewport)?

    func markDragBegan(at p: CGPoint) -> Bool {
        guard let m = draggableMark(at: p), let onDragMark else { return false }
        stopMotion()
        clearCross()
        // The mapping is frozen for the drag: the level widening the fitted range must not
        // move the scale under the finger.
        let v = viewport()
        dragging = (m, p.y, v.y(price: m.price), v)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        onDragMark(m, m.price, .began)
        return true
    }

    /// The price a drag is at: the mark's own price moved by the finger's vertical travel.
    nonisolated static func dragPrice(viewport v: ChartViewport, markY: CGFloat, startY: CGFloat, fingerY: CGFloat) -> Double {
        let y = min(max(markY + (fingerY - startY), v.plot.minY), v.plot.maxY)
        return v.price(y: y)
    }

    func markDragChanged(at p: CGPoint) {
        guard let d = dragging else { return }
        onDragMark?(d.mark, Self.dragPrice(viewport: d.viewport, markY: d.markY, startY: d.startY, fingerY: p.y), .changed)
    }

    func markDragEnded(at p: CGPoint, cancelled: Bool) {
        guard let d = dragging else { return }
        dragging = nil
        let price = cancelled ? d.mark.price : Self.dragPrice(viewport: d.viewport, markY: d.markY, startY: d.startY, fingerY: p.y)
        onDragMark?(d.mark, price, cancelled ? .cancelled : .ended)
        publish()
    }

    /// While a mark is dragged the price mapping holds still.
    var frozenViewport: ChartViewport? { dragging?.viewport }

    // MARK: Two-finger tap

    func twoFingerTapped(at p: CGPoint) {
        guard let onTwoFingerTap, !candles.isEmpty else { return }
        let v = viewport()
        let i = min(max(Int(v.index(x: p.x).rounded()), 0), candles.count - 1)
        let y = min(max(p.y, v.plot.minY), v.plot.maxY)
        Haptics.tap()
        onTwoFingerTap(i, v.price(y: y))
    }

    func doubleTapped() {
        lastWritten = nil
        fitLatest(animated: true)
        if reduceMotion { publish() }
    }

    // MARK: Motion (inertia, rubber band, animated fit)

    private func startLink() {
        if link == nil { link = DisplayLinkDriver { [weak self] dt in self?.step(dt) } }
        link?.start()
    }

    func stopMotion() {
        link?.stop()
        velocity = 0
        target = nil
    }

    private func step(_ rawDt: Double) {
        let dt = min(rawDt, 1.0 / 30)
        if let t = target {
            // Ease toward the target (double-tap "latest").
            let k = 1 - exp(-dt * 14)
            let f = firstIndex + (t.first - firstIndex) * k
            let c = visibleCount + (t.count - visibleCount) * k
            if abs(f - t.first) < 0.01, abs(c - t.count) < 0.01 {
                set(first: t.first, count: t.count)
                finishMotion()
            } else {
                set(first: f, count: c)
            }
            return
        }
        let b = bounds
        let slot = Double(layout.plot.width) / max(visibleCount, 1)
        var f = firstIndex
        if f < b.lowerBound || f > b.upperBound {
            let edge = f < b.lowerBound ? b.lowerBound : b.upperBound
            let outward = (f - edge) * velocity > 0
            // Past an edge: brake hard, then spring back.
            velocity *= exp(-dt * (outward ? 28 : 10))
            f += velocity * dt
            f += (edge - f) * (1 - exp(-dt * 12))
            if abs(f - edge) * slot < 0.3, abs(velocity) * slot < 20 {
                set(first: edge)
                finishMotion()
                return
            }
        } else {
            // UIScrollView's normal deceleration.
            velocity *= pow(0.998, dt * 1000)
            f += velocity * dt
            if abs(velocity) * slot < 12, f >= b.lowerBound, f <= b.upperBound {
                set(first: f)
                finishMotion()
                return
            }
        }
        set(first: f)
        publishLive()
    }

    private func finishMotion() {
        link?.stop()
        velocity = 0
        target = nil
        publish()
    }

    // MARK: Debug launch

    #if DEBUG
    private func applyDebugLaunch() {
        // BEGIN lane engine (debug launch)
        if let zoom = DebugLaunch.chartZoom {
            let count = ChartViewport.clampVisible(zoom, count: candles.count)
            set(first: ChartViewport.firstIndexBounds(count: candles.count, visibleCount: count).upperBound, count: count)
        }
        if let first = DebugLaunch.chartScrollTo {
            let b = bounds
            set(first: min(max(first, b.lowerBound), b.upperBound))
        }
        if DebugLaunch.chartSyntheticPan { runSyntheticPans() }
        if let i = DebugLaunch.chartCrosshair {
            let index = i < 0 ? candles.count + i : i
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(300))
                self?.showCross(index: index)
            }
        }
        // END lane engine (debug launch)
    }

    /// `-chartSyntheticPan YES`: ten pans driven by a display link inside the app (no touch,
    /// no XCUITest): each 0.6 s of sideways travel and a fling, 1.5 s apart. With `-chartFPS YES`
    /// the log shows whether a gesture's first frame is slow without the test tool.
    @ObservationIgnored private var synthLink: DisplayLinkDriver?
    private func runSyntheticPans() {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            for k in 0..<10 {
                guard let self else { return }
                self.meter.note("synthetic-pan-\(k)")
                self.panBegan()
                var t = 0.0
                let dir: CGFloat = k % 2 == 0 ? 1 : -1
                await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                    var finished = false
                    self.synthLink = DisplayLinkDriver { [weak self] dt in
                        guard let self, !finished else { return }
                        t += dt
                        self.panChanged(translation: dir * CGFloat(t / 0.6) * 160)
                        if t >= 0.6 {
                            finished = true
                            self.synthLink?.stop()
                            self.panEnded(velocity: dir * 400)
                            done.resume()
                        }
                    }
                    self.synthLink?.start()
                }
                try? await Task.sleep(for: .seconds(1.5))
            }
            self?.meter.note("synthetic-done")
        }
    }
    #endif
}

/// A display link that calls back with the frame's duration, without retaining its owner.
final class DisplayLinkDriver: NSObject {
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private let onFrame: (Double) -> Void

    init(onFrame: @escaping (Double) -> Void) { self.onFrame = onFrame }

    func start() {
        guard link == nil else { return }
        last = 0
        let l = CADisplayLink(target: self, selector: #selector(frame(_:)))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        l.add(to: .main, forMode: .common)
        link = l
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func frame(_ l: CADisplayLink) {
        let dt = last == 0 ? l.targetTimestamp - l.timestamp : l.timestamp - last
        last = l.timestamp
        onFrame(max(dt, 1.0 / 240))
    }

    deinit { link?.invalidate() }
}

#if DEBUG
/// Frame timing for `-chartFPS YES`: the display link's frame intervals and how long each
/// canvas draw took. The simulator is not a phone: read the numbers as relative.
final class FrameMeter: NSObject {
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private(set) var intervals: [Double] = []
    private(set) var draws: [Double] = []

    func start() {
        guard link == nil else { return }
        let l = CADisplayLink(target: self, selector: #selector(frame(_:)))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        l.add(to: .main, forMode: .common)
        link = l
    }

    @objc private func frame(_ l: CADisplayLink) {
        if last > 0 {
            push(&intervals, l.timestamp - last)
            windowIntervals.append(l.timestamp - last)
        }
        last = l.timestamp
    }

    /// A line in the log at a gesture's start (to line long frames up with what began).
    func note(_ what: String) {
        let line = String(format: "%.3f note=%@\n", CACurrentMediaTime(), what)
        append(line)
    }

    private func append(_ line: String) {
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("chart-fps.log")
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close()
        } else {
            try? Data(line.utf8).write(to: url)
        }
    }

    func recordDraw(_ seconds: Double) {
        push(&draws, seconds)
        windowDraws.append(seconds)
    }

    // The current half-second window, written to `tmp/chart-fps.log` for runs without eyes.
    private var windowIntervals: [Double] = []
    private var windowDraws: [Double] = []

    func flushWindow() {
        defer { windowIntervals.removeAll(keepingCapacity: true); windowDraws.removeAll(keepingCapacity: true) }
        guard !windowIntervals.isEmpty else { return }
        let avg = windowIntervals.reduce(0, +) / Double(windowIntervals.count)
        let worst = windowIntervals.max() ?? 0
        let d = windowDraws.isEmpty ? 0 : windowDraws.reduce(0, +) / Double(windowDraws.count)
        let line = String(format: "%.3f frames=%d fps=%.1f worst=%.1fms draws=%d draw_avg=%.2fms draw_max=%.2fms\n",
                          CACurrentMediaTime(), windowIntervals.count, 1 / avg, worst * 1000,
                          windowDraws.count, d * 1000, (windowDraws.max() ?? 0) * 1000)
        append(line)
    }

    private func push(_ a: inout [Double], _ v: Double) {
        if a.count >= 120 { a.removeFirst() }
        a.append(v)
    }

    var summary: String {
        guard !intervals.isEmpty else { return "measuring…" }
        let avg = intervals.reduce(0, +) / Double(intervals.count)
        let worst = intervals.max() ?? 0
        let slow = intervals.filter { $0 > avg * 1.5 }.count
        let d = draws.isEmpty ? 0 : draws.reduce(0, +) / Double(draws.count)
        let dmax = draws.max() ?? 0
        return String(format: "%.0f fps  worst %.1f ms  slow %d/%d\ndraw %.2f ms  max %.2f ms",
                      1 / avg, worst * 1000, slow, intervals.count, d * 1000, dmax * 1000)
    }

    deinit { link?.invalidate() }
}
#endif
