#if DEBUG
import SwiftUI

// A debug harness, never a product screen: `-appsGallery marks|strip` (with `-tab wallet
// -walletPlace apps`) puts it where the Apps screen is, so the marks and the strip can be
// looked at and photographed in every size and state. It reads nothing and signs nothing.

struct AppsGallery: View {
    enum Kind: String { case marks, strip }
    let kind: Kind

    static var asked: Kind? { DebugLaunch.appsGallery.flatMap(Kind.init(rawValue:)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                switch kind {
                case .marks: marks
                case .strip: StripStates()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(Palette.background)
        .accessibilityIdentifier("apps-gallery")
    }

    /// Every mark at the four sizes the app uses, then a row of each size side by side:
    /// the row is where an uneven mark shows.
    @ViewBuilder private var marks: some View {
        ForEach([20, 28, 36, 56] as [CGFloat], id: \.self) { size in
            VStack(alignment: .leading, spacing: 6) {
                Text("\(Int(size))").kitLabel()
                HStack(spacing: size >= 56 ? 6 : 8) {
                    ForEach(size >= 56 ? Array(AppCatalog.all.prefix(5)) : AppCatalog.all) { AppMark(app: $0, size: size) }
                }
                if size >= 56 {
                    HStack(spacing: 6) {
                        ForEach(AppCatalog.all.suffix(5)) { AppMark(app: $0, size: size) }
                    }
                }
            }
        }
        VStack(alignment: .leading, spacing: 6) {
            Text("No square").kitLabel()
            HStack(spacing: 8) {
                ForEach(AppCatalog.all) { AppMark(app: $0, size: 28, plate: false) }
            }
        }
        VStack(spacing: 0) {
            Hairline()
            ForEach(AppCatalog.all) { app in
                HStack(spacing: 12) {
                    AppMark(app: app)
                    Text(app.name).font(.ui(.body)).foregroundStyle(Palette.text)
                    Spacer()
                    Text(app.does).font(.ui(.footnote)).foregroundStyle(Palette.muted).lineLimit(1)
                }
                .frame(minHeight: 52)
                Hairline()
            }
        }
    }
}

/// The strip as its hosts will hold it: nothing picked, one picked (press a mark to move
/// it), every app on, and no app on.
private struct StripStates: View {
    @State private var picked: WalletApp? = AppCatalog.app("uniswap")
    @State private var pickedOfAll: WalletApp? = AppCatalog.app("lido")
    @State private var edits = 0

    private var three: [WalletApp] { AppPicks.on(stored: nil) }

    var body: some View {
        state("At rest") {
            AppStrip(apps: three, picked: nil, onPick: { _ in }, onEdit: { edits += 1 })
        }
        state("One picked") {
            AppStrip(apps: three, picked: picked, onPick: { picked = picked == $0 ? nil : $0 }, onEdit: { edits += 1 })
            if let picked {
                VStack(spacing: 0) {
                    Hairline()
                    ForEach(AppStarters.asks(for: picked)) { ask in
                        Text(ask.label)
                            .font(.ui(.body))
                            .foregroundStyle(Palette.violet)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        Hairline()
                    }
                }
            }
        }
        state("Every app on") {
            AppStrip(apps: AppCatalog.all, picked: nil, onPick: { _ in }, onEdit: { edits += 1 })
        }
        state("Every app on, one picked") {
            AppStrip(apps: AppCatalog.all, picked: pickedOfAll, onPick: { pickedOfAll = pickedOfAll == $0 ? nil : $0 }, onEdit: { edits += 1 })
        }
        state("No add control") {
            AppStrip(apps: three, picked: nil, onPick: { _ in })
        }
        state("No app on") {
            AppStrip(apps: [], picked: nil, onPick: { _ in }, onEdit: { edits += 1 })
        }
        Text("Add pressed \(edits)")
            .font(.mono(.caption))
            .foregroundStyle(Palette.muted)
            .accessibilityIdentifier("apps-gallery-edits")
    }

    private func state<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).kitLabel()
            content()
        }
    }
}
#endif
