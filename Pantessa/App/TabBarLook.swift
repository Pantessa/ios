import SwiftUI
import UIKit

// TESSERA tab bar (lane extras). Still the system `TabView` and its bar (safe
// areas, VoiceOver, large-content viewer, the system material all stay); we
// only give it our own glyphs, drawn from the Cut P tile, and Geist labels.
// The picked tab takes the app tint (violet); no glow, no custom background.

enum TabGlyph {
    case markets, wallet, links, about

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
            case .links:
                // Two cut tiles overlapping on the diagonal: one thing joined to another.
                let back = Self.cut(CGRect(x: 1.75, y: 1.75, width: 13.5, height: 13.5), cut: 3.4)
                back.lineWidth = 1.75
                back.stroke()
                let front = Self.cut(CGRect(x: 9.75, y: 9.75, width: 13.5, height: 13.5), cut: 3.4)
                if filled {
                    front.fill()
                } else {
                    front.lineWidth = 1.75
                    front.stroke()
                }
            case .about:
                // One cut tile with an "i" in it.
                let tile = Self.cut(CGRect(x: 2.5, y: 2.5, width: 20, height: 20), cut: 5)
                if filled {
                    tile.fill()
                    UIGraphicsGetCurrentContext()?.setBlendMode(.clear)
                } else {
                    tile.lineWidth = 1.75
                    tile.stroke()
                }
                UIBezierPath(rect: CGRect(x: 11.25, y: 7.0, width: 2.5, height: 2.5)).fill()
                UIBezierPath(rect: CGRect(x: 11.25, y: 11.0, width: 2.5, height: 7.0)).fill()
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
