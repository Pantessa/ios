import Foundation
import Observation
import SwiftUI

/// One line of the studies legend: "MA 20 · 1,641.20".
struct StudyLegendItem: Identifiable, Equatable {
    let id: StudyKind
    let name: String
    let color: Color
    /// The value at the candle, or "–" when there is none yet.
    let value: String
    /// Why there is no value, in plain words ("needs 200 candles, has 180"); nil when there is one.
    let note: String?

    /// "MA 20 · 1,641.20", or "MA 200 · needs 200 candles, has 180".
    var text: String { name + " · " + (note ?? value) }
}

/// Which studies are on (lane studies). Per app, not per symbol: a person who likes the 50
/// average likes it on every chart. Saved in UserDefaults. Hands the engine its layers and
/// panes, and the screen its legend.
///
/// Mount (screen lane):
/// ```swift
/// @State private var studies = StudySet()
/// ChartCanvas(candles: c, timeframe: tf, viewport: $vp,
///             layers: studies.layers(timeframe: tf),
///             panes: studies.panes(timeframe: tf, unit: symbol), crosshair: $xh)
/// StudyLegend(items: studies.legend(candles: c, index: xh?.index, timeframe: tf, unit: symbol))
/// StudyChips(studies: studies, timeframe: tf)
/// ```
@MainActor
@Observable
final class StudySet {
    /// The studies switched on. Saved on every change.
    var on: Set<StudyKind> {
        didSet { if on != oldValue { save() } }
    }

    static let defaultOn: Set<StudyKind> = [.vol, .ma20, .ma50]
    /// Not "studies": that name is the `-studies` launch argument's.
    static let storageKey = "chart.studies.on"

    @ObservationIgnored private let defaults: UserDefaults
    // The layer and pane objects live as long as the set, so their computed series are cached
    // across frames and redraws.
    @ObservationIgnored private let ma20 = MovingAverageLayer(period: 20)
    @ObservationIgnored private let ma50 = MovingAverageLayer(period: 50)
    @ObservationIgnored private let ma200 = MovingAverageLayer(period: 200)
    @ObservationIgnored private let vwap = VWAPLayer()
    @ObservationIgnored private let rsi = RSIPane()
    @ObservationIgnored private var volume: [String: VolumeStudyPane] = [:]

    /// - Parameter override: a set that wins over the saved one and is not saved (the debug
    ///   `-studies` argument). By default, in Debug builds, that argument.
    init(defaults: UserDefaults = .standard, override: Set<StudyKind>? = StudySet.launchOverride) {
        self.defaults = defaults
        if let override {
            on = override
        } else if let saved = defaults.string(forKey: Self.storageKey) {
            on = StudyKind.parse(saved)
        } else {
            on = Self.defaultOn
        }
    }

    nonisolated static var launchOverride: Set<StudyKind>? {
        #if DEBUG
        return DebugLaunch.studies
        #else
        return nil
        #endif
    }

    func isOn(_ kind: StudyKind) -> Bool { on.contains(kind) }

    func toggle(_ kind: StudyKind) {
        if on.contains(kind) { on.remove(kind) } else { on.insert(kind) }
    }

    /// The studies a chip row shows on this timeframe (VWAP is not offered on daily candles).
    func offered(on timeframe: Timeframe) -> [StudyKind] {
        StudyKind.allCases.filter { $0.isOffered(on: timeframe) }
    }

    /// Active and offered, in the fixed order of `StudyKind.allCases`.
    func active(on timeframe: Timeframe) -> [StudyKind] {
        offered(on: timeframe).filter(on.contains)
    }

    func layers(timeframe: Timeframe) -> [any ChartLayer] {
        active(on: timeframe).compactMap { kind -> (any ChartLayer)? in
            switch kind {
            case .ma20: return ma20
            case .ma50: return ma50
            case .ma200: return ma200
            case .vwap: return vwap
            case .vol, .rsi: return nil
            }
        }
    }

    /// Volume first, then RSI. `unit` is what the feed's volume counts (the base symbol).
    func panes(timeframe: Timeframe, unit: String) -> [any ChartPane] {
        active(on: timeframe).compactMap { kind -> (any ChartPane)? in
            switch kind {
            case .vol: return volumePane(unit: unit)
            case .rsi: return rsi
            default: return nil
            }
        }
    }

    private func volumePane(unit: String) -> VolumeStudyPane {
        if let pane = volume[unit] { return pane }
        let pane = VolumeStudyPane(unit: unit)
        volume[unit] = pane
        return pane
    }

    /// The legend for the candle under the crosshair, or the latest one when `index` is nil.
    func legend(candles: [Candle], index: Int?, timeframe: Timeframe, unit: String) -> [StudyLegendItem] {
        guard !candles.isEmpty else { return [] }
        let i = min(max(index ?? candles.count - 1, 0), candles.count - 1)
        return active(on: timeframe).map { kind in
            Self.item(kind, at: i, candles: candles, unit: unit, series: series(kind, candles))
        }
    }

    private func series(_ kind: StudyKind, _ candles: [Candle]) -> [Double?] {
        switch kind {
        case .ma20: return ma20.series(candles)
        case .ma50: return ma50.series(candles)
        case .ma200: return ma200.series(candles)
        case .vwap: return vwap.series(candles)
        case .rsi: return rsi.series(candles)
        case .vol: return candles.map { Optional($0.v) }
        }
    }

    /// Pure: one legend line from a computed series.
    nonisolated static func item(_ kind: StudyKind, at i: Int, candles: [Candle], unit: String, series: [Double?]) -> StudyLegendItem {
        let v = series.indices.contains(i) ? series[i] : nil
        let value: String
        switch kind {
        case .vol: value = StudyFormat.volume(v) + (unit.isEmpty ? "" : " " + unit)
        case .rsi: value = StudyFormat.oscillator(v)
        default: value = StudyFormat.level(v)
        }
        var note: String?
        if v == nil {
            if let p = kind.period, candles.count < (kind == .rsi ? p + 1 : p) {
                note = "needs \(kind == .rsi ? p + 1 : p) candles, has \(candles.count)"
            } else if kind == .vwap {
                note = "starts at 00:00 UTC"
            }
        }
        return StudyLegendItem(id: kind, name: kind.legendName, color: kind.color, value: value, note: note)
    }

    private func save() {
        defaults.set(StudyKind.serialize(on), forKey: Self.storageKey)
    }
}
