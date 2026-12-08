import SwiftUI

// TESSERA surfaces (lane kit): the cut corner, the card, the label, the buttons, Delta.

/// A rectangle with its top-left and bottom-right corners cut: the tile of the Cut P.
/// Hero objects only (a primary button, a card, the price block, a picked state).
struct CutCorner: InsettableShape {
    var cut: CGFloat
    var insetAmount: CGFloat = 0

    init(cut: CGFloat = 10) { self.cut = cut }

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard r.width > 0, r.height > 0 else { return Path() }
        // An inset outline keeps the diagonal parallel: the cut shrinks by
        // inset × (√2 − 1) so a stroked border sits exactly inside the fill.
        let c = max(0, min(cut - insetAmount * (2.squareRoot() - 1), min(r.width, r.height) / 2))
        var p = Path()
        p.move(to: CGPoint(x: r.minX + c, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - c))
        p.addLine(to: CGPoint(x: r.maxX - c, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + c))
        p.closeSubpath()
        return p
    }

    func inset(by amount: CGFloat) -> CutCorner {
        var shape = self
        shape.insetAmount += amount
        return shape
    }
}

extension View {
    /// The hero container: surface fill, a hairline, the cut corner. Full width.
    func cutCard(padding: CGFloat = 16) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surface, in: CutCorner(cut: 12))
            .overlay(CutCorner(cut: 12).strokeBorder(Palette.hairline, lineWidth: 1))
    }

    /// A small capital label: Geist Mono, capitals, wide tracking, quiet blue-grey.
    func kitLabel() -> some View {
        self.font(.mono(.caption))
            .textCase(.uppercase)
            .tracking(1.3)
            .foregroundStyle(Palette.label)
    }
}

/// The one button style of the app.
/// - primary: flat violet with ground-coloured text, cut corners. One per screen.
/// - secondary: a hairline outline with the same cut.
/// - quiet: violet text only.
/// The button hugs its label; for a full-width button put
/// `.frame(maxWidth: .infinity)` on the label.
struct CutButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, quiet }

    let kind: Kind
    /// Quiet only: no side padding, so an inline link starts on the text column.
    let flush: Bool

    init(_ kind: Kind = .primary, flush: Bool = false) {
        self.kind = kind
        self.flush = flush && kind == .quiet
    }

    func makeBody(configuration: Configuration) -> some View {
        CutButtonBody(kind: kind, flush: flush, configuration: configuration)
    }
}

private struct CutButtonBody: View {
    let kind: CutButtonStyle.Kind
    let flush: Bool
    let configuration: ButtonStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let pressed = configuration.isPressed
        let shape = CutCorner(cut: 9)
        configuration.label
            .font(.ui(.body, weight: .semibold))
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .padding(.horizontal, flush ? 0 : (kind == .quiet ? 8 : 20))
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .foregroundStyle(foreground)
            .background { background(shape, pressed: pressed) }
            .contentShape(shape)
            .opacity(kind == .quiet && pressed ? 0.55 : 1)
            .offset(y: pressed && kind != .quiet ? 1 : 0)
            .animation(.easeOut(duration: 0.08), value: pressed)
    }

    @ViewBuilder
    private func background(_ shape: CutCorner, pressed: Bool) -> some View {
        switch kind {
        case .primary:
            shape.fill(isEnabled ? Palette.violet.opacity(pressed ? 0.78 : 1) : Palette.surfaceRaised)
        case .secondary:
            shape.fill(pressed ? Palette.surfaceRaised : Color.clear)
                .overlay(shape.strokeBorder(isEnabled ? Palette.line : Palette.hairline, lineWidth: 1))
        case .quiet:
            Color.clear
        }
    }

    private var foreground: Color {
        guard isEnabled else { return Palette.muted }
        switch kind {
        case .primary: return Palette.onFill
        case .secondary: return Palette.text
        case .quiet: return Palette.violet
        }
    }
}

/// A percent change: "+1.34%" / "−0.42%" in Geist Mono, market green or red.
/// nil (no data) shows a quiet en dash. Only for a market move.
struct Delta: View {
    let percent: Double?

    init(_ percent: Double?) { self.percent = percent }

    var body: some View {
        Text(Delta.text(percent))
            .font(.mono(.subheadline))
            .monospacedDigit()
            .foregroundStyle(percent.map(Palette.change) ?? Palette.muted)
            .accessibilityLabel(Delta.spoken(percent))
    }

    static func text(_ percent: Double?) -> String {
        guard let percent, percent.isFinite else { return "–" }
        return Format.percent(percent)
    }

    static func spoken(_ percent: Double?) -> String {
        guard let percent, percent.isFinite else { return "No change data" }
        let body = Format.number(abs(percent), decimals: 2) + " percent"
        if abs(percent) < 0.005 { return "Unchanged" }
        return (percent > 0 ? "Up " : "Down ") + body
    }
}

// MARK: - Squad ios-seamless, lane polish: one head and one sentence for every sheet

/// The head of a sheet of our own (the prompt, an answer, the apps picker): its name at
/// the left, whatever belongs beside the name, and the way out at the right. One measure
/// everywhere, so a sheet that changes what it shows keeps its name and its way out where
/// they were. A hairline closes it.
struct SheetHead<Beside: View>: View {
    let title: String
    /// The identifier of the way out, for UI tests.
    var closeId = "sheet.close"
    let close: () -> Void
    @ViewBuilder var beside: Beside

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(title)
                    .font(.ui(.headline))
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                beside
                Spacer(minLength: 8)
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Palette.muted)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Close")
                .accessibilityIdentifier(closeId)
            }
            .padding(.leading, 16)
            .padding(.trailing, 4)
            .frame(minHeight: 48)
            // A head is one line at every text size, like the system's own bars.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            Hairline()
        }
    }
}

extension SheetHead where Beside == EmptyView {
    init(title: String, closeId: String = "sheet.close", close: @escaping () -> Void) {
        self.init(title: title, closeId: closeId, close: close) { EmptyView() }
    }
}

/// A sentence the app offers: pressed, it is typed into a field and never run. The kit's
/// quiet button on the text column, the same in the prompt, behind the bar and on an
/// app's page.
struct SentenceButton: View {
    let shown: String
    let action: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ shown: String, action: @escaping () -> Void) {
        self.shown = shown
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            // At the largest text sizes two lines cut a sentence short.
            Text(shown)
                .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(CutButtonStyle(.quiet, flush: true))
    }
}
