import SwiftUI

// Squad ios-plan, lane card. A plan's steps as a small mosaic: one tile per step, in order,
// on one grid. Pantessa is pan + tessera: every app a tile, one mosaic.
//
//   not sent yet   an outline: the seat the stone will be set in
//   in hand        the stone, violet, lifted a little above its seat
//   landed         the stone set in its seat, green
//   stopped        the seat, outlined in magenta
//
// The tile is the brand's own (`Kit/Tiles.swift`, `TileGeometry`): a square, two cut
// corners, lit tone above the cut and shade below. A tile that carries an app's mark is the
// brand's "app tile": the two tones meet with no gap and the mark is in the ground colour.
// A plain stone (an approval, a wrap) keeps the cut. No text on a tile, ever.

struct PlanMosaic: View {
    struct Piece: Identifiable, Equatable {
        let id: Int
        /// An `AppCatalog` id when the tile carries that app's mark. Nil: a plain stone.
        let app: String?
        let stone: PlanFace.Stone
        /// The one word under the tile: "Allow", "Lend".
        var caption = ""
    }

    let pieces: [Piece]
    var side: CGFloat = PlanMosaic.side

    /// A tile's side at the default text size. One size for every tile, marked or plain.
    static let side: CGFloat = 52
    /// How far a stone in hand is held above its seat.
    static let lift: CGFloat = 7

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // The brand's grid: the space between tiles is 14% of a side.
        HStack(spacing: side * TileGeometry.gap) {
            ForEach(pieces) { piece in
                VStack(spacing: 6) {
                    PlanTile(piece: piece, side: side, lift: reduceMotion ? 0 : Self.lift)
                    if !piece.caption.isEmpty {
                        // Under the tile, never on it. One line, as wide as its tile.
                        Text(piece.caption)
                            .font(.mono(.caption2))
                            .textCase(.uppercase)
                            .tracking(0.4)
                            .foregroundStyle(Palette.label)
                            .lineLimit(1)
                            // "WITHDRAW" is the longest: it is drawn a little smaller
                            // rather than wider than its tile.
                            .minimumScaleFactor(0.6)
                            .frame(width: side, alignment: .center)
                            // The tile cannot grow with the text, so its word stops growing
                            // where it would no longer fit under it. VoiceOver reads the
                            // step's whole title, and the open checks write it in full.
                            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    }
                }
            }
        }
        // Room above for the stone in hand, so the row never changes height.
        .padding(.top, Self.lift)
        .animation(reduceMotion ? nil : Motion.drop, value: pieces)
        .onChange(of: PlanFace.landed(pieces.map(\.stone))) { before, now in
            if now > before { Haptics.lock() }
        }
    }

    static func pieces(_ plan: Plan, phase: PlanPhase) -> [Piece] {
        let stones = PlanFace.stones(steps: plan.steps.count, phase: phase)
        return zip(plan.steps, stones).map { step, stone in
            Piece(id: step.id, app: PlanFace.markedApp(step), stone: stone, caption: PlanFace.caption(step.reading.kind))
        }
    }
}

private struct PlanTile: View {
    let piece: PlanMosaic.Piece
    let side: CGFloat
    let lift: CGFloat

    private var mark: String? { piece.app.flatMap { AppCatalog.app($0)?.mark } }
    private var filled: Bool { piece.stone == .inHand || piece.stone == .landed }

    var body: some View {
        ZStack {
            // A stone out of its seat shows no seat under it: a sliver of outline below a
            // lifted tile would read as a shadow, and nothing here casts one.
            if filled {
                stone
                    .offset(y: piece.stone == .inHand ? -lift : 0)
                    .transition(.opacity)
            } else {
                seat.transition(.opacity)
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }

    /// The outline a stone is set in.
    private var seat: some View {
        let color = piece.stone == .stopped ? Palette.magenta : PlanTileShape.seat
        return ZStack {
            Canvas { ctx, size in
                let s = min(size.width, size.height)
                // The line is drawn half a point inside, so it is never clipped.
                let origin = CGPoint(x: 0.5, y: 0.5)
                if mark == nil {
                    ctx.stroke(TileGeometry.lit(origin, s - 1), with: .color(color), lineWidth: 1)
                    ctx.stroke(TileGeometry.shade(origin, s - 1), with: .color(color), lineWidth: 1)
                } else {
                    ctx.stroke(PlanTileShape.whole(origin, s - 1), with: .color(color), lineWidth: 1)
                }
            }
            if let mark { markImage(mark, Palette.muted) }
        }
    }

    /// The stone itself: violet in hand, green once it has landed.
    private var stone: some View {
        let landed = piece.stone == .landed
        return ZStack {
            Canvas { ctx, size in
                let s = min(size.width, size.height)
                if mark == nil {
                    // Sweep violet has its own brand shade; green darkens itself, flat.
                    TileGeometry.draw(&ctx, landed ? Palette.up : PlanTileShape.inHand, at: .zero, size: s)
                } else {
                    PlanTileShape.drawJoined(&ctx, landed ? Palette.up : PlanTileShape.inHand, size: s)
                }
            }
            if let mark { markImage(mark, Palette.onFill) }
        }
    }

    private func markImage(_ name: String, _ color: Color) -> some View {
        Image(name)
            .renderingMode(.template)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .foregroundStyle(color)
            .padding(side * PlanTileShape.markMargin)
    }
}

/// The app tile's geometry: the kit's tile with its two tones meeting (no gap at the cut).
enum PlanTileShape {
    /// The tile violet of the brand's sweep (`#9466FF`), with its own shade.
    static let inHand = Palette.tileSweep[3]
    /// The outline of a seat: the muted text colour at half strength, flat. The kit's
    /// `line` is drawn for rules between rows and is too faint to carry a shape alone.
    static let seat = Palette.muted.opacity(0.5)
    /// The share of the tile left clear on each side of a mark: the same on every tile.
    static let markMargin: CGFloat = 0.25

    /// The whole tile: a square with its top-left and bottom-right corners cut.
    static func whole(_ origin: CGPoint, _ s: CGFloat) -> Path {
        let c = s * TileGeometry.corner, x = origin.x, y = origin.y
        return Path { p in
            p.move(to: CGPoint(x: x + c, y: y))
            p.addLine(to: CGPoint(x: x + s, y: y))
            p.addLine(to: CGPoint(x: x + s, y: y + s - c))
            p.addLine(to: CGPoint(x: x + s - c, y: y + s))
            p.addLine(to: CGPoint(x: x, y: y + s))
            p.addLine(to: CGPoint(x: x, y: y + c))
            p.closeSubpath()
        }
    }

    /// Below the diagonal, with no gap: the shade of an app tile.
    static func lower(_ origin: CGPoint, _ s: CGFloat) -> Path {
        let c = s * TileGeometry.corner, x = origin.x, y = origin.y
        return Path { p in
            p.move(to: CGPoint(x: x + s, y: y))
            p.addLine(to: CGPoint(x: x + s, y: y + s - c))
            p.addLine(to: CGPoint(x: x + s - c, y: y + s))
            p.addLine(to: CGPoint(x: x, y: y + s))
            p.closeSubpath()
        }
    }

    /// An app tile: lit over the whole stone, the shade laid flat below the diagonal.
    static func drawJoined(_ ctx: inout GraphicsContext, _ color: Color, size s: CGFloat) {
        ctx.fill(whole(.zero, s), with: .color(color))
        let shade = lower(.zero, s)
        if let tone = Palette.shade(for: color) {
            ctx.fill(shade, with: .color(tone))
        } else {
            ctx.fill(shade, with: .color(.black.opacity(0.38)))
        }
    }
}
