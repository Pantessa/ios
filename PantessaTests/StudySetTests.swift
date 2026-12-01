import Foundation
import SwiftUI
import Testing
@testable import Pantessa

@MainActor
@Suite struct StudySetTests {
    private func freshDefaults() -> UserDefaults {
        let name = "studies-test-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    @Test func defaultIsVolumeAndTwoAverages() {
        let set = StudySet(defaults: freshDefaults(), override: nil)
        #expect(set.on == [.vol, .ma20, .ma50])
        #expect(set.layers(timeframe: .h1).map(\.id) == ["study.ma20", "study.ma50"])
        #expect(set.panes(timeframe: .h1, unit: "ETH").map(\.id) == ["study.vol"])
    }

    @Test func choicePersistsPerApp() {
        let d = freshDefaults()
        let a = StudySet(defaults: d, override: nil)
        a.toggle(.rsi)
        a.toggle(.ma20)
        #expect(d.string(forKey: StudySet.storageKey) == "ma50,vol,rsi")
        let b = StudySet(defaults: d, override: nil)
        #expect(b.on == [.ma50, .vol, .rsi])
        #expect(b.panes(timeframe: .d1, unit: "AAPL").map(\.id) == ["study.vol", "study.rsi"])
    }

    @Test func overrideWinsAndIsNotSaved() {
        let d = freshDefaults()
        let set = StudySet(defaults: d, override: [.vwap, .ma200])
        #expect(set.on == [.vwap, .ma200])
        #expect(d.string(forKey: StudySet.storageKey) == nil)
    }

    @Test func vwapNotOfferedOnDaily() {
        let set = StudySet(defaults: freshDefaults(), override: Set(StudyKind.allCases))
        #expect(!set.offered(on: .d1).contains(.vwap))
        #expect(set.offered(on: .h1).contains(.vwap))
        #expect(set.layers(timeframe: .d1).map(\.id) == ["study.ma20", "study.ma50", "study.ma200"])
        #expect(set.layers(timeframe: .m15).map(\.id) == ["study.ma20", "study.ma50", "study.ma200", "study.vwap"])
    }

    @Test func parseAndSerialize() {
        #expect(StudyKind.parse("ma20, MA50,vol,bogus") == [.ma20, .ma50, .vol])
        #expect(StudyKind.serialize([.rsi, .ma20]) == "ma20,rsi")
        #expect(StudyKind.parse("") == [])
    }

    @Test func legendForCandleAndLatest() {
        // closes 10 11 12 11 13 14 13 15; MA 3 isn't a study, so check MA 20 needs-data note and VOL.
        let cs = StudyMathTests.candles()
        let set = StudySet(defaults: freshDefaults(), override: [.ma20, .vol])
        let latest = set.legend(candles: cs, index: nil, timeframe: .h1, unit: "ETH")
        #expect(latest.map(\.text) == ["MA 20 · needs 20 candles, has 8", "VOL · 400 ETH"])
        let at1 = set.legend(candles: cs, index: 1, timeframe: .h1, unit: "ETH")
        #expect(at1.last?.text == "VOL · 200 ETH")
    }

    @Test func legendItemValues() {
        let cs = StudyMathTests.candles()
        // MA value formatting: price decimals, no dollar sign.
        let ma = StudySet.item(.ma20, at: 0, candles: cs, unit: "", series: [1641.2])
        #expect(ma.text == "MA 20 · 1,641.20")
        let rsi = StudySet.item(.rsi, at: 0, candles: cs, unit: "", series: [43.21])
        #expect(rsi.text == "RSI 14 · 43.2")
        let vwap = StudySet.item(.vwap, at: 0, candles: cs, unit: "", series: [nil])
        #expect(vwap.text == "VWAP UTC DAY · starts at 00:00 UTC")
    }

    @Test func formats() {
        #expect(StudyFormat.volume(2_611) == "2.6K")
        #expect(StudyFormat.volume(22_683_910) == "22.7M")
        #expect(StudyFormat.volume(2.475) == "2.48")
        #expect(StudyFormat.volume(813.4) == "813")
        #expect(StudyFormat.level(0.004512) == "0.004512")
        #expect(StudyFormat.level(nil) == "–")
        #expect(StudyFormat.oscillator(.nan) == "–")
    }

    @Test func paneReadouts() {
        let cs = StudyMathTests.candles()
        #expect(VolumeStudyPane(unit: "ETH").readout(at: 7, candles: cs) == "400 ETH")
        #expect(VolumeStudyPane(unit: "").readout(at: 99, candles: cs) == nil)
        // RSI 3 at i3 = 66.6667 (worked out in StudyMathTests).
        #expect(RSIPane(period: 3).readout(at: 3, candles: cs) == "66.7")
        #expect(RSIPane(period: 3).readout(at: 0, candles: cs) == "–")
    }

    @Test func paneScales() {
        let rect = CGRect(x: 0, y: 100, width: 300, height: 66)
        #expect(RSIPane.y(0, rect: rect) == 163)        // bottom − 3
        #expect(RSIPane.y(100, rect: rect) == 103)      // top + 3
        #expect(RSIPane.y(50, rect: rect) == 133)
        #expect(RSIPane.y(140, rect: rect) == 103)      // clamped
        #expect(VolumeStudyPane.y(0, peak: 10, rect: rect) == 166)
        #expect(VolumeStudyPane.y(10, peak: 10, rect: rect) == 104) // top + 4 of air
        #expect(VolumeStudyPane.y(5, peak: 0, rect: rect) == 166)   // no peak: flat
    }

    // MARK: The extent-clamping rule

    @Test func extentNearCandlesWidensFully() {
        // candles 100...110 (span 10); band 97.5...112.5. Values 99...111 are inside it.
        #expect(StudyExtent.clamp(values: [99, 105, 111], candleLow: 100, candleHigh: 110) == 99...111)
    }

    @Test func extentFarAwayIsClampedOrNil() {
        // A 200 average at 140...150 over candles 100...110: wholly above 112.5, asks for nothing.
        #expect(StudyExtent.clamp(values: [140, 150], candleLow: 100, candleHigh: 110) == nil)
        // Straddling: 90...130 is clamped to the band 97.5...112.5.
        #expect(StudyExtent.clamp(values: [90, 130], candleLow: 100, candleHigh: 110) == 97.5...112.5)
        #expect(StudyExtent.clamp(values: [], candleLow: 100, candleHigh: 110) == nil)
        #expect(StudyExtent.clamp(values: [.nan, .infinity], candleLow: 100, candleHigh: 110) == nil)
    }

    @Test func extentOnFlatCandles() {
        // Flat at 100: span = 0.1% of 100 = 0.1, band 99.975...100.025.
        let r = StudyExtent.clamp(values: [99, 101], candleLow: 100, candleHigh: 100)!
        #expect(abs(r.lowerBound - 99.975) < 1e-9 && abs(r.upperBound - 100.025) < 1e-9)
    }

    @Test func layerExtentUsesVisibleSlice() {
        // closes ...; candles 5...7 (h 14.5, 14.1, 15.6; l 12.8, 12.5, 13) → band 12.5−.775 ... 15.6+.775
        // EMA 3 there is 13, 13, 14: all inside, so the extent is 13...14.
        let layer = MovingAverageLayer(period: 3, kind: .exponential)
        #expect(layer.priceExtent(candles: StudyMathTests.candles(), visible: 5...7) == 13...14)
        #expect(layer.priceExtent(candles: StudyMathTests.candles(), visible: 0...1) == nil) // no values yet
        #expect(layer.id == "study.ema3")
    }
}
