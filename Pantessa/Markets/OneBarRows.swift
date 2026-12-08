import SwiftUI

// Squad ios-seamless, lane one-bar. The rows the one bar adds to the Markets list: the
// "Ask Pantessa" row while something is typed, and the person's apps behind the empty,
// focused bar. Rows only: what they do is decided in `MarketsView`.

/// `Ask Pantessa "<typed>"`. First when the text reads as a question (Return asks), last
/// when it still names a market. A press asks, exactly as Return does on a leading row.
struct OneBarAskRow: View {
    let text: String
    let leads: Bool
    let action: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var mark: CGFloat = 22

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image("CutP")
                    .resizable()
                    .scaledToFit()
                    .frame(width: min(mark, 40), height: min(mark, 40))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ask Pantessa")
                        .font(.ui(.body, weight: .semibold))
                        .foregroundStyle(leads ? Palette.violet : Palette.text)
                    Text("\u{201C}\(text)\u{201D}")
                        .font(.ui(.footnote))
                        .foregroundStyle(Palette.muted)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                // The leading row is what Return does. At the largest sizes the words need
                // the room more than the sign does.
                if leads, !typeSize.isAccessibilitySize {
                    Image(systemName: "return")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Palette.muted)
                        .accessibilityHidden(true)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(WalletRowButtonStyle())
        .accessibilityLabel("Ask Pantessa: \(text)")
        // Spoken after the words when this row is what Return does.
        .accessibilityValue(leads ? "Return asks" : "")
        .accessibilityIdentifier("one-bar-ask")
    }
}

/// The person's apps behind the empty, focused bar: one strip of marks. Pick one and its
/// starter sentences show; a sentence pressed is typed into the bar, never run.
struct OneBarApps: View {
    let apps: [WalletApp]
    @Binding var picked: WalletApp?
    /// A sentence was pressed: type it into the bar.
    let type: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Your apps").kitLabel()
                .accessibilityAddTraits(.isHeader)
            // Inside a list row a plain system button would fire with every tap on the row.
            AppStrip(apps: apps, picked: picked, onPick: pick, onEdit: nil)
                .buttonStyle(.plain)
            if let app = picked {
                VStack(alignment: .leading, spacing: 0) {
                    (Text(app.name).foregroundStyle(Palette.text)
                        + Text("  \(app.does)").foregroundStyle(Palette.muted))
                        .font(.ui(.footnote))
                        .padding(.vertical, 6)
                        .accessibilityIdentifier("one-bar-app-name")
                    ForEach(AppStarters.asks(for: app)) { ask in
                        Hairline()
                        Button { type(ask.prompt) } label: {
                            HStack(spacing: 8) {
                                Text(ask.label)
                                    .font(.ui(.body))
                                    .foregroundStyle(Palette.violet)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 8)
                                // The system's own sign for "put this in the field".
                                Image(systemName: "arrow.up.left")
                                    .font(.footnote)
                                    .foregroundStyle(Palette.muted)
                                    .accessibilityHidden(true)
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(WalletRowButtonStyle())
                        .accessibilityHint("Types this into the bar")
                        .accessibilityIdentifier("one-bar-starter")
                    }
                }
            }
        }
        .padding(.vertical, 6)
    }

    private func pick(_ app: WalletApp) {
        Haptics.tap()
        picked = picked == app ? nil : app
    }
}
