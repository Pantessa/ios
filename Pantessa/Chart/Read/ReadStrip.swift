import SwiftUI

/// THE READ above the candles: one plain sentence computed from the candles on screen, a
/// "More" list of the other true facts (each tappable to mark it on the chart), and the
/// standing line "Computed from the candles on screen. Not advice."
///
/// Mount (screen lane):
/// ```swift
/// ReadStrip(symbol: store.symbol, timeframe: timeframe, candles: store.candles,
///           visible: viewport?.visibleIndices, quote: store.quote, highlight: $readHighlight)
/// ```
/// and give the chart `ReadHighlightLayer(highlight: readHighlight)` in its layers.
struct ReadStrip: View {
    let symbol: String
    let timeframe: Timeframe
    let candles: [Candle]
    var visible: ClosedRange<Int>?
    let quote: Quote?
    @Binding var highlight: ReadHighlight?
    var compact = false

    @State private var expanded: Bool

    init(symbol: String, timeframe: Timeframe, candles: [Candle], visible: ClosedRange<Int>? = nil,
         quote: Quote?, highlight: Binding<ReadHighlight?> = .constant(nil), expanded: Bool = false, compact: Bool = false) {
        self.compact = compact
        self.symbol = symbol
        self.timeframe = timeframe
        self.candles = candles
        self.visible = visible
        self.quote = quote
        self._highlight = highlight
        self._expanded = State(initialValue: expanded)
    }

    var body: some View {
        ReadStripBody(read: candles.isEmpty ? nil : read, expanded: $expanded, highlight: $highlight, compact: compact)
            .equatable()
    }

    private var read: ChartRead {
        ReadWriter.read(ReadInput(symbol: symbol, timeframe: timeframe, candles: candles, visible: visible,
                                  quote: quote.map(ReadQuote.init), now: Date()))
    }
}

/// The view of a finished read. Equatable, so a 20-second quote tick that leaves every
/// number in the sentence the same does not redraw it.
struct ReadStripBody: View, Equatable {
    let read: ChartRead?
    @Binding var expanded: Bool
    @Binding var highlight: ReadHighlight?
    /// One line until opened (the full-screen chart).
    var compact = false

    static func == (a: ReadStripBody, b: ReadStripBody) -> Bool {
        a.read == b.read && a.expanded == b.expanded && a.highlight == b.highlight && a.compact == b.compact
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let read {
                // Lane polish: the sentence is the screen's one display line (Fraunces), with its
                // numbers still in Geist Mono. No label row: the chevron beside it opens the rest.
                // Lane finish: on the page the chevron rides at the end of the sentence's last line
                // instead of taking a 36 pt column from every line (fewer lines, nothing cut).
                // Full screen keeps it beside the one truncated line, where it must stay visible.
                if !compact {
                    inlineSentence(read)
                } else {
                HStack(alignment: .top, spacing: 6) {
                    Text(Self.styled(read.sentence, style: compact ? .footnote : .subheadline))
                        .font(.display(compact ? 15 : 17))
                        .lineSpacing(2)
                        .lineLimit(compact && !expanded ? 1 : nil)
                        .foregroundStyle(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("The read. " + read.text)
                        .transaction { $0.animation = nil }
                    if !read.more.isEmpty {
                        Button {
                            expanded.toggle()
                            if !expanded { highlight = nil }
                        } label: {
                            Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Palette.violet)
                                .frame(width: 26, height: 26)
                                .overlay { CutCorner(cut: 6).strokeBorder(Palette.hairline, lineWidth: 1) }
                                .frame(width: 44, height: 44, alignment: .topTrailing)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .frame(width: 30, height: 26, alignment: .topTrailing)
                        .accessibilityLabel(expanded ? "Fewer facts" : "More facts")
                    }
                }
                }
                if expanded {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(read.more) { line in
                            lineRow(line)
                        }
                        Text(ChartRead.disclaimer)
                            .font(.ui(.footnote))
                            .foregroundStyle(Palette.muted)
                            .padding(.top, 10)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } else {
                MosaicLoader(size: 18)
                    .frame(minHeight: 28, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func lineRow(_ line: ReadLine) -> some View {
        let on = line.highlight != nil && line.highlight == highlight
        return Button {
            guard let target = line.highlight else { return }
            Haptics.tap()
            highlight = on ? nil : target
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Rectangle()
                    .fill(on ? Palette.text : Palette.hairline)
                    .frame(width: 2, height: 14)
                Text(Self.styled(line.tokens, style: .subheadline))
                    .font(.ui(.subheadline))
                    .foregroundStyle(on ? Palette.text : Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(line.highlight == nil)
        .accessibilityLabel(line.text)
        .accessibilityHint(line.highlight == nil ? "" : (on ? "Removes the mark on the chart" : "Marks it on the chart"))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// Numbers in Geist Mono; signed changes in market green or red; words in the body face.
    /// Lane finish: the sentence with the chevron inline at its end; the whole sentence opens the rest.
    @ViewBuilder
    private func inlineSentence(_ read: ChartRead) -> some View {
        let sentence = Text(Self.styled(read.sentence, style: .subheadline))
        let hasMore = !read.more.isEmpty
        let chevron = Text(Image(systemName: expanded ? "chevron.up" : "chevron.down"))
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(Palette.violet)
        (hasMore ? sentence + Text("\u{00A0}\u{00A0}") + chevron : sentence)
            .font(.display(17))
            .lineSpacing(2)
            .foregroundStyle(Palette.text)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture {
                guard hasMore else { return }
                expanded.toggle()
                if !expanded { highlight = nil }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("The read. " + read.text)
            .accessibilityAddTraits(hasMore ? .isButton : [])
            .accessibilityHint(hasMore ? (expanded ? "Fewer facts" : "More facts") : "")
            .transaction { $0.animation = nil }
    }

    static func styled(_ tokens: [ReadToken], style: Font.TextStyle) -> AttributedString {
        var out = AttributedString()
        for token in tokens {
            var run = AttributedString(token.string)
            if case .number(_, let tone) = token {
                run.font = .mono(style)
                switch tone {
                case .up: run.foregroundColor = Palette.up
                case .down: run.foregroundColor = Palette.down
                case .plain: break
                }
            }
            out += run
        }
        return out
    }
}
