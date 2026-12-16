import SwiftUI
import UIKit

/// The handful of studies the chart offers (lane studies). One tap each, never a menu.
enum StudyKind: String, CaseIterable, Identifiable, Codable {
    case ma20, ma50, ma200, vwap, vol, rsi

    var id: String { rawValue }

    /// The chip's label (mono caps).
    var chipLabel: String {
        switch self {
        case .ma20: return "MA 20"
        case .ma50: return "MA 50"
        case .ma200: return "MA 200"
        case .vwap: return "VWAP"
        case .vol: return "VOL"
        case .rsi: return "RSI 14"
        }
    }

    /// What VoiceOver says for the chip.
    var spokenName: String {
        switch self {
        case .ma20: return "20-candle moving average"
        case .ma50: return "50-candle moving average"
        case .ma200: return "200-candle moving average"
        case .vwap: return "Volume-weighted average price, UTC day"
        case .vol: return "Volume"
        case .rsi: return "Relative strength index, 14"
        }
    }

    /// The name in the legend. VWAP says what its session is.
    var legendName: String {
        switch self {
        case .vwap: return "VWAP UTC DAY"
        default: return chipLabel
        }
    }

    var isPane: Bool { self == .vol || self == .rsi }

    /// The period, for the averages.
    var period: Int? {
        switch self {
        case .ma20: return 20
        case .ma50: return 50
        case .ma200: return 200
        case .rsi: return 14
        default: return nil
        }
    }

    /// VWAP anchors to a day, so it means nothing on daily candles: not offered there.
    func isOffered(on timeframe: Timeframe) -> Bool {
        self == .vwap ? timeframe != .d1 && !timeframe.isCalendarFold : true
    }

    /// The line's colour. Averages take the kit's tile sweep (sky, blue, magenta: never the
    /// teal, which reads as market green; never the pink, which reads as red; never the violet,
    /// which is the crosshair's), at reduced strength. Light mode takes the sweep's shade tones
    /// so the lines hold on white. VWAP and RSI are neutral ink. Volume's swatch is neutral too
    /// (its bars take the market colours).
    var color: Color {
        switch self {
        case .ma20: return Self.sweep(0x2AD4FF, light: 0x0B8CC6)
        case .ma50: return Self.sweep(0x5B8CFF, light: 0x2A52D8)
        case .ma200: return Self.sweep(0xFF48C4, light: 0xBD1C8E)
        case .vwap: return Self.ink(dark: 0xC9CCD6, light: 0x3B4152)
        case .vol: return Palette.label
        case .rsi: return Self.ink(dark: 0xE6E8EE, light: 0x202430)
        }
    }

    /// The strength lines are drawn at (the swatch uses the same, so they match).
    static let lineOpacity: Double = 0.82

    /// A hairline, a little thicker for the longer periods.
    var lineWidth: CGFloat {
        switch self {
        case .ma20: return 1
        case .ma50: return 1.3
        case .ma200: return 1.7
        case .vwap: return 1.2
        default: return 1.2
        }
    }

    private static func sweep(_ dark: UInt32, light: UInt32) -> Color { ink(dark: dark, light: light) }

    private static func ink(dark: UInt32, light: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
                           green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }

    /// Parses "ma20,ma50,vol" (the `-studies` launch argument and the saved choice).
    static func parse(_ raw: String) -> Set<StudyKind> {
        Set(raw.split(separator: ",").compactMap { StudyKind(rawValue: $0.trimmingCharacters(in: .whitespaces).lowercased()) })
    }

    static func serialize(_ set: Set<StudyKind>) -> String {
        allCases.filter(set.contains).map(\.rawValue).joined(separator: ",")
    }
}

/// Number text for studies: compact mono, no dollar sign (the axis carries the unit).
enum StudyFormat {
    /// A price-sized value with the decimals `Format.price` would use: "1,641.20", "0.004512".
    static func level(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "–" }
        let s = Format.price(value)
        return s.hasPrefix("$") ? String(s.dropFirst()) : s.replacingOccurrences(of: "$", with: "")
    }

    /// A compact volume: "2.6K", "22.7M", "1.25B", "813", "2.48".
    static func volume(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "–" }
        let m = abs(value)
        if m >= 1_000_000_000 { return Format.number(value / 1_000_000_000, decimals: 2) + "B" }
        if m >= 1_000_000 { return Format.number(value / 1_000_000, decimals: 1) + "M" }
        if m >= 1_000 { return Format.number(value / 1_000, decimals: 1) + "K" }
        if m >= 100 { return Format.number(value, decimals: 0) }
        return Format.number(value, decimals: 2)
    }

    /// RSI to one decimal: "43.2".
    static func oscillator(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "–" }
        return Format.number(value, decimals: 1)
    }
}
