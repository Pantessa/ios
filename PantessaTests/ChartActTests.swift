import CoreGraphics
import Foundation
import Testing
@testable import Pantessa

// Lane chart (squad ios-act, 2026-12-01): the three rough edges and "what is yours", pinned.

@Suite struct DayChangeDecimalsTests {
    /// The rough edge: two cents on a stock read "+$0.0200" beside "$182.34".
    @Test func aSmallChangeKeepsThePricesDecimals() {
        #expect(Format.signedPrice(0.02, beside: 182.34) == "+$0.02")
        #expect(Format.signedPrice(0.256, beside: 9.28) == "+$0.26")
        #expect(Format.signedPrice(-0.3593, beside: 4.95) == "−$0.36")
        #expect(Format.signedPrice(75.44, beside: 1712.78) == "+$75.44")
    }

    @Test func aTokenUnderADollarKeepsItsDigits() {
        #expect(Format.signedPrice(0.0225, beside: 0.9546) == "+$0.0225")
        #expect(Format.signedPrice(-0.00000021, beside: 0.00000832) == "−$0.00000021")
        #expect(Format.signedPrice(0.000123, beside: 0.004561) == "+$0.000123")
    }

    /// Too small to show at the price's decimals: no sign on a row of zeros.
    @Test func aChangeThatRoundsToNothingHasNoSign() {
        #expect(Format.signedPrice(0.0001, beside: 1.0002) == "$0.00")
        #expect(Format.signedPrice(-0.004, beside: 250) == "$0.00")
        #expect(Format.signedPrice(0, beside: 250) == "$0.00")
        #expect(Format.signedPrice(0.006, beside: 250) == "+$0.01")
    }

    /// With no price beside it (or one that is no use), it reads as before.
    @Test func withoutAPriceItFollowsItsOwnSize() {
        #expect(Format.signedPrice(15.07) == "+$15.07")
        #expect(Format.signedPrice(-4.1) == "−$4.10")
        #expect(Format.signedPrice(0.02) == "+$0.0200")
        #expect(Format.signedPrice(0.02, beside: 0) == "+$0.0200")
        #expect(Format.signedPrice(0.02, beside: .nan) == "+$0.0200")
        #expect(Format.signedPrice(.infinity, beside: 10) == "–")
    }

    @Test func priceItselfIsUnchanged() {
        #expect(Format.price(1712.78) == "$1,712.78")
        #expect(Format.price(0.9546) == "$0.9546")
        #expect(Format.price(0.004561) == "$0.004561")
        #expect(Format.price(0.00000832) == "$0.00000832")
        #expect(Format.price(0) == "$0.00")
    }

    /// The measure tool's change follows the prices it was drawn between.
    @Test func aMeasureOfCentsOnABigPriceReadsInCents() {
        let m = Measurement(from: .init(index: 0, price: 3000), to: .init(index: 4, price: 3000.02), candles: [], timeframe: .h1)
        #expect(m.parts.first == "+$0.02")
        let small = Measurement(from: .init(index: 0, price: 0.5), to: .init(index: 4, price: 0.52), candles: [], timeframe: .h1)
        #expect(small.parts.first == "+$0.0200")
    }
}

@Suite struct LevelTagPlacementTests {
    private let h: CGFloat = 18

    @Test func aLevelFarFromThePriceKeepsItsPlace() {
        #expect(LevelMath.tagCenter(levelY: 100, lastTagY: 200, height: h, levelIsAbove: true, top: 0, bottom: 400) == 100)
        #expect(LevelMath.tagCenter(levelY: 100, lastTagY: nil, height: h, levelIsAbove: true, top: 0, bottom: 400) == 100)
        // Exactly one tag's height away: they touch, neither hides.
        #expect(LevelMath.tagCenter(levelY: 182, lastTagY: 200, height: h, levelIsAbove: true, top: 0, bottom: 400) == 182)
    }

    /// The rough edge: a level within a tag's height of the live price lost its tag.
    @Test func aLevelJustOverThePriceStepsAboveItsTag() {
        let y = LevelMath.tagCenter(levelY: 195, lastTagY: 200, height: h, levelIsAbove: true, top: 0, bottom: 400)
        #expect(y == 182)
        #expect(abs(y - 200) >= h)
    }

    @Test func aLevelJustUnderThePriceStepsBelowItsTag() {
        let y = LevelMath.tagCenter(levelY: 206, lastTagY: 200, height: h, levelIsAbove: false, top: 0, bottom: 400)
        #expect(y == 218)
    }

    /// At the plot's top there is no room above: the tag goes under, never off the axis.
    @Test func atThePlotsEdgeItTakesTheOtherSide() {
        let top = LevelMath.tagCenter(levelY: 8, lastTagY: 12, height: h, levelIsAbove: true, top: 0, bottom: 400)
        #expect(top == 30)
        let bottom = LevelMath.tagCenter(levelY: 396, lastTagY: 390, height: h, levelIsAbove: false, top: 0, bottom: 400)
        #expect(bottom == 372)
    }

    @Test func itNeverLeavesThePlot() {
        for levelY in stride(from: CGFloat(-20), through: 420, by: 7) {
            for lastY in stride(from: CGFloat(0), through: 400, by: 13) {
                for above in [true, false] {
                    let y = LevelMath.tagCenter(levelY: levelY, lastTagY: lastY, height: h, levelIsAbove: above, top: 0, bottom: 400)
                    #expect(y >= h / 2 && y <= 400 - h / 2)
                    #expect(abs(y - lastY) >= h, "level \(levelY), last \(lastY)")
                }
            }
        }
    }

    /// A plot too short for two tags: the level's own (clamped) place, rather than nowhere.
    @Test func noRoomAtAllFallsBackToItsOwnPlace() {
        let y = LevelMath.tagCenter(levelY: 10, lastTagY: 12, height: h, levelIsAbove: true, top: 0, bottom: 24)
        #expect(y == 10 || (y >= 9 && y <= 15))
    }
}

@Suite struct LevelTagLayerTests {
    /// 1,600 to 1,700 over 200 points: two points a dollar, the live price (1,650) at y 100.
    private var viewport: ChartViewport {
        ChartViewport(firstIndex: 0, visibleCount: 20, priceRange: 1600...1700,
                      plot: CGRect(x: 0, y: 0, width: 300, height: 200), scale: .linear, candleCount: 0)
    }
    private let fs: CGFloat = 11   // a tag is 19 points tall

    @Test func aLevelBesideTheLivePriceKeepsATag() {
        let near = Level(price: 1653), far = Level(price: 1620)
        let layer = LevelsLayer(levels: [near, far], last: 1650)
        let places = layer.tagPlaces(viewport: viewport, fontSize: fs)
        #expect(places.count == 2, "before, the level 3 dollars over the price had no tag")
        let lastY = viewport.y(price: 1650)
        let nearPlace = places.first { $0.level.id == near.id }
        #expect(nearPlace.map { abs(Double($0.center - (lastY - 19))) < 0.01 } == true, "one tag's height above the price tag")
        let farPlace = places.first { $0.level.id == far.id }
        #expect(farPlace.map { abs(Double($0.center - viewport.y(price: 1620))) < 0.01 } == true, "a level far off stays on its line")
    }

    @Test func aLevelJustUnderThePriceGoesBelow() {
        let layer = LevelsLayer(levels: [Level(price: 1648)], last: 1650)
        let places = layer.tagPlaces(viewport: viewport, fontSize: fs)
        #expect(places.count == 1)
        #expect(places.first.map { abs(Double($0.center - (viewport.y(price: 1650) + 19))) < 0.01 } == true)
    }

    /// The level under the finger never jumps: it keeps its own place, as before.
    @Test func theLevelInHandKeepsItsPlace() {
        let level = Level(price: 1652)
        let layer = LevelsLayer(levels: [level], last: 1650, editing: level.id)
        let places = layer.tagPlaces(viewport: viewport, fontSize: fs)
        #expect(places.first.map { abs(Double($0.center - viewport.y(price: 1652))) < 0.01 } == true)
        #expect(places.first?.filled == true)
    }

    @Test func offRangeLevelsHaveNoInRangeTag() {
        let layer = LevelsLayer(levels: [Level(price: 1900), Level(price: 1500)], last: 1650)
        #expect(layer.tagPlaces(viewport: viewport, fontSize: fs).isEmpty)
    }

    /// The axis's own labels step aside for exactly the tags that are drawn.
    @Test func theAxisIsToldWhereTheTagsAre() {
        let layer = LevelsLayer(levels: [Level(price: 1653), Level(price: 1620)], last: 1650)
        let centers = (layer as any ChartAxisDrawing).axisTagCenters(viewport: viewport, fontSize: fs)
        #expect(centers == layer.tagPlaces(viewport: viewport, fontSize: fs).map(\.center))
        #expect(centers.count == 2)
    }

    @Test func withNoLivePriceEveryLevelSitsOnItsLine() {
        let layer = LevelsLayer(levels: [Level(price: 1653)], last: nil)
        let places = layer.tagPlaces(viewport: viewport, fontSize: fs)
        #expect(places.first.map { abs(Double($0.center - viewport.y(price: 1653))) < 0.01 } == true)
    }
}

@Suite struct ChartHoldingTests {
    private func row(_ symbol: String = "ETH", chain: Int, amount: String, value: Double?) -> WalletHoldingRow {
        WalletHoldingRow(id: "\(chain):0x0:\(symbol)", symbol: symbol, chain: "Chain \(chain)", chainId: chain, amount: amount, valueUsd: value)
    }

    @Test func oneHoldingLeadsToItsOwnPage() {
        let h = ChartHolding.of([row(chain: 8453, amount: "0.004213", value: 7.2)], symbol: "eth", price: 1712)
        #expect(h?.text == "0.004213 ETH")
        #expect(h?.label == "You hold")
        #expect(h?.holdingId == "8453:0x0:ETH")
        #expect(h?.chains == 1)
    }

    @Test func twoChainsAddUpAndLeadToTheTab() {
        let h = ChartHolding.of([row(chain: 1, amount: "0.02109", value: 36.06), row(chain: 8453, amount: "0.004213", value: 7.2)],
                                symbol: "ETH", price: 1712)
        #expect(h?.text == "0.025303 ETH")
        #expect(h?.label == "You hold on 2 chains")
        #expect(h?.holdingId == nil)
    }

    @Test func aThousandsSeparatorIsRead() {
        let h = ChartHolding.of([row("USDC", chain: 8453, amount: "1,250.50", value: 1250.5), row("USDC", chain: 1, amount: "12.50", value: 12.5)],
                                symbol: "USDC", price: 1)
        #expect(h?.text == "1,263.00 USDC")
    }

    @Test func nothingHeldMeansNoRow() {
        #expect(ChartHolding.of([], symbol: "ETH", price: 1712) == nil)
        #expect(ChartHolding.of([row("USDC", chain: 8453, amount: "12.50", value: 12.5)], symbol: "ETH", price: 1712) == nil)
    }

    /// Anyone can send a wallet a token named "ETH". It counts only when its value agrees with this chart's price.
    @Test func aTokenThatOnlySharesTheNameIsNotThisMarket() {
        let fake = row(chain: 137, amount: "1,000,000.00", value: 3.1)
        #expect(ChartHolding.of([fake], symbol: "ETH", price: 1712) == nil)
        let unpriced = row(chain: 137, amount: "5.0000", value: nil)
        #expect(ChartHolding.of([unpriced], symbol: "ETH", price: 1712) == nil)
        let worthless = row(chain: 137, amount: "5.0000", value: 0)
        #expect(ChartHolding.of([worthless], symbol: "ETH", price: 1712) == nil)
        // Beside a real one, only the real one is counted, and it keeps its own page.
        let real = row(chain: 8453, amount: "0.004213", value: 7.2)
        let h = ChartHolding.of([fake, real, unpriced], symbol: "ETH", price: 1712)
        #expect(h?.text == "0.004213 ETH")
        #expect(h?.holdingId == real.id)
    }

    @Test func aStaleValueWithinAQuarterStillCounts() {
        #expect(ChartHolding.of([row(chain: 1, amount: "1.0000", value: 1400)], symbol: "ETH", price: 1712) != nil)
        #expect(ChartHolding.of([row(chain: 1, amount: "1.0000", value: 1200)], symbol: "ETH", price: 1712) == nil)
        #expect(ChartHolding.of([row(chain: 1, amount: "1.0000", value: 2300)], symbol: "ETH", price: 1712) == nil)
    }

    /// The site rounds a small value to the cent: two cents of slack.
    @Test func aFewCentsOfATokenStillCount() {
        #expect(ChartHolding.of([row("AAPL", chain: 4663, amount: "0.000070", value: 0.02)], symbol: "AAPL", price: 352.66) != nil)
    }

    @Test func noPriceOnTheChartMeansNoClaim() {
        let real = row(chain: 8453, amount: "0.004213", value: 7.2)
        #expect(ChartHolding.of([real], symbol: "ETH", price: nil) == nil)
        #expect(ChartHolding.of([real], symbol: "ETH", price: 0) == nil)
        #expect(ChartHolding.of([real], symbol: "ETH", price: .nan) == nil)
    }

    @Test func anAmountTooSmallToPrintIsNotCounted() {
        #expect(ChartHolding.of([row(chain: 1, amount: "<0.000001", value: 0.01)], symbol: "ETH", price: 1712) == nil)
    }
}
