import SwiftUI

// The engine contract (squad ios-chart, 2026-11-30). Names and signatures are stable:
// only add, never rename. See squad-ios-chart-2026-11-30/README.md "The engine contract".

enum PriceScale: Equatable { case linear, log }

/// Anything drawn in the price pane, over or under the candles.
protocol ChartLayer {
    var id: String { get }
    /// Below 0 draws under the candles.
    var z: Int { get }
    /// The prices this layer needs on screen for the visible slice (nil = does not widen it).
    func priceExtent(candles: [Candle], visible: ClosedRange<Int>) -> ClosedRange<Double>?
    func draw(_ ctx: inout GraphicsContext, viewport: ChartViewport, candles: [Candle], env: ChartEnv)
}

/// A separate strip under the price pane sharing the x axis (volume, RSI).
protocol ChartPane {
    var id: String { get }
    /// Small caps label, e.g. "VOL", "RSI 14".
    var title: String { get }
    var height: CGFloat { get }
    func draw(_ ctx: inout GraphicsContext, viewport: ChartViewport, rect: CGRect, candles: [Candle], env: ChartEnv)
    /// Shown when the crosshair is on that candle.
    func readout(at index: Int, candles: [Candle]) -> String?
}

/// Lane polish (additive): a layer that also owns something on the price axis, right of the
/// plot (a kept level's price tag). Drawn unclipped after the axis labels, under the last-price tag.
protocol ChartAxisDrawing {
    func drawOnAxis(_ ctx: inout GraphicsContext, viewport: ChartViewport, axisWidth: CGFloat, fontSize: CGFloat, env: ChartEnv)
    /// Lane chart (squad ios-act, additive): the centre of each tag this layer draws on the
    /// axis, so the axis's own price labels step aside instead of showing half behind one.
    func axisTagCenters(viewport: ChartViewport, fontSize: CGFloat) -> [CGFloat]
}

extension ChartAxisDrawing {
    func axisTagCenters(viewport: ChartViewport, fontSize: CGFloat) -> [CGFloat] { [] }
}

struct ChartEnv {
    let colorScheme: ColorScheme
    let displayScale: CGFloat
    let reduceMotion: Bool
}

/// A thing on the chart a person can press (a call pin, a saved level).
/// `kind`: "hit" green, "miss" red, "flat"/"open" neutral, "level" violet.
/// `kind` "stack" is several marks on one spot: a grey flag showing `count`.
struct ChartMark: Identifiable, Equatable {
    let id: String
    let index: Double
    let price: Double
    let kind: String
    /// Above the price (default) or hanging below it (e.g. a bullish call under the candle's low).
    var placement: MarkPlacement = .above
    /// For "stack": how many marks it stands for.
    var count: Int? = nil
    /// The owner lets a person drag this mark up and down (price only); see `ChartCanvas(onDragMark:)`.
    var isDraggable: Bool = false
    /// What the mark is pinned to. `.index` (default): a candle, so it moves with the candles.
    /// `.trailingEdge`: the plot's right edge in points (a level's tag on the price axis), so it
    /// holds still while the candles pan under it; `index` is then ignored (lane finish).
    var anchor: MarkAnchor = .index
}

enum MarkPlacement: Equatable { case above, below }

/// See `ChartMark.anchor`.
enum MarkAnchor: Equatable { case index, trailingEdge }

/// Where a drag on a mark is (`ChartCanvas(onDragMark:)`).
enum DragPhase: Equatable { case began, changed, ended, cancelled }

/// The crosshair while a finger is down.
struct Crosshair: Equatable {
    let index: Int
    let price: Double
    let location: CGPoint
}
