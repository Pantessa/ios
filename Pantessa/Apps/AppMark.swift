import SwiftUI

/// An app's mark on a flat square: the one look for an app's mark, everywhere it appears
/// (the strip under the prompt and the bar, the Apps list, an app's page, the picker, the
/// Wallet tab's row, an answer that names the apps it used).
///
/// One colour, the text colour: the mark names the app inside a Pantessa screen. It is not
/// decoration, and the palette's colours stay Pantessa's and the market's.
///
/// The drawings are the site's own (`components/protocol-marks.tsx`), path for path. Each
/// file in `Assets.xcassets/Apps` is cropped to a square around its ink and sized by eye
/// (`AppMarkTests` pins the boxes), so a wide mark (Aave, Hyperliquid) and a solid one
/// (NEAR, OpenSea) carry the same weight side by side at 20, 28, 36 and 56 points.
struct AppMark: View {
    let app: WalletApp
    var size: CGFloat = 36
    /// The flat square behind the mark. Off where the mark sits on a fill of its own
    /// (the strip's picked state).
    var plate = true

    /// The share of the square left clear on each side of the drawing's box.
    static let margin: CGFloat = 0.17

    var body: some View {
        Image(app.mark)
            .renderingMode(.template)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .foregroundStyle(Palette.text)
            .padding(size * Self.margin)
            .frame(width: size, height: size)
            .background(plate ? Palette.surfaceRaised : Color.clear)
            .accessibilityHidden(true)
    }
}
