import SwiftUI
import UIKit

// TESSERA tab bar (lane extras). Still the system `TabView` and its bar (safe
// areas, VoiceOver, large-content viewer, the system material all stay); we
// only give it our own glyphs, drawn from the Cut P tile, and Geist labels.
// The picked tab takes the app tint (violet); no glow, no custom background.
//
// Squad ios-seamless: the bar holds two tabs, Markets and Wallet. Links and About moved
// to the left menu, and their glyphs went with them.

enum TabGlyph {
    case markets, wallet

    /// 25 pt template image: the tab bar tints it (muted, or violet when picked).
    /// Picked tabs get the filled version, like SF Symbols' `.fill` variants.
    func image(filled: Bool) -> UIImage {
        let size = CGSize(width: 25, height: 25)
        let image = UIGraphicsImageRenderer(size: size).image { _ in
            UIColor.black.setFill()
            UIColor.black.setStroke()
            switch self {
            case .markets:
                // A 2 x 2 mosaic of cut tiles.
                let side: CGFloat = 9.5, gap: CGFloat = 2.5, origin: CGFloat = 1.5
                for row in 0..<2 {
                    for column in 0..<2 {
                        let rect = CGRect(x: origin + CGFloat(column) * (side + gap),
                                          y: origin + CGFloat(row) * (side + gap),
                                          width: side, height: side)
                        // Unpicked: only the top-left and bottom-right stones are solid.
                        if filled || row == column {
                            Self.cut(rect, cut: 2.6).fill()
                        } else {
                            let path = Self.cut(rect.insetBy(dx: 0.75, dy: 0.75), cut: 2.2)
                            path.lineWidth = 1.5
                            path.stroke()
                        }
                    }
                }
            case .wallet:
                // One wide cut tile with a small square clasp on its right edge: a wallet.
                let body = Self.cut(CGRect(x: 2.0, y: 4.5, width: 21, height: 16), cut: 4.2)
                let clasp = UIBezierPath(rect: CGRect(x: 15.5, y: 10.5, width: 4, height: 4))
                if filled {
                    body.fill()
                    UIGraphicsGetCurrentContext()?.setBlendMode(.clear)
                    clasp.fill()
                } else {
                    body.lineWidth = 1.75
                    body.stroke()
                    clasp.fill()
                }
            }
        }
        return image.withRenderingMode(.alwaysTemplate)
    }

    /// The brand shape: a rectangle with its top-left and bottom-right corners cut.
    static func cut(_ r: CGRect, cut c: CGFloat) -> UIBezierPath {
        let path = UIBezierPath()
        path.move(to: CGPoint(x: r.minX + c, y: r.minY))
        path.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        path.addLine(to: CGPoint(x: r.maxX, y: r.maxY - c))
        path.addLine(to: CGPoint(x: r.maxX - c, y: r.maxY))
        path.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        path.addLine(to: CGPoint(x: r.minX, y: r.minY + c))
        path.close()
        path.lineJoinStyle = .miter
        return path
    }
}

enum TabBarLook {
    /// Geist for the tab labels. Called once, before the bar exists. Keeps the
    /// system's own background (material) and only sets the label font.
    static func apply() {
        _ = KitFonts.registered
        // Inline titles of pushed screens and sheets (a chart's symbol, "Pair with
        // your computer"): Geist, where the system title sits. Tab titles are
        // Fraunces through `screenTitle`.
        if let title = UIFont(name: KitFonts.uiSemibold, size: 17) {
            UINavigationBar.appearance().titleTextAttributes = [.font: UIFontMetrics(forTextStyle: .headline).scaledFont(for: title)]
        }
        applyBarField()
        guard let font = UIFont(name: KitFonts.uiMedium, size: 10) else { return }
        let appearance = UITabBarAppearance()
        appearance.configureWithDefaultBackground()
        for layout in [appearance.stackedLayoutAppearance, appearance.inlineLayoutAppearance, appearance.compactInlineLayoutAppearance] {
            layout.normal.titleTextAttributes[.font] = font
            layout.selected.titleTextAttributes[.font] = font
        }
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }
}

// Squad ios-seamless, lane polish. The one bar on Markets is the system's search field
// (its Cancel, its clear button, its focus, scroll to dismiss and VoiceOver all stay); it
// only wears the kit's field, the one the prompt and an answer type into: a flat surface,
// a hairline, the cut corners. A person types the same sentence into all three.
extension TabBarLook {
    static func applyBarField() {
        // One stretchable image per appearance (an image asset's variants lose their caps).
        for style in [UIUserInterfaceStyle.dark, .light] {
            let traits = UITraitCollection(userInterfaceStyle: style)
            let bar = UISearchBar.appearance(for: traits)
            bar.setSearchFieldBackgroundImage(fieldImage(traits), for: .normal)
            bar.searchTextPositionAdjustment = UIOffset(horizontal: 4, vertical: 0)
        }
    }

    /// The kit's field (`CutCorner(cut: 9)`, surface, hairline) as a stretchable image.
    private static func fieldImage(_ traits: UITraitCollection) -> UIImage {
        let size = CGSize(width: 40, height: 44)
        let image = UIGraphicsImageRenderer(size: size).image { _ in
            let shape = TabGlyph.cut(CGRect(origin: .zero, size: size).insetBy(dx: 0.5, dy: 0.5), cut: 9)
            UIColor(Palette.surface).resolvedColor(with: traits).setFill()
            shape.fill()
            UIColor(Palette.hairline).resolvedColor(with: traits).setStroke()
            shape.lineWidth = 1
            shape.stroke()
        }
        return image.resizableImage(withCapInsets: UIEdgeInsets(top: 14, left: 14, bottom: 14, right: 14), resizingMode: .stretch)
    }
}
