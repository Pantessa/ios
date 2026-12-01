import SwiftUI

/// The chart's left edge while it reaches back (lane history). For the screen lane to overlay on
/// the chart, aligned top-leading, inside the plot:
/// ```swift
/// ChartCanvas(...)
///     .overlay(alignment: .topLeading) { HistoryEdgeView(edge: store.historyEdge) }
/// ```
/// Loading: a small "Older candles…" label. Stopped: the plain reason, shown only while the left
/// edge of the series is on screen (pass `atOldest`), so it does not sit over the chart forever.
struct HistoryEdgeView: View {
    let edge: HistoryEdge?
    /// True when the oldest candle held is in view (`viewport.firstIndex < 1`).
    var atOldest: Bool = true

    var body: some View {
        Group {
            switch edge {
            case .loadingOlder?:
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini).tint(Palette.muted)
                    Text("Older candles…")
                }
                .accessibilityElement(children: .combine)
            case .noOlder(let reason)? where atOldest:
                Text(reason)
                    .lineLimit(3)
                    .frame(maxWidth: 180, alignment: .leading)
            default:
                EmptyView()
            }
        }
        .font(.ui(.caption2))
        .foregroundStyle(Palette.muted)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Palette.background.opacity(0.85))
        .padding(6)
        .allowsHitTesting(false)
    }
}
