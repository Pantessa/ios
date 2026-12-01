import CoreText
import SwiftUI

// TESSERA type (lane kit). Fraunces 600 for the one display line of a screen,
// Geist for text, Geist Mono for numbers and small capital labels.
//
// The faces are static instances taken from the website's social-card fonts
// (`assets/og-fonts/*.ttf`) and live in `Pantessa/Resources/Fonts/`. Their
// PostScript names do not match their weights (the 600 Fraunces calls itself
// "Fraunces-Regular"), so the names are pinned here. Only 500 and 600 exist:
// `.regular` and lighter map to 500, `.semibold` and heavier to 600. Geist Mono
// has one weight (500). A glyph a face lacks falls back to the system font.

enum KitFonts {
    static let display = "Fraunces-Regular"      // fraunces-600.ttf (weight 600)
    static let uiMedium = "Geist-Medium"         // geist-500.ttf
    static let uiSemibold = "Geist-SemiBold"     // geist-600.ttf
    static let mono = "GeistMono-Regular"        // geist-mono-500.ttf (weight 500)

    static let files = ["fraunces-600", "geist-500", "geist-600", "geist-mono-500"]

    /// Registers the bundled faces once, the first time any kit font is asked for.
    /// Process-scoped, so no Info.plist entry is needed.
    static let registered: Bool = {
        var count = 0
        for name in files {
            guard let url = Bundle.main.url(forResource: name, withExtension: "ttf") else { continue }
            var error: Unmanaged<CFError>?
            if CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) { count += 1 }
        }
        return count == files.count
    }()

    /// Geist weight for a SwiftUI weight. Pure, pinned by tests.
    static func uiName(for weight: Font.Weight) -> String {
        heavy(weight) ? uiSemibold : uiMedium
    }

    static func heavy(_ weight: Font.Weight) -> Bool {
        [.semibold, .bold, .heavy, .black].contains(weight)
    }

    /// The point size Apple uses for each text style at the default (Large) size,
    /// so a custom face starts where the system face would and then scales.
    static func baseSize(_ style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: 34
        case .title: 28
        case .title2: 22
        case .title3: 20
        case .headline: 17
        case .body: 17
        case .callout: 16
        case .subheadline: 15
        case .footnote: 13
        case .caption: 12
        case .caption2: 11
        default: 17
        }
    }
}

extension Font {
    /// Fraunces 600 at `size` points (Large), scaling with Dynamic Type like `.largeTitle`.
    static func display(_ size: CGFloat) -> Font {
        _ = KitFonts.registered
        return .custom(KitFonts.display, size: size, relativeTo: .largeTitle)
    }

    /// Geist in a text style. `.regular` and lighter are Geist 500; `.semibold` and heavier are 600.
    static func ui(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        _ = KitFonts.registered
        return .custom(KitFonts.uiName(for: weight), size: KitFonts.baseSize(style), relativeTo: style)
    }

    /// Geist Mono (500, the one weight) for numbers and small capital labels.
    /// A heavy weight asks for a bolder rendering of the same face.
    static func mono(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        _ = KitFonts.registered
        let font = Font.custom(KitFonts.mono, size: KitFonts.baseSize(style), relativeTo: style)
        return KitFonts.heavy(weight) ? font.weight(.semibold) : font
    }
}
