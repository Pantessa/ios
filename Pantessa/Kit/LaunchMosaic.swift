import SwiftUI

// TESSERA launch moment (lane kit). A small mosaic assembles around the Cut P,
// then the whole thing fades away. Well under a second, never blocks a tap,
// never delays data (the app's screens load underneath it), skipped with
// Reduce Motion.
//
// Mount once, on the root of the app shell:
//
//     RootView()
//         .launchMosaic()
//
// It removes itself when done. Debug builds skip it with `-skipLaunch YES`.

extension View {
    func launchMosaic() -> some View { modifier(LaunchMosaicModifier()) }
}

private struct LaunchMosaicModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = true

    func body(content: Content) -> some View {
        content.overlay {
            if visible && !reduceMotion && !LaunchMosaic.skipped {
                LaunchMosaic { visible = false }
                    .transition(.opacity)
            }
        }
    }
}

/// The view itself: the system launch screen's Cut P, exactly where iOS left
/// it, with a ring of 16 tiles dropping in around it, bottom row first.
///
/// Round 2 (lane extras): the mark is drawn at the launch image's own size
/// (cut-p.svg is 128 x 128 pt, centred in the safe area like `UILaunchScreen`
/// with `UIImageRespectsSafeAreaInsets`) and is fully visible from the first
/// frame, so the hand-off from iOS's launch screen has no jump and no fade-in.
/// Each tile is its own view placed by position: no mask and no clip, so a
/// tile is never cut at the box edge or where it passes the open middle.
struct LaunchMosaic: View {
    var onFinish: () -> Void = {}

    @State private var dropped = false

    /// One ring cell: 40 pt, so the open 3 x 3 middle (120 pt) holds the
    /// mark's drawn part (x 28-100, y 8-120 of its 128 pt box).
    static let pitch: CGFloat = 40
    static let markSize: CGFloat = 128
    /// Gap between neighbouring tiles.
    static let gap: CGFloat = 4
    /// How far above its slot a tile starts (less than a pitch: a short drop).
    static let fall: CGFloat = 26
    /// Time on screen before the fade. Last tile starts at ~0.3 s and has
    /// locked by ~0.64 s.
    static let hold: Double = 0.68
    static let fadeOut: Double = 0.2

    static var skipped: Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "skipLaunch")
        #else
        return false
        #endif
    }

    /// The outer ring of a 5 x 5 grid, as (column, row).
    static let ring: [(column: Int, row: Int)] = (0..<5).flatMap { row in
        (0..<5).compactMap { column in
            (row == 0 || row == 4 || column == 0 || column == 4) ? (column, row) : nil
        }
    }

    /// When a tile starts to fall: bottom row first, the pile grows upward,
    /// with a small fixed lean across the columns so it reads as stones, not a wipe.
    static func delay(column: Int, row: Int) -> Double {
        Double(4 - row) * 0.06 + Double((column * 3 + row) % 5) * 0.012
    }

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()
            ZStack {
                ForEach(Array(Self.ring.enumerated()), id: \.offset) { index, cell in
                    Tile(Palette.tileSweep[(index * 5 + cell.row) % Palette.tileSweep.count],
                         size: Self.pitch - Self.gap)
                        .position(x: (CGFloat(cell.column) + 0.5) * Self.pitch,
                                  y: (CGFloat(cell.row) + 0.5) * Self.pitch)
                        .offset(y: dropped ? 0 : -Self.fall)
                        .opacity(dropped ? 1 : 0)
                        .animation(Motion.drop.delay(Self.delay(column: cell.column, row: cell.row)), value: dropped)
                }
                Image("CutP")
                    .resizable()
                    .frame(width: Self.markSize, height: Self.markSize)
            }
            .frame(width: Self.pitch * 5, height: Self.pitch * 5)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task {
            dropped = true
            try? await Task.sleep(for: .seconds(Self.hold))
            withAnimation(.easeOut(duration: Self.fadeOut)) { onFinish() }
        }
    }
}
