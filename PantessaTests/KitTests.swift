import SwiftUI
import Testing
@testable import Pantessa

@Suite struct KitTests {
    @Test func mosaicLayoutIsDeterministic() {
        let a = MosaicLayout(columns: 10, rows: 5, paletteCount: 6, seed: 42)
        let b = MosaicLayout(columns: 10, rows: 5, paletteCount: 6, seed: 42)
        #expect(a == b)
        #expect(a.cells.count == 50)
        let c = MosaicLayout(columns: 10, rows: 5, paletteCount: 6, seed: 43)
        #expect(a.cells.map(\.delay) != c.cells.map(\.delay))
    }

    @Test func mosaicColoursStayInPaletteAndSweepTheDiagonal() {
        let layout = MosaicLayout(columns: 12, rows: 6, paletteCount: 6, seed: 1)
        #expect(layout.cells.allSatisfy { (0..<6).contains($0.colorIndex) })
        let first = layout.cells.first { $0.column == 0 && $0.row == 0 }!
        let last = layout.cells.first { $0.column == 11 && $0.row == 5 }!
        #expect(first.colorIndex == 0)
        #expect(last.colorIndex == 5)
    }

    @Test func mosaicBuildsFromTheBottomAndFitsTheBudget() {
        let layout = MosaicLayout(columns: 8, rows: 6, paletteCount: 6, seed: 9)
        func mean(_ row: Int) -> Double {
            let d = layout.cells.filter { $0.row == row }.map(\.delay)
            return d.reduce(0, +) / Double(d.count)
        }
        #expect(mean(5) < mean(0))
        #expect(layout.duration <= 0.9)
        #expect(layout.duration == Motion.assemblyDuration || layout.duration < Motion.assemblyDuration)
        let order = layout.dropOrder
        #expect(zip(order, order.dropFirst()).allSatisfy { $0.delay <= $1.delay })
    }

    @Test func atMostThreeLockHapticsInOrder() {
        let layout = MosaicLayout(columns: 10, rows: 5, paletteCount: 6, seed: 1)
        let times = layout.hapticTimes()
        #expect(times.count == 3)
        #expect(times == times.sorted())
        #expect(times.last! <= layout.duration)
        #expect(MosaicLayout(columns: 1, rows: 1, paletteCount: 6, seed: 1).hapticTimes().count == 1)
        #expect(MosaicLayout(columns: 0, rows: 3, paletteCount: 6, seed: 1).hapticTimes().isEmpty)
    }

    @Test func fallCurveLandsWithASmallOvershoot() {
        #expect(abs(Motion.fall(0)) < 1e-9)
        #expect(abs(Motion.fall(1) - 1) < 1e-9)
        let peak = stride(from: 0.0, through: 1.0, by: 0.01).map(Motion.fall).max()!
        #expect(peak > 1.0 && peak < 1.1)
    }

    @Test func fontWeightsMapToFilesThatExist() {
        #expect(KitFonts.uiName(for: .regular) == "Geist-Medium")
        #expect(KitFonts.uiName(for: .light) == "Geist-Medium")
        #expect(KitFonts.uiName(for: .semibold) == "Geist-SemiBold")
        #expect(KitFonts.uiName(for: .bold) == "Geist-SemiBold")
    }

    @Test func deltaText() {
        #expect(Delta.text(1.34) == "+1.34%")
        #expect(Delta.text(-0.42) == "−0.42%")
        #expect(Delta.text(nil) == "–")
        #expect(Delta.text(.nan) == "–")
        #expect(Delta.spoken(1.34) == "Up 1.34 percent")
        #expect(Delta.spoken(-0.42) == "Down 0.42 percent")
    }

    @Test func cutCornerCutsTwoCorners() {
        let path = CutCorner(cut: 10).path(in: CGRect(x: 0, y: 0, width: 100, height: 40))
        #expect(!path.contains(CGPoint(x: 1, y: 1)))     // top-left cut
        #expect(!path.contains(CGPoint(x: 99, y: 39)))   // bottom-right cut
        #expect(path.contains(CGPoint(x: 99, y: 1)))     // top-right square
        #expect(path.contains(CGPoint(x: 1, y: 39)))     // bottom-left square
        let inset = CutCorner(cut: 10).inset(by: 2).path(in: CGRect(x: 0, y: 0, width: 100, height: 40))
        #expect(inset.boundingRect == CGRect(x: 2, y: 2, width: 96, height: 36))
    }
}
