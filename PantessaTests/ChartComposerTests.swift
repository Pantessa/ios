import CoreGraphics
import Foundation
import Testing
@testable import Pantessa

/// Lane screen (squad ios-chart round 2): the composer's routing and its one-owner rule.
@MainActor
@Suite struct ChartComposerTests {
    private func make() -> ChartComposer {
        let defaults = UserDefaults(suiteName: "composer-tests-\(UUID().uuidString)")!
        let calls = ChartCallsStore(symbol: "ETH", fetchPlotted: { _ in [] }, fetchRecord: { _, _ in throw APIError.offline })
        let levels = LevelsModel(symbol: "ETH", store: LevelStore(defaults: defaults))
        return ChartComposer(symbol: "eth", studies: StudySet(defaults: defaults, override: [.ma20]), calls: calls, levels: levels)
    }

    private var candles: [Candle] {
        (0..<60).map { Candle(t: Double($0) * 3600, o: 1600, h: 1650, l: 1590, c: 1620, v: 10) }
    }

    private let callMark = ChartMark(id: CallMarkID.call(handle: "a", postId: "3"), index: 10, price: 1650, kind: "hit")
    private let stackMark = ChartMark(id: CallMarkID.stack(["1", "2"]), index: 20, price: 1650, kind: "stack")

    @Test func nothingOwnsTheDockAtFirst() {
        #expect(make().dock == .none)
    }

    @Test func aCallMarkGoesToTheCalls() {
        let c = make()
        c.tapMark(callMark, candleCount: 60)
        #expect(c.calls.selection == .call(handle: "a", postId: "3"))
        #expect(c.levels.press == nil)
        #expect(c.dock == .call)
    }

    @Test func aStackMarkOpensTheList() {
        let c = make()
        c.tapMark(stackMark, candleCount: 60)
        #expect(c.dock == .stack)
        // Picking a row of the list is the store's own change; the screen then syncs.
        c.calls.selection = .call(handle: "a", postId: "1")
        c.sync()
        #expect(c.dock == .call)
    }

    @Test func aLevelMarkFallsThroughToTheLevels() {
        let c = make()
        guard case .added(let level) = c.levels.store.add(1700, for: "ETH") else { Issue.record("not added"); return }
        let mark = ChartMark(id: "level-\(level.id.uuidString)", index: 59, price: 1700, kind: "level")
        c.tapMark(mark, candleCount: 60)
        #expect(c.calls.selection == nil)
        #expect(c.levels.press?.level == level.id)
        #expect(c.dock == .price)
    }

    @Test func aMarkNobodyOwnsOpensNothing() {
        let c = make()
        c.tapMark(ChartMark(id: "demo-1", index: 3, price: 1600, kind: "hit"), candleCount: 60)
        #expect(c.dock == .none)
    }

    @Test func pressingAPriceClosesTheCallCard() {
        let c = make()
        c.tapMark(callMark, candleCount: 60)
        c.pressPrice(1644, index: 30, candles: candles, last: 1620)
        #expect(c.dock == .price)
        #expect(c.calls.selection == nil)
        #expect(c.levels.press != nil)
    }

    @Test func tappingACallClosesThePriceCard() {
        let c = make()
        c.pressPrice(1644, index: 30, candles: candles, last: 1620)
        c.tapMark(callMark, candleCount: 60)
        #expect(c.dock == .call)
        #expect(c.levels.press == nil)
    }

    @Test func measuringTakesTheDockAndAPressDoesNotStealIt() {
        let c = make()
        c.pressPrice(1644, index: 30, candles: candles, last: 1620)
        c.levels.measureFromHere()      // the card's own button
        c.sync()
        #expect(c.dock == .measure)
        #expect(c.levels.press == nil)
        c.crosshair = Crosshair(index: 40, price: 1660, location: .zero)
        #expect(c.levels.measure?.to == MeasurePoint(index: 40, price: 1660))
        c.pressPrice(1700, index: 41, candles: candles, last: 1620)
        #expect(c.dock == .measure, "a long hold while measuring keeps the readout")
        #expect(c.levels.press == nil)
        // A call's flag still wins: the newest thing opened owns the space.
        c.tapMark(callMark, candleCount: 60)
        #expect(c.dock == .call)
        #expect(c.levels.measure == nil)
    }

    @Test func twoFingersStartAMeasureAndCloseACard() {
        let c = make()
        c.tapMark(callMark, candleCount: 60)
        c.twoFingerTap(index: 12, price: 1630)
        #expect(c.dock == .measure)
        #expect(c.calls.selection == nil)
        #expect(c.levels.measure?.from == MeasurePoint(index: 12, price: 1630))
    }

    @Test func neverTwoOwners() {
        let c = make()
        // Both set behind the composer's back: one sync leaves exactly one.
        c.calls.selection = .call(handle: "a", postId: "3")
        c.levels.press = .init(price: 1650, index: 3)
        c.levels.measure = .init(from: MeasurePoint(index: 1, price: 1600), to: nil)
        c.sync()
        let open = [c.calls.selection != nil, c.levels.press != nil, c.levels.measure != nil].filter { $0 }.count
        #expect(open == 1)
        #expect(c.dock == .measure)
    }

    @Test func closingEmptiesTheDock() {
        let c = make()
        c.tapMark(callMark, candleCount: 60)
        c.closeDock()
        #expect(c.dock == .none)
        c.pressPrice(1644, index: 30, candles: candles, last: 1620)
        c.levels.dismissCard()          // the card's own close button
        c.sync()
        #expect(c.dock == .none)
    }

    @Test func aNewTimeframeClearsWhatIsTiedToCandles() {
        let c = make()
        c.viewport = ChartViewport(firstIndex: 10, visibleCount: 30, priceRange: 1500...1700,
                                   plot: CGRect(x: 0, y: 0, width: 300, height: 300), scale: .linear, candleCount: 60)
        c.crosshair = Crosshair(index: 12, price: 1600, location: .zero)
        c.tapMark(callMark, candleCount: 60)
        c.levels.measure = .init(from: MeasurePoint(index: 1, price: 1600), to: nil)
        c.sync()
        _ = c.levels.store.add(1700, for: "ETH")
        c.timeframeChanged()
        #expect(c.viewport == nil)
        #expect(c.crosshair == nil)
        #expect(c.readHighlight == nil)
        #expect(c.dock == .none)
        #expect(c.calls.selection == nil && c.levels.measure == nil && c.levels.press == nil)
        #expect(c.levels.levels.count == 1, "kept levels are prices, not candles: they stay")
        #expect(c.studies.isOn(.ma20), "studies stay on")
    }

    @Test func olderCandlesInFrontShiftTheLevelsIndicesOnly() {
        let c = make()
        c.viewport = ChartViewport(firstIndex: 2, visibleCount: 30, priceRange: 1500...1700,
                                   plot: CGRect(x: 0, y: 0, width: 300, height: 300), scale: .linear, candleCount: 60)
        c.levels.measure = .init(from: MeasurePoint(index: 5, price: 1600), to: MeasurePoint(index: 9, price: 1640))
        c.sync()
        c.historyPrepended(0)
        #expect(c.viewport?.firstIndex == 2)
        c.historyPrepended(200)
        #expect(c.viewport?.firstIndex == 2, "the engine moves the viewport itself; the composer leaves it")
        #expect(c.levels.measure?.from.index == 205)
        #expect(c.levels.measure?.to?.index == 209)
    }

    @Test func oneListForTheCanvas() {
        let c = make()
        _ = c.levels.store.add(1700, for: "ETH")
        // Lane qa: a level's flag waits for the engine's first viewport (no guessed spot).
        #expect(c.compose(candles: candles, timeframe: .h1, last: 1620, showCalls: true).marks.isEmpty)
        c.viewport = ChartViewport.fitLatest(count: 60, plot: CGRect(x: 0, y: 0, width: 300, height: 300))
        let made = c.compose(candles: candles, timeframe: .h1, last: 1620, showCalls: true)
        #expect(made.layers.contains { $0.id.hasPrefix("ma") || $0.id.contains("20") } || !made.layers.isEmpty)
        #expect(made.marks.count == 1, "one level, no calls loaded")
        #expect(made.marks[0].kind == "level")
        #expect(made.panes.isEmpty, "only MA 20 is on")
        let ids = made.layers.map(\.id)
        #expect(Set(ids).count == ids.count, "layer ids are unique")
    }
}
