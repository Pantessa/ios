import SwiftUI

// Squad ios-plan, lane moves. How a move and a finished plan are drawn. Each is one row in
// a list that was already there: nothing here is a new kind of surface.

/// The quiet word beside a sentence the phone can sign itself: the same word, in the same
/// type, as the Intent sheet's in-app way (`IntentWay.tag`, `IntentSheet`).
struct InAppTag: View {
    static let text = "In the app"

    var body: some View {
        Text(Self.text).font(.mono(.caption)).foregroundStyle(Palette.muted).lineLimit(1)
    }
}

/// A move on a holding's page: the app's mark and the sentence, drawn as the page's other
/// row ("See the chart") is drawn. Pressing it types the sentence into the prompt.
struct MoveRow: View {
    let move: Move
    let action: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let app = move.catalogApp { AppMark(app: app, size: 28) }
                Text(move.title)
                    .font(.ui(.body))
                    .foregroundStyle(Palette.text)
                    .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Palette.muted)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 48)
        }
        .buttonStyle(WalletRowButtonStyle())
        .accessibilityLabel(move.title)
        .accessibilityHint("Types this into Ask")
        .accessibilityIdentifier("holding-move")
    }
}

/// A move on an app's page: the sentence as every sentence there is drawn (`SentenceButton`),
/// with the tag after it.
struct MoveSentence: View {
    let move: Move
    let action: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button(action: action) {
            // Beside the sentence when both fit on one line; under it when they do not (a
            // long sentence, a large text size), so neither is cut and nothing wraps around.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(move.title).lineLimit(1)
                    InAppTag()
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(move.title)
                        .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                        .multilineTextAlignment(.leading)
                    InAppTag()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(CutButtonStyle(.quiet, flush: true))
        .accessibilityLabel("\(move.title), \(InAppTag.text)")
        .accessibilityHint("Types this into Ask")
        .accessibilityIdentifier("app-move")
    }
}

/// A finished plan in the wallet's activity: the sentence is the receipt. The title is the
/// phone's own sentence for what was done; the person's words stand under it when they differ.
struct PlanReceiptRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let receipt: PlanReceipt

    var body: some View {
        if let link = MovesActivity.link(receipt) {
            Link(destination: link) { row(linked: true) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("wallet-activity-plan")
        } else {
            row(linked: false)
                .accessibilityIdentifier("wallet-activity-plan")
        }
    }

    private func row(linked: Bool) -> some View {
        HStack(spacing: 12) {
            Group {
                if let app = AppCatalog.app(receipt.app) {
                    AppMark(app: app, size: 24)
                } else {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Palette.muted)
                }
            }
            .frame(width: 24)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                // The phone's sentence is never cut short: at the largest text it takes the
                // lines it needs, as the sentences on an app's page do.
                Text(MovesActivity.title(receipt)).font(.ui(.body)).foregroundStyle(Palette.text)
                    .lineLimit(typeSize.isAccessibilitySize ? 4 : 2).multilineTextAlignment(.leading)
                // What the person typed, when it is not the title word for word. Quiet,
                // under the phone's own sentence, never in its place.
                if let words = MovesActivity.words(receipt) {
                    Text("\u{201C}\(words)\u{201D}").font(.ui(.footnote)).foregroundStyle(Palette.muted)
                        .lineLimit(1).truncationMode(.tail)
                        .accessibilityLabel("You asked: \(words)")
                }
                Text(MovesActivity.detail(receipt)).font(.mono(.caption)).foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 8)
            if linked {
                Image(systemName: "arrow.up.right").font(.footnote).foregroundStyle(Palette.muted)
                    .accessibilityHidden(true)
            }
        }
        // Three lines need air between the hairlines; two sit in the row's own height.
        .padding(.vertical, MovesActivity.words(receipt) == nil ? 0 : 8)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
