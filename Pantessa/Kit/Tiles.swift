import SwiftUI
import UIKit

// TESSERA tiles and motion (lane kit). Tiles fall and lock: square stones drop
// in, overshoot a hair, lock into the grid. Our own mosaic motion, drawn from the
// brand kit's tile (`brand/brand-kit/src/tiles.mjs`): two cut corners, one
// diagonal cut from top-right to bottom-left, lit tone above, shade below.

// MARK: - Motion and haptics

enum Motion {
    /// Reduce Motion is on: tiles simply appear. In a view, prefer
    /// `@Environment(\.accessibilityReduceMotion)`, which also updates live.
    static var reduce: Bool { UIAccessibility.isReduceMotionEnabled }
    /// A tile dropping into place: quick, with a small overshoot.
    static let drop: Animation = .spring(response: 0.34, dampingFraction: 0.68)
    /// The click of a lock: short and hard.
    static let lock: Animation = .easeOut(duration: 0.12)

    /// One tile's fall, in seconds.
    static let dropDuration: Double = 0.34
    /// The whole assembly is spread over this much time before the last drop.
    static let assemblySpread: Double = 0.5
    /// The longest a whole assembly takes (spread + one drop), under 0.9 s.
    static var assemblyDuration: Double { assemblySpread + dropDuration }

    /// The fall curve: 0 at the start, overshoots just past 1, settles at 1.
    /// A back ease-out with a small overshoot (about 6%). Pure, pinned by tests.
    static func fall(_ p: Double) -> Double {
        let t = min(max(p, 0), 1) - 1
        let s = 1.1
        return 1 + (s + 1) * t * t * t + s * t * t
    }
}

enum Haptics {
    /// A tile locking: light and crisp. At most a few per assembly.
    static func lock() {
        Task { @MainActor in UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.55) }
    }
    /// A tap on a tile or a picked state.
    static func tap() {
        Task { @MainActor in UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    }
    /// Something finished: a phone connected, a mosaic complete.
    static func success() {
        Task { @MainActor in UINotificationFeedbackGenerator().notificationOccurred(.success) }
    }
}

// MARK: - The tile

/// The tile's two tones as paths in a square of side `s` at `origin`, per the brand kit.
enum TileGeometry {
    static let corner = 16.0 / 72.0   // each cut corner, as a share of the side
    static let halfCut = 0.045        // each tone stops this short of the diagonal
    static let gap = 0.14             // space between tiles, as a share of the pitch

    static func lit(_ origin: CGPoint, _ s: CGFloat) -> Path {
        let c = s * corner, h = s * halfCut, x = origin.x, y = origin.y
        return Path { p in
            p.move(to: CGPoint(x: x + c, y: y))
            p.addLine(to: CGPoint(x: x + s - h, y: y))
            p.addLine(to: CGPoint(x: x, y: y + s - h))
            p.addLine(to: CGPoint(x: x, y: y + c))
            p.closeSubpath()
        }
    }

    static func shade(_ origin: CGPoint, _ s: CGFloat) -> Path {
        let c = s * corner, h = s * halfCut, x = origin.x, y = origin.y
        return Path { p in
            p.move(to: CGPoint(x: x + s, y: y + h))
            p.addLine(to: CGPoint(x: x + s, y: y + s - c))
            p.addLine(to: CGPoint(x: x + s - c, y: y + s))
            p.addLine(to: CGPoint(x: x + h, y: y + s))
            p.closeSubpath()
        }
    }

    /// Draws one tile. A sweep colour uses its brand shade; any other colour
    /// darkens itself with a flat overlay (no gradient).
    static func draw(_ ctx: inout GraphicsContext, _ color: Color, at origin: CGPoint, size s: CGFloat, opacity: Double = 1) {
        guard opacity > 0 else { return }
        var g = ctx
        g.opacity = opacity
        g.fill(lit(origin, s), with: .color(color))
        let shadePath = shade(origin, s)
        if let shade = Palette.shade(for: color) {
            g.fill(shadePath, with: .color(shade))
        } else {
            g.fill(shadePath, with: .color(color))
            g.fill(shadePath, with: .color(.black.opacity(0.38)))
        }
    }
}

/// One flat square stone with the brand cut. Decoration: no text on a tile.
struct Tile: View {
    let color: Color
    let size: CGFloat

    init(_ color: Color, size: CGFloat = 12) {
        self.color = color
        self.size = size
    }

    var body: some View {
        Canvas { ctx, canvas in
            TileGeometry.draw(&ctx, color, at: .zero, size: min(canvas.width, canvas.height))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - The layout (pure)

/// Where each tile of a mosaic sits, its colour and when it drops. Deterministic
/// from the seed, so the same mosaic assembles the same way every time.
struct MosaicLayout: Equatable {
    struct Cell: Equatable {
        let column: Int
        let row: Int
        /// Index into the mosaic's palette.
        let colorIndex: Int
        /// Seconds from the start of the assembly until this tile starts to fall.
        let delay: Double
    }

    let columns: Int
    let rows: Int
    let cells: [Cell]

    init(columns: Int, rows: Int, paletteCount: Int, seed: UInt64) {
        let columns = max(0, columns), rows = max(0, rows)
        self.columns = columns
        self.rows = rows
        let count = max(1, paletteCount)
        let span = Double(max(1, columns + rows - 1))
        let rowStep = rows > 1 ? Motion.assemblySpread * 0.72 / Double(rows - 1) : 0
        let jitter = Motion.assemblySpread * 0.28
        var cells: [Cell] = []
        cells.reserveCapacity(columns * rows)
        for row in 0..<rows {
            for column in 0..<columns {
                let a = MosaicLayout.unit(seed, column, row, 1)
                let b = MosaicLayout.unit(seed, column, row, 2)
                // Colour sweeps along the diagonal (teal top-left to pink bottom-right),
                // nudged a little by the seed so the edges are not ruled lines.
                let along = (Double(column + row) + (a - 0.5) * 1.2) / span
                let colorIndex = min(count - 1, max(0, Int(along * Double(count))))
                // The bottom row locks first; the pile grows upward, each row
                // a little ragged.
                let delay = Double(rows - 1 - row) * rowStep + b * jitter
                cells.append(Cell(column: column, row: row, colorIndex: colorIndex, delay: delay))
            }
        }
        self.cells = cells
    }

    /// Cells in the order they fall (earliest first).
    var dropOrder: [Cell] {
        cells.sorted { ($0.delay, $0.row, $0.column) < ($1.delay, $1.row, $1.column) }
    }

    /// When the last tile has locked.
    var duration: Double {
        (cells.map(\.delay).max() ?? 0) + (cells.isEmpty ? 0 : Motion.dropDuration)
    }

    /// The moments to play a lock haptic: at most `limit`, spread across the assembly.
    func hapticTimes(limit: Int = 3) -> [Double] {
        let order = dropOrder
        guard !order.isEmpty, limit > 0 else { return [] }
        let picks = min(limit, order.count)
        return (0..<picks).map { i in
            let index = picks == 1 ? order.count - 1 : i * (order.count - 1) / (picks - 1)
            return order[index].delay + Motion.dropDuration * 0.62
        }
    }

    /// A stable number in [0, 1) for a cell (SplitMix64 over seed, column, row, salt).
    static func unit(_ seed: UInt64, _ column: Int, _ row: Int, _ salt: UInt64) -> Double {
        var z = seed &* 0x9E37_79B9_7F4A_7C15
        z ^= UInt64(truncatingIfNeeded: column) &* 0xBF58_476D_1CE4_E5B9
        z ^= UInt64(truncatingIfNeeded: row) &* 0x94D0_49BB_1331_11EB
        z ^= salt &* 0xD6E8_FEB8_6659_FD93
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        return Double(z >> 11) / Double(UInt64(1) << 53)
    }
}

// MARK: - The mosaic

/// A grid of tiles that drop in and lock. `assembled` false = empty ground,
/// true = every tile locked; changing it animates between the two. It assembles
/// on first appearance. With Reduce Motion the tiles simply appear or go.
/// Decorative (hidden from VoiceOver); keep it away from prices.
struct MosaicView: View {
    let columns: Int
    let rows: Int
    let palette: [Color]
    let assembled: Bool
    let seed: UInt64

    init(columns: Int, rows: Int, palette: [Color] = Palette.tileSweep, assembled: Bool = true, seed: UInt64 = 1) {
        self.columns = columns
        self.rows = rows
        self.palette = palette.isEmpty ? Palette.tileSweep : palette
        self.assembled = assembled
        self.seed = seed
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// What is on screen when no animation runs.
    @State private var shown = false
    /// The running transition: its start and whether it assembles or clears.
    @State private var run: (start: Date, assembling: Bool)?
    @State private var generation = 0

    private var layout: MosaicLayout {
        MosaicLayout(columns: columns, rows: rows, paletteCount: palette.count, seed: seed)
    }

    var body: some View {
        let layout = layout
        TimelineView(.animation(paused: run == nil)) { timeline in
            Canvas { ctx, size in
                draw(&ctx, size: size, layout: layout, now: timeline.date)
            }
        }
        .aspectRatio(CGFloat(max(columns, 1)) / CGFloat(max(rows, 1)), contentMode: .fit)
        .accessibilityHidden(true)
        .onAppear { transition(to: assembled) }
        .onChange(of: assembled) { _, target in transition(to: target) }
        .onChange(of: seed) { _, _ in if assembled { shown = false; transition(to: true) } }
        .task(id: generation) { await finish(layout: layout) }
    }

    private func transition(to target: Bool) {
        if reduceMotion {
            run = nil
            shown = target
            return
        }
        guard target != shown || run != nil else { return }
        run = (Date(), target)
        generation += 1
    }

    /// Ends the run when the last tile is down, so the timeline stops ticking,
    /// and plays a few lock haptics on the way.
    private func finish(layout: MosaicLayout) async {
        guard let current = run else { return }
        let start = current.start
        if current.assembling {
            for time in layout.hapticTimes() {
                let wait = time - Date().timeIntervalSince(start)
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                if Task.isCancelled { return }
                Haptics.lock()
            }
        }
        let total = current.assembling ? layout.duration : clearDuration(layout)
        let wait = total - Date().timeIntervalSince(start)
        if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
        if Task.isCancelled { return }
        shown = current.assembling
        run = nil
    }

    private func clearDuration(_ layout: MosaicLayout) -> Double {
        (layout.cells.map(\.delay).max() ?? 0) * 0.4 + 0.22
    }

    private func draw(_ ctx: inout GraphicsContext, size: CGSize, layout: MosaicLayout, now: Date) {
        guard columns > 0, rows > 0 else { return }
        let pitch = min(size.width / CGFloat(columns), size.height / CGFloat(rows))
        let side = pitch * (1 - TileGeometry.gap)
        let x0 = (size.width - pitch * CGFloat(columns)) / 2 + (pitch - side) / 2
        let y0 = (size.height - pitch * CGFloat(rows)) / 2 + (pitch - side) / 2
        let maxDelay = layout.cells.map(\.delay).max() ?? 0
        let elapsed = run.map { now.timeIntervalSince($0.start) }

        for cell in layout.cells {
            var origin = CGPoint(x: x0 + CGFloat(cell.column) * pitch, y: y0 + CGFloat(cell.row) * pitch)
            var opacity = 1.0
            if let elapsed, let run {
                if run.assembling {
                    let p = (elapsed - cell.delay) / Motion.dropDuration
                    if p <= 0 { continue }
                    // Fall from two and a half pitches above, overshoot, lock.
                    origin.y -= CGFloat(1 - Motion.fall(p)) * pitch * 2.5
                    opacity = min(1, p * 4)
                } else {
                    // Clearing: the top goes first, each tile drops out and fades.
                    let p = (elapsed - (maxDelay - cell.delay) * 0.4) / 0.22
                    if p >= 1 { continue }
                    let q = max(0, p)
                    origin.y += CGFloat(q * q) * pitch * 0.8
                    opacity = 1 - q
                }
            } else if !shown {
                continue
            }
            TileGeometry.draw(&ctx, palette[cell.colorIndex % palette.count], at: origin, size: side, opacity: opacity)
        }
    }
}

// MARK: - The loader

/// The loading state, in place of a spinner: a 3 × 3 pile builds tile by tile,
/// holds, clears, and builds again. Runs only while on screen. With Reduce
/// Motion the tiles appear in place, with no fall.
struct MosaicLoader: View {
    let size: CGFloat

    init(size: CGFloat = 44) { self.size = size }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let layout = MosaicLayout(columns: 3, rows: 3, paletteCount: Palette.tileSweep.count, seed: 7)
    private static let order = layout.dropOrder
    static let cycle = 1.5
    private static let step = 0.09

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { ctx, canvas in
                let t = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: Self.cycle)
                let pitch = min(canvas.width, canvas.height) / 3
                let side = pitch * (1 - TileGeometry.gap)
                let fade = t > 1.2 ? max(0, 1 - (t - 1.2) / 0.25) : 1
                for (i, cell) in Self.order.enumerated() {
                    let p = (t - Double(i) * Self.step) / 0.28
                    if p <= 0 { continue }
                    var origin = CGPoint(x: CGFloat(cell.column) * pitch + (pitch - side) / 2,
                                         y: CGFloat(cell.row) * pitch + (pitch - side) / 2)
                    if !reduceMotion { origin.y -= CGFloat(1 - Motion.fall(p)) * pitch * 1.5 }
                    let opacity = (reduceMotion ? 1 : min(1, p * 4)) * fade
                    TileGeometry.draw(&ctx, Palette.tileSweep[cell.colorIndex], at: origin, size: side, opacity: opacity)
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel("Loading")
    }
}
