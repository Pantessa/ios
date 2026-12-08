import SwiftUI

/// The asset chat: one open room per market, opened from the chart's bar. Anyone reads it;
/// a connected account writes. The same room as pantessa.com/t/<SYMBOL>?tab=chat.
///
/// Clean first: lines of text, no bubbles, no avatars, no reactions. A message is plain
/// text and is drawn as plain text: an address in it is never a link.
struct ChatSheet: View {
    let symbol: String

    @Environment(Account.self) private var account
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    @State private var store: ChatStore
    @State private var draft = ""
    @State private var showLogin = false
    @State private var detent: PresentationDetent = .medium
    @FocusState private var typing: Bool

    init(symbol: String) {
        self.symbol = symbol
        #if DEBUG
        if let demo = ChatDemo.messages(DebugLaunch.chatDemo, symbol: symbol) {
            _store = State(initialValue: ChatStore(symbol: symbol, demo: demo))
            return
        }
        #endif
        _store = State(initialValue: ChatStore(symbol: symbol))
    }

    /// An access key (the old way to connect) is not a login the chat takes.
    private var canWrite: Bool {
        #if DEBUG
        if DebugLaunch.chatDemo == "writer" { return true }
        #endif
        return account.bearer != nil && account.method != .key
    }

    private var viewer: String? {
        #if DEBUG
        if DebugLaunch.chatDemo == "writer" { return ChatDemo.me }
        #endif
        return canWrite ? account.address : nil
    }

    private var ready: String? { store.isSending ? nil : ChatRules.clean(draft) }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Palette.hairline).frame(height: 1)
            room
            Rectangle().fill(Palette.hairline).frame(height: 1)
            footer
        }
        .background(Palette.background)
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .presentationBackground(Palette.background)
        // Read only while the room is on screen and the app is in front.
        .task(id: scenePhase == .active) {
            guard scenePhase == .active else { return }
            await store.run()
        }
        // Typing takes the whole sheet, so the room stays readable above the keyboard.
        .onChange(of: typing) { _, now in if now { detent = .large } }
        .onChange(of: store.problem) { _, problem in
            // The site no longer knows this iPhone: one signed-out state everywhere.
            if problem == .signedOut, account.isConnected, account.method != .key { account.connectionEnded() }
        }
        .accountFlow(isPresented: $showLogin, reason: .manual)
    }

    // MARK: Pieces

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(symbol)
                .font(.mono(.headline, weight: .semibold))
                .foregroundStyle(Palette.text)
            Text("Chat")
                .font(.ui(.headline))
                .foregroundStyle(Palette.muted)
            Spacer()
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Palette.muted)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Close chat")
            .accessibilityIdentifier("chat.close")
        }
        .padding(.leading, 16)
        .padding(.trailing, 4)
        .padding(.top, 14)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var room: some View {
        switch store.phase {
        case .loading:
            MosaicLoader().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .noRoom:
            notice(icon: "bubble.left", title: "No chat for \(symbol)", detail: "Chat opens on the markets Pantessa charts.")
        case .failed(let message):
            notice(icon: "wifi.slash", title: "Chat did not load", detail: message)
        case .loaded where store.messages.isEmpty:
            notice(icon: "bubble.left", title: "Nobody has said anything yet", detail: "Say the first thing about \(symbol). Messages are public.")
        case .loaded:
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    Text("Open to everyone. Messages are public and are not advice.")
                        .font(.ui(.footnote))
                        .foregroundStyle(Palette.muted)
                    ForEach(store.messages) { message in
                        ChatLine(message: message, mine: ChatRules.canRemove(message, viewer: viewer)) {
                            Task { await store.remove(message, token: account.bearer) }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // Opens on the newest message and stays there as new ones arrive, unless the
            // person scrolled up to read.
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private func notice(icon: String, title: String, detail: String) -> some View {
        ChartMessage(icon: icon, title: title, detail: detail)
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var footer: some View {
        if store.phase == .noRoom {
            EmptyView()
        } else if canWrite {
            composer
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Button { showLogin = true } label: {
                    Text("Log in to write").frame(maxWidth: .infinity)
                }
                .buttonStyle(CutButtonStyle(.secondary))
                .accessibilityIdentifier("chat.login")
                if account.method == .key {
                    Text("An access key reads your links. Writing in a chat needs a login.")
                        .font(.ui(.footnote))
                        .foregroundStyle(Palette.muted)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let problem = store.problem {
                Text(problem.message)
                    .font(.ui(.footnote))
                    .foregroundStyle(Palette.magenta)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("chat.problem")
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Say something about \(symbol)", text: $draft, axis: .vertical)
                    .lineLimit(1...4)
                    .font(.ui(.body))
                    .foregroundStyle(Palette.text)
                    .tint(Palette.violet)
                    .submitLabel(.send)
                    .focused($typing)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 11)
                    .background(Palette.surface, in: CutCorner(cut: 9))
                    .overlay(CutCorner(cut: 9).strokeBorder(Palette.hairline, lineWidth: 1))
                    .accessibilityIdentifier("chat.field")
                    // A message is one line: Return sends it.
                    .onChange(of: draft) { _, text in
                        guard text.contains(where: \.isNewline) else {
                            if store.problem != nil { store.clearProblem() }
                            return
                        }
                        draft = text.filter { !$0.isNewline }
                        send()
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
                .accessibilityLabel("Send")
                .accessibilityIdentifier("chat.send")
            }
            // The count shows only near the end of the line.
            if draft.count > ChatRules.bodyMax - 100 {
                Text("\(draft.count) / \(ChatRules.bodyMax)")
                    .font(.mono(.caption))
                    .monospacedDigit()
                    .foregroundStyle(draft.count > ChatRules.bodyMax ? Palette.magenta : Palette.muted)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func send() {
        guard ready != nil else { return }
        let text = draft
        Task {
            if await store.send(text, token: account.bearer), draft == text { draft = "" }
        }
    }
}

/// One message: who, how long ago, and the words.
private struct ChatLine: View {
    let message: ChatMessage
    /// Written by the account on this iPhone: named in the brand's violet, and removable.
    let mine: Bool
    let remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: message.authorLabel)
                    .font(.mono(.caption, weight: .semibold))
                    .foregroundStyle(mine ? Palette.violet : Palette.label)
                    .lineLimit(1)
                Text(ChatRules.age(message.date))
                    .font(.mono(.caption))
                    .foregroundStyle(Palette.muted)
            }
            // `verbatim`: never Markdown, never a link.
            Text(verbatim: message.body)
                .font(.ui(.body))
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .contextMenu {
            Button { UIPasteboard.general.string = message.body } label: { Label("Copy", systemImage: "doc.on.doc") }
            if mine {
                Button(role: .destructive, action: remove) { Label("Remove", systemImage: "trash") }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(message.authorLabel), \(ChatRules.age(message.date)): \(message.body)")
        .accessibilityActions {
            if mine { Button("Remove", action: remove) }
        }
    }
}

#if DEBUG
/// Sample rooms for screenshots and UI tests (`-chatDemo sample|writer|empty`). They talk to nothing.
enum ChatDemo {
    static let me = "0x8f3a41c07d2be95a66f01c2d94e7b35a0c1d2e4f"

    static func messages(_ name: String?, symbol: String) -> [ChatMessage]? {
        guard let name else { return nil }
        if name == "empty" { return [] }
        let now = Date().timeIntervalSince1970 * 1000
        func line(_ id: String, _ author: String, _ label: String, _ body: String, _ minutesAgo: Double) -> ChatMessage {
            ChatMessage(id: id, author: author, authorLabel: label, body: body, at: now - minutesAgo * 60_000)
        }
        return [
            line("demo000001", "0x1c9e5b0a77d4f2e3a6b8c0d1e2f3a4b5c6d7e8f9", "0x1c9e…e8f9", "Daily closed back above the 50-day. Watching whether it holds on a retest.", 184),
            line("demo000002", "0x52a0c3d4e5f60718293a4b5c6d7e8f9012345678", "@mosaic", "Volume was thin on that close though.", 171),
            line("demo000003", me, "0x8f3a…2e4f", "Agree on volume. I kept a level at the prior high and I'm waiting.", 43),
            line("demo000004", "0x52a0c3d4e5f60718293a4b5c6d7e8f9012345678", "@mosaic", "Funding flipped positive an hour ago.", 6),
            line("demo000005", "0x77b1d2e3f4a5968778695a4b3c2d1e0f9a8b7c6d", "0x77b1…7c6d", "First time looking at \(symbol) in a month. What changed?", 0.3),
        ]
    }
}
#endif
