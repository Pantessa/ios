import SwiftUI
import UIKit

struct LinkDetailView: View {
    let link: CreatorLink

    @Environment(LinksStore.self) private var store
    @State private var copied = false

    /// The freshest copy of this link, so the screen updates while it is open.
    private var current: CreatorLink {
        store.mine?.links.first { $0.slug == link.slug } ?? link
    }

    var body: some View {
        let link = current

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(link.ask)
                    .font(.display(24))
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)

                address(link)

                MetricGrid {
                    Metric(label: "Moved", value: Format.usd(link.signedUsd))
                    Metric(label: "Trades", value: Format.count(link.signsCount))
                    Metric(label: "Earned", value: Format.usd(link.earnedUsd), color: link.earnedUsd > 0 ? Palette.up : Palette.text)
                }
                .cutCard()

                if link.signedUsd > 0, link.feeBearingUsd < link.signedUsd {
                    Text("\(Format.usd(link.feeBearingUsd)) of the \(Format.usd(link.signedUsd)) moved was in trades that carry a fee. Only those earn.")
                        .font(.ui(.footnote))
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }

                SectionTitle("Progress")
                FunnelBars(funnel: link.funnel)
                    .cutCard()

                details(link)

                Link(destination: Site.earningsDocs) {
                    Text("How creator earnings work")
                }
                .buttonStyle(CutButtonStyle(.quiet, flush: true))
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .debugScrollBottom()
        .background(Palette.background)
        .navigationTitle("Link")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: link.publicURL) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
            }
        }
    }

    private func address(_ link: CreatorLink) -> some View {
        HStack(spacing: 12) {
            Text("pantessa.com/i/\(link.slug)")
                .font(.mono(.subheadline))
                .foregroundStyle(Palette.text)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            Button {
                UIPasteboard.general.url = link.publicURL
                copied = true
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    copied = false
                }
            } label: {
                Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                    .foregroundStyle(copied ? Palette.up : Palette.violet)
            }
            .buttonStyle(CutButtonStyle(.quiet))
        }
        .cutCard()
    }

    @ViewBuilder
    private func details(_ link: CreatorLink) -> some View {
        let rows: [(String, String)] = [
            link.createdAt.map { ("Made", Format.day($0)) },
            link.expiresAt.map { ("Expires", Format.day($0)) },
            link.maxSigns.map { ("Trade limit", Format.count($0)) },
        ].compactMap { $0 }

        if !rows.isEmpty {
            VStack(spacing: 0) {
                Hairline()
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(alignment: .firstTextBaseline) {
                        Text(row.0).kitLabel()
                        Spacer()
                        Text(row.1)
                            .font(.mono(.subheadline))
                            .foregroundStyle(Palette.text)
                    }
                    .padding(.vertical, 12)
                    .accessibilityElement(children: .combine)
                    Hairline()
                }
            }
        }
    }
}
