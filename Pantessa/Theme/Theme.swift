import SwiftUI
import UIKit

/// The Split palette (2026-11-19), mirrored from the site's tokens in
/// `app/x402-design.css`. Green and red belong to the market: never use
/// violet or magenta to mean "price went up". Fills are flat, no gradients.
enum Palette {
    static let background = dynamic(light: 0xFDFDFC, dark: 0x000000)
    static let surface = dynamic(light: 0xF3F4F3, dark: 0x0E0E0E)
    static let surfaceRaised = dynamic(light: 0xE8E9E8, dark: 0x181818)
    static let line = dynamic(light: 0xDADCDA, dark: 0x3A3A3A)
    static let text = dynamic(light: 0x101512, dark: 0xFFFFFF)
    static let muted = dynamic(light: 0x535855, dark: 0x9E9E9E)

    /// Brand violet: links and main buttons.
    static let violet = dynamic(light: 0x5B2FD6, dark: 0x9F7AFF)
    /// Hot magenta: emphasis only.
    static let magenta = dynamic(light: 0xC4168C, dark: 0xFF48C4)
    /// Market green: up, buy, done, verified.
    static let up = dynamic(light: 0x0A7350, dark: 0x2AF598)
    /// Market red: down, sell.
    static let down = dynamic(light: 0xB0323A, dark: 0xFF3B47)

    static func change(_ value: Double) -> Color {
        if value > 0 { return up }
        if value < 0 { return down }
        return muted
    }

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

// MARK: - TESSERA tokens (lane kit)

extension Palette {
    /// The hairline of rows, cards and outline buttons. Quieter than `line`.
    static let hairline = dynamic(light: 0xDADCDA, dark: 0x2B2B2B)
    /// Small capital labels (Geist Mono): the brand's quiet blue-grey.
    static let label = dynamic(light: 0x5A6172, dark: 0x7C8499)
    /// Text and marks on a filled violet or tile: the ground colour.
    static let onFill = dynamic(light: 0xFDFDFC, dark: 0x07080D)

    /// The decorative tile colours (the brand kit's sweep, lit tones), teal to
    /// pink. Decoration only: never near a price, never to mean up or down.
    static let tileSweep: [Color] = [0x2CE8C4, 0x2AD4FF, 0x5B8CFF, 0x9466FF, 0xFF48C4, 0xFF5C93].map(fixed)
    /// The shade tone of each sweep colour (below the tile's cut), same order.
    static let tileShade: [Color] = [0x0E9F8C, 0x0B8CC6, 0x2A52D8, 0x5A31CC, 0xBD1C8E, 0xC72A62].map(fixed)
    /// The quiet tile at the edge of a pattern, lit and shade.
    static let tileDim = dynamic(light: 0xE6E7EA, dark: 0x161A25)
    static let tileDimShade = dynamic(light: 0xD9DBE0, dark: 0x0F121B)

    /// The shade tone for a tile colour: the brand pair for a sweep colour, else
    /// nil (the tile darkens its own colour with a flat overlay).
    static func shade(for color: Color) -> Color? {
        if let i = tileSweep.firstIndex(of: color) { return tileShade[i] }
        if color == tileDim { return tileDimShade }
        return nil
    }

    private static func fixed(_ hex: UInt32) -> Color { Color(uiColor: UIColor(hex: hex)) }
}
