import SwiftUI

// Squad ios-seamless. A question answered in the app: the site's chat, native.
// Lane `talk` owns `Pantessa/Talk/**`; lane `ask` PRESENTS this screen for a sentence the
// phone used to hand to pantessa.com, and must not edit it. The initialiser is the
// contract (`question`, `apps`, `context`); a parameter with a default may be added.
//
// THE RULES OF THIS SCREEN
// - `question` is sent to the site's chat as soon as the screen shows. Present it only for
//   words a person submitted, never for words that arrived from outside the app.
// - Nothing here signs. An answer that came with something to sign shows one card that
//   offers pantessa.com, under a tap. The thing to sign is never read (`TalkAnswer`).
// - Nothing here opens by itself. A link in an answer is text. The chart opens under a
//   tap; pantessa.com opens under a tap.
// - A choice under an answer is sent to the chat as the next question. It is never handed
//   to the prompt's own runner.

struct TalkScreen: View {
    /// The first question, already submitted by the person.
    let question: String
    /// The apps that are on: sent with every turn, shown as marks.
    let apps: [WalletApp]
    /// Where the question was asked from, if anywhere.
    var context: AskContext?
    /// "Open the chart" was pressed. A presenter that sits in a sheet of its own takes
    /// this, closes itself and asks the router. Nil: this screen closes and asks the router.
    var onOpenChart: ((String) -> Void)?

    @Environment(AppRouter.self) private var router: AppRouter?
    @Environment(Account.self) private var account: Account?
    @Environment(AppWallet.self) private var wallet: AppWallet?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var store: TalkStore
    @State private var draft = ""
    @FocusState private var typing: Bool

    init(question: String, apps: [WalletApp], context: AskContext? = nil, onOpenChart: ((String) -> Void)? = nil) {
        self.question = question
        self.apps = apps
        self.context = context
        self.onOpenChart = onOpenChart
        _store = State(initialValue: TalkStore(client: TalkScreen.client(), apps: apps, context: context))
    }

    /// The site. In a Debug build launched with `-talkFixture`, or on a stand-in wallet, a
    /// fixed answer that talks to nothing (`TalkDemo.transport`).
    static func client() -> TalkClient {
        #if DEBUG
        if let demo = TalkDemo.transport() { return TalkClient(transport: demo) }
        #endif
        return TalkClient(transport: TalkLive())
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Hairline()
            conversation
            Hairline()
            composer
        }
        .background(Palette.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("talk-screen")
        .task {
            store.address = { [wallet, account] in wallet?.address ?? account?.address }
            store.begin(question)
            if store.turns.isEmpty { typing = true }
            #if DEBUG
            // `-talkThen "<question>"`: ask a second question once the first is answered.
            if let next = DebugLaunch.talkThen, store.turns.count == 1 {
                for _ in 0..<100 where store.isWaiting { try? await Task.sleep(for: .milliseconds(100)) }
                try? await Task.sleep(for: .milliseconds(600))
                store.ask(next)
            }
            #endif
        }
        .onAppear { store.resume() }
        .onDisappear { store.stop() }
    }

    // MARK: The head: the apps behind the answer, and the way out

    private var header: some View {
        HStack(spacing: 6) {
            if !store.apps.isEmpty {
                HStack(spacing: 6) {
                    ForEach(store.apps.prefix(6)) { app in AppMark(app: app, size: 24) }
                    if store.apps.count > 6 {
                        Text("+\(store.apps.count - 6)")
                            .font(.mono(.caption))
                            .foregroundStyle(Palette.muted)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Apps on: " + store.apps.map(\.name).joined(separator: ", "))
                .accessibilityIdentifier("talk.apps")
            }
            Spacer(minLength: 8)
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Palette.muted)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Close")
            .accessibilityIdentifier("talk.close")
        }
        .padding(.leading, 16)
        .padding(.trailing, 4)
        .frame(minHeight: 48)
        // The head is marks and one icon in fixed squares: they stop growing where they fit.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    // MARK: The conversation

    private var conversation: some View {
        GeometryReader { room in
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        ForEach(store.turns) { turn in
                            let latest = turn.id == store.turns.last?.id
                            TalkTurnView(
                                turn: turn,
                                latest: latest,
                                choose: { option in if store.ask(option.resume, typed: false) { Haptics.tap() } },
                                retry: { store.retry() },
                                openChart: openChart,
                                // Only words the person typed go to the site's prompt.
                                openSite: store.handOff(for: turn.id).map { words in { openURL(Site.ask(words)) } }
                            )
                            // The newest question sits at the top of the room with space
                            // under it, so its answer arrives into place and moves nothing.
                            .frame(minHeight: latest ? max(0, room.size.height - 32) : nil, alignment: .top)
                            .id(turn.id)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: store.turns.count) { old, count in
                    guard count > 1, count > old, let last = store.turns.last else { return }
                    if reduceMotion {
                        proxy.scrollTo(last.id, anchor: .top)
                    } else {
                        withAnimation(.easeOut(duration: 0.28)) { proxy.scrollTo(last.id, anchor: .top) }
                    }
                }
            }
        }
    }

    private func openChart(_ symbol: String) {
        if let onOpenChart {
            onOpenChart(symbol)
            return
        }
        dismiss()
        guard let router else { return }
        // Markets drops a chart request while a sheet is still up (it never pulls a chart
        // from under a sheet), so ask once this screen has gone.
        Task { @MainActor in
            for _ in 0..<20 where Presented.anything { try? await Task.sleep(for: .milliseconds(100)) }
            router.openChart(symbol)
        }
    }

    // MARK: The field

    private var ready: String? { store.canAsk ? TalkWords.clean(draft) : nil }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let notice = store.notice {
                Text(notice)
                    .font(.ui(.footnote))
                    .foregroundStyle(Palette.magenta)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("talk.notice")
            }
            field
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var field: some View {
        HStack(alignment: .bottom, spacing: 8) {
            // At the largest text sizes the longer placeholder does not fit one line.
            TextField(typeSize.isAccessibilitySize ? "Ask" : (store.turns.isEmpty ? "Ask anything" : "Ask the next thing"), text: $draft, axis: .vertical)
                .lineLimit(1...5)
                .font(.ui(.body))
                .foregroundStyle(Palette.text)
                .tint(Palette.violet)
                .submitLabel(.send)
                .focused($typing)
                .padding(.horizontal, 12)
                .padding(.vertical, 11)
                .frame(minHeight: 44)
                .background(Palette.surface, in: CutCorner(cut: 9))
                .overlay(CutCorner(cut: 9).strokeBorder(Palette.hairline, lineWidth: 1))
                .accessibilityIdentifier("talk.field")
                // The prompt's own rule (security M4 of 2026-12-01, M2 of this squad): Return
                // typed at the end of the words sends them. A line break that arrives any
                // other way (a paste) becomes a space and the words wait for Send.
                .onChange(of: draft) { old, new in
                    switch AskField.change(from: old, to: new) {
                    case .typed:
                        if store.notice != nil, !new.isEmpty { store.clearNotice() }
                    case .run(let words):
                        draft = words
                        send()
                    case .flattened(let flat):
                        draft = flat
                    }
                }
            Button(action: send) {
                Image(systemName: "arrow.up")
                    .font(.body.weight(.bold))
                    .foregroundStyle(ready == nil ? Palette.muted : Palette.onFill)
                    .frame(width: 44, height: 44)
                    .background(ready == nil ? Palette.surfaceRaised : Palette.violet, in: CutCorner(cut: 9))
                    .contentShape(Rectangle())
            }
            .disabled(ready == nil)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .accessibilityLabel("Send")
            .accessibilityIdentifier("talk.send")
        }
    }

    private func send() {
        guard let text = ready else { return }
        let sent = store.ask(text)
        // Sent, or refused because the words must not leave the phone: either way they
        // do not stay in the field.
        guard sent || store.notice != nil else { return }
        draft = ""
        if sent { Haptics.tap() }
    }
}

// MARK: - One turn: the question, then what came back

private struct TalkTurnView: View {
    let turn: TalkTurn
    /// The newest turn: only its choices and buttons can be pressed.
    let latest: Bool
    let choose: (TalkOption) -> Void
    let retry: () -> Void
    let openChart: (String) -> Void
    /// Nil when there are no words of the person's own to hand on.
    let openSite: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            asked
            switch turn.state {
            case .waiting:
                TalkWaiting()
            case .answered(let answer):
                TalkAnswerView(answer: answer, latest: latest, choose: choose, openChart: openChart, openSite: openSite)
                    .transition(.opacity)
            case .failed(let failure):
                failed(failure)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(Motion.reduce ? nil : .easeOut(duration: 0.2), value: turn.state)
    }

    /// The person's words, on the right, as a cut tile.
    private var asked: some View {
        VStack(alignment: .trailing, spacing: 6) {
            Text(verbatim: turn.asked)
                .font(.ui(.body))
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Palette.surfaceRaised, in: CutCorner(cut: 9))
                .textSelection(.enabled)
                .accessibilityLabel("You asked: \(turn.asked)")
                .accessibilityIdentifier("talk.asked")
            if let note = turn.note {
                Text(note).kitLabel().accessibilityIdentifier("talk.asked.note")
            }
        }
        .padding(.leading, 44)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func failed(_ failure: TalkFailure) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: failure.icon)
                    .foregroundStyle(Palette.muted)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(failure.title)
                        .font(.ui(.body, weight: .semibold))
                        .foregroundStyle(Palette.text)
                    Text(failure.detail)
                        .font(.ui(.subheadline))
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("talk.failed")
            if latest {
                Button(action: retry) { Text("Try again") }
                    .buttonStyle(CutButtonStyle(.secondary))
                    .accessibilityIdentifier("talk.retry")
                // The second choice when the chat is not answering: the site's own page.
                if let openSite {
                    Button(action: openSite) { Label("Continue on pantessa.com", systemImage: "arrow.up.right") }
                        .buttonStyle(CutButtonStyle(.quiet, flush: true))
                        .accessibilityIdentifier("talk.failed.continue")
                }
            }
        }
    }
}

/// Waiting has a shape: the mosaic builds where the answer will be. After a while one
/// quiet line says the wait is expected.
private struct TalkWaiting: View {
    static let patience: Duration = .seconds(8)
    @State private var long = false

    var body: some View {
        HStack(spacing: 12) {
            MosaicLoader(size: 28)
            if long {
                Text("Still working. Some answers take a while.")
                    .font(.ui(.subheadline))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
        }
        .frame(minHeight: 28, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(long ? "Still working. Some answers take a while." : "Waiting for the answer")
        .accessibilityIdentifier("talk.waiting")
        .task {
            try? await Task.sleep(for: Self.patience)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.reduce ? nil : .easeOut(duration: 0.2)) { long = true }
        }
    }
}

// MARK: - An answer

private struct TalkAnswerView: View {
    let answer: TalkAnswer
    let latest: Bool
    let choose: (TalkOption) -> Void
    let openChart: (String) -> Void
    let openSite: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !answer.text.isEmpty {
                TalkProse(text: answer.text)
                if answer.wasCut {
                    Text("The answer was longer. It is cut here.")
                        .font(.ui(.footnote))
                        .foregroundStyle(Palette.muted)
                        .accessibilityIdentifier("talk.cut")
                }
            } else if answer.isEmpty {
                Text("Pantessa had no answer for that. Ask it another way.")
                    .font(.ui(.body))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("talk.empty")
            }
            let added = TalkStore.addedApps(answer)
            if !added.isEmpty { addedRow(added) }
            if let symbol = answer.chart { chartRow(symbol) }
            if let clarify = answer.clarify, latest { choices(clarify) }
            if let limit = answer.limit {
                card(title: limit.title, detail: limit.detail, identifier: "talk.limit")
            } else if let site = answer.site {
                card(title: site.title, detail: site.detail, identifier: "talk.site")
            }
        }
        .onAppear {
            guard latest else { return }
            AccessibilityNotification.Announcement("Answer ready").post()
        }
    }

    private func addedRow(_ apps: [WalletApp]) -> some View {
        HStack(spacing: 8) {
            ForEach(apps) { app in AppMark(app: app, size: 24) }
            Text("Switched on: " + apps.map(\.name).joined(separator: ", "))
                .font(.ui(.footnote))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("talk.added")
    }

    private func chartRow(_ symbol: String) -> some View {
        Button { openChart(symbol) } label: {
            HStack(spacing: 10) {
                Text(verbatim: symbol)
                    .font(.mono(.body, weight: .semibold))
                    .foregroundStyle(Palette.text)
                Text("Open the chart")
                    .font(.ui(.body))
                    .foregroundStyle(Palette.violet)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.muted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(Palette.surface, in: CutCorner(cut: 9))
            .overlay(CutCorner(cut: 9).strokeBorder(Palette.hairline, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open the \(symbol) chart")
        .accessibilityIdentifier("talk.chart")
    }

    private func choices(_ clarify: TalkClarify) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if !clarify.question.isEmpty, !answer.text.contains(clarify.question) {
                Text(verbatim: clarify.question)
                    .font(.ui(.body, weight: .semibold))
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("talk.clarify.question")
            }
            ForEach(Array(clarify.options.enumerated()), id: \.element.id) { index, option in
                // The button says what pressing it sends, whenever that is more than its label.
                Button { choose(option) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: option.label)
                        if let sentence = option.sentence {
                            Text(verbatim: sentence)
                                .font(.ui(.footnote))
                                .foregroundStyle(Palette.muted)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)
                }
                .buttonStyle(TalkChoiceStyle())
                .accessibilityLabel(option.sentence.map { "\(option.label). Asks: \($0)" } ?? option.label)
                .accessibilityIdentifier("talk.clarify.\(index)")
            }
        }
    }

    /// The one calm card: what the answer is ready to do, and where.
    private func card(title: String, detail: String, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.ui(.body, weight: .semibold))
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail)
                    .font(.ui(.subheadline))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(identifier)
            if latest, let openSite {
                Button(action: openSite) {
                    Label("Continue on pantessa.com", systemImage: "arrow.up.right").frame(maxWidth: .infinity)
                }
                .buttonStyle(CutButtonStyle(.primary))
                .accessibilityIdentifier("talk.continue")
            }
        }
        .cutCard()
    }
}

/// A choice: the kit's secondary button (a hairline outline with the cut), made to hold
/// two lines of different weight. `CutButtonStyle` caps its label at two lines of one font.
private struct TalkChoiceStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let shape = CutCorner(cut: 9)
        configuration.label
            .font(.ui(.body, weight: .semibold))
            .foregroundStyle(Palette.text)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .background {
                shape.fill(configuration.isPressed ? Palette.surfaceRaised : Color.clear)
                    .overlay(shape.strokeBorder(Palette.line, lineWidth: 1))
            }
            .contentShape(shape)
            .offset(y: configuration.isPressed ? 1 : 0)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

/// An answer's words, block by block. Text only: see `TalkText`.
private struct TalkProse: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(TalkText.blocks(text).enumerated()), id: \.offset) { _, block in
                switch block {
                case .paragraph(let line):
                    words(TalkText.styled(line))
                case .heading(let line):
                    words(TalkText.styled(line, weight: .semibold))
                case .bullet(let line):
                    item("•", line)
                case .numbered(let number, let line):
                    item(number, line)
                case .fixed(let line):
                    Text(verbatim: line)
                        .font(.mono(.footnote))
                        .foregroundStyle(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pantessa: " + TalkText.spoken(text))
        .accessibilityIdentifier("talk.answer")
    }

    private func words(_ styled: AttributedString) -> some View {
        Text(styled)
            .foregroundStyle(Palette.text)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func item(_ mark: String, _ line: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: mark)
                .font(.mono(.callout))
                .foregroundStyle(Palette.muted)
            words(TalkText.styled(line))
        }
    }
}
