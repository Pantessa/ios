import Foundation

/// Number and date formatting shared by every screen. Pure, so the tests pin it.
enum Format {
    private static let locale = Locale(identifier: "en_US")

    /// A price in dollars. Decimals follow the size of the number so a $0.000008
    /// token and a $60,000 coin both read cleanly.
    static func price(_ value: Double) -> String {
        guard value.isFinite else { return "–" }
        return "$" + number(value, decimals: priceDecimals(value))
    }

    /// A market's price at the decimals its venue prints it: Coinbase's own price step when
    /// Coinbase lists the market ("$3.9767" for UNI, "$0.14253" for DOGE), else the size rule.
    static func price(_ value: Double, symbol: String?) -> String {
        guard value.isFinite else { return "–" }
        return "$" + number(value, decimals: priceDecimals(value, symbol: symbol))
    }

    /// The decimals `price(_:symbol:)` gives this market.
    static func priceDecimals(_ value: Double, symbol: String?) -> Int {
        PriceTicks.decimals(for: symbol) ?? priceDecimals(value)
    }

    /// How many decimals `price` gives a number of this size.
    static func priceDecimals(_ value: Double) -> Int {
        switch abs(value) {
        case 0: return 2
        case ..<0.0001: return 8
        case ..<0.01: return 6
        case ..<1: return 4
        default: return 2
        }
    }

    /// A signed percentage: "+2.20%", "−1.16%", "0.00%".
    static func percent(_ value: Double) -> String {
        guard value.isFinite else { return "–" }
        let body = number(abs(value), decimals: 2) + "%"
        if abs(value) < 0.005 { return body }
        return (value > 0 ? "+" : "−") + body
    }

    /// A signed dollar change: "+$15.07", "−$4.10". Given the price it stands `beside`, it
    /// keeps that price's decimals, so two cents on a $182 stock read "+$0.02" (never
    /// "+$0.0200") and a move on a $0.000008 token still shows its digits. A change too small
    /// to show at those decimals reads "$0.00", with no sign (the percent beside it does the same).
    /// With a `symbol` Coinbase lists, both numbers take that market's own step.
    static func signedPrice(_ value: Double, beside price: Double? = nil, symbol: String? = nil) -> String {
        guard value.isFinite else { return "–" }
        let decimals = PriceTicks.decimals(for: symbol)
            ?? priceDecimals(price.flatMap { $0.isFinite && $0 != 0 ? $0 : nil } ?? value)
        let body = "$" + number(abs(value), decimals: decimals)
        if abs(value) < 0.5 * pow(10, -Double(decimals)) { return body }
        return (value > 0 ? "+" : "−") + body
    }

    /// Money for earnings and volume: "$215", "$10", "$4.20", "$12.3K".
    static func usd(_ value: Double) -> String {
        guard value.isFinite else { return "–" }
        let magnitude = abs(value)
        if magnitude >= 1_000_000 { return "$" + number(value / 1_000_000, decimals: 2) + "M" }
        if magnitude >= 10_000 { return "$" + number(value / 1_000, decimals: 1) + "K" }
        // Whole dollars read cleaner without ".00"; cents show when there are any.
        if magnitude >= 100 || value == value.rounded() { return "$" + number(value, decimals: 0) }
        return "$" + number(value, decimals: 2)
    }

    /// A compact count: "85", "1.2K".
    static func count(_ value: Int) -> String {
        if value >= 10_000 { return number(Double(value) / 1_000, decimals: 1) + "K" }
        return number(Double(value), decimals: 0)
    }

    /// Volume on a candle: "813.96", "34.2M".
    static func volume(_ value: Double) -> String {
        guard value.isFinite else { return "–" }
        let magnitude = abs(value)
        if magnitude >= 1_000_000_000 { return number(value / 1_000_000_000, decimals: 2) + "B" }
        if magnitude >= 1_000_000 { return number(value / 1_000_000, decimals: 1) + "M" }
        if magnitude >= 10_000 { return number(value / 1_000, decimals: 1) + "K" }
        return number(value, decimals: 2)
    }

    static func number(_ value: Double, decimals: Int) -> String {
        value.formatted(
            .number
                .precision(.fractionLength(decimals))
                .grouping(.automatic)
                .locale(locale)
        )
    }

    /// The share of `part` in `whole` as a whole percentage, or nil when there is no whole.
    static func rate(_ part: Int, of whole: Int) -> String? {
        guard whole > 0 else { return nil }
        let pct = (Double(part) / Double(whole) * 100).rounded()
        return number(pct, decimals: 0) + "%"
    }

    /// "14:32:05" for a just-fetched price.
    static func clock(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .standard, locale: locale, timeZone: .current))
    }

    /// A candle's time label, by how wide the candle is.
    static func candleTime(_ date: Date, timeframe: Timeframe) -> String {
        switch timeframe {
        // Lane qa: one locale for every date the chart prints (numbers were already en_US), in
        // the device's time zone. A comma-decimal, day-month device no longer mixes "30 nov."
        // beside "$1,234.56".
        case .d1:
            return date.formatted(dateStyle.month(.abbreviated).day().year())
        // A week reads as its Monday, a month as itself, both in UTC (`Timeframe.axisCalendar`).
        case .w1:
            return date.formatted(utcStyle.month(.abbreviated).day().year())
        case .mo1:
            return date.formatted(utcStyle.month(.abbreviated).year())
        default:
            return date.formatted(dateStyle.month(.abbreviated).day().hour().minute())
        }
    }

    /// Short axis labels for the chart.
    static func axisTime(_ date: Date, timeframe: Timeframe) -> String {
        switch timeframe {
        case .m1, .m15:
            return date.formatted(dateStyle.hour().minute())
        case .h1, .h4, .d1:
            return date.formatted(dateStyle.month(.abbreviated).day())
        case .w1:
            return date.formatted(utcStyle.month(.abbreviated).day())
        case .mo1:
            return date.formatted(utcStyle.month(.abbreviated).year(.twoDigits))
        }
    }

    /// The en_US calendar style in UTC, for week and month candles.
    private static var utcStyle: Date.FormatStyle {
        Date.FormatStyle(locale: locale, calendar: CandleFold.utc, timeZone: CandleFold.utc.timeZone)
    }

    /// The en_US calendar style in the device's time zone (read each call: the zone can change).
    private static var dateStyle: Date.FormatStyle {
        Date.FormatStyle(locale: locale, timeZone: .current)
    }

    /// "30 Nov 2026" in UTC (a post's day on the call card).
    static func utcDay(_ date: Date) -> String { utcDayFormatter.string(from: date) }

    /// "30 Nov 2026, 14:05 UTC" (a post's time on the call card).
    static func utcWhen(_ date: Date) -> String { utcWhenFormatter.string(from: date) }

    private static let utcDayFormatter: DateFormatter = utcFormatter("d MMM yyyy")
    private static let utcWhenFormatter: DateFormatter = utcFormatter("d MMM yyyy, HH:mm 'UTC'")

    private static func utcFormatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = format
        return f
    }

    /// A price on the chart's axis: no cents once the number is in the thousands.
    static func axisPrice(_ value: Double) -> String {
        guard value.isFinite else { return "–" }
        return abs(value) >= 1000 ? "$" + number(value, decimals: 0) : price(value)
    }

    private static let isoWithFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static let isoDay: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// Parses the three date shapes the site sends: full ISO with or without
    /// fractional seconds, and a bare `yyyy-MM-dd` week start (UTC).
    static func parseDate(_ string: String) -> Date? {
        isoWithFraction.date(from: string) ?? isoPlain.date(from: string) ?? isoDay.date(from: string)
    }

    static func day(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day().year())
    }

    /// A week start shown in UTC, the way the site buckets weeks.
    static func weekLabel(_ date: Date) -> String {
        var style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        style.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return date.formatted(style)
    }
}
