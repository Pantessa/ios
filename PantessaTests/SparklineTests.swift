import SwiftUI
import Testing
@testable import Pantessa

/// One meaning per colour on a Markets row: the sparkline takes the sign of
/// the day change shown beside it, never its own eight-day direction.
@Suite struct SparklineTests {
    @Test func followsTheDayChange() {
        #expect(Sparkline.color(for: 1.2) == Palette.up)
        #expect(Sparkline.color(for: -0.4) == Palette.down)
        #expect(Sparkline.color(for: 0) == Palette.muted)
    }

    @Test func mutedWithoutAChange() {
        #expect(Sparkline.color(for: nil) == Palette.muted)
        #expect(Sparkline.color(for: .nan) == Palette.muted)
    }
}
