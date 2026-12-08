#if DEBUG
// Ask: compiled into Debug builds only and shown only while `Features.wallet` is on,
// like the trade sheet and the Wallet tab it leads to. A Release build has no Ask.
import SwiftUI
import UIKit

// Ask (2026-12-01): the prompt. One sentence in, and one of five things out:
// the trade sheet (already on its review), the send sheet (already on its review),
// a screen of the app (a chart, Receive, the wallet, its activity),
// one sentence about what to change, or pantessa.com with the words typed in.
// Ask itself signs nothing and sends nothing: it only fills in the two sheets whose
// own guards and Face ID stand between a sentence and a transaction.
//
// Squad ios-act (2026-12-01): a line under the field says what Go will do before it is
// pressed (`AskReading`); the prompt opens through `AppRouter.ask` with words typed in
// (never run); its examples fit the screen it was opened from (`AskExamples`); and the
// last sentences that led somewhere replace "Try" (`AskRecents`, never an address).

// MARK: - From a sentence to a sheet

enum AskResult {
    case trade(TradeModel)
    case send(SendModel)
    /// A screen of the app. Nothing is filled in and nothing can be signed there
    /// without the same taps as arriving by hand.
    case go(AskPlace)
    case problem(String)
    case handOff
    /// The wallet on this iPhone is not ready to sign.
    case logIn
    case nothing
}

@MainActor
struct AskRunner {
    static let noPrice = "The app has no ETH price right now. Try again in a moment."
    static let tooSmall = "That is too small an amount of ETH to send."
    static let stillOpening = "Your wallet is still opening. Try again in a moment."
    /// How long a sentence waits for a wallet that is still opening (a cold launch).
    static let openingWait: Duration = .seconds(6)

    /// The wallet on this iPhone, if there is one.
    var wallet: AppWallet?
    /// Dollars per token, from the same quotes route the charts read.
    var price: @Sendable (String) async -> Double? = { symbol in
        try? await APIClient.shared.quote(for: symbol)?.last
    }
    var makeTrade: @MainActor (AppWallet?) async -> TradeModel = { wallet in
        TradeModel(symbol: "ETH", price: nil, canPickToken: true, signer: { wallet?.signer })
    }
    var sleep: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    var makeSend: @MainActor (AppWallet) async -> SendModel = { wallet in
        SendModel(signer: { wallet.signer })
    }

    func run(_ text: String) async -> AskResult {
        switch AskReader.read(text) {
        case .empty: return .nothing
        case .handOff: return .handOff
        case .problem(let sentence): return .problem(sentence)
        case .trade(let trade): return await open(trade)
        case .send(let send): return await open(send)
        case .go(let place): return .go(place)
        }
    }

    /// Fills the trade sheet and, when the wallet is ready, asks for the price so the
    /// sheet opens on its review. The sheet's own guard checks everything after that.
    private func open(_ trade: AskTrade) async -> AskResult {
        // A wallet still opening is a ready wallet in a moment: wait, so the sheet does
        // not open on "Log in to trade" for someone who is logged in.
        _ = await settled()
        let model = await makeTrade(wallet)
        if model.price == nil { await model.refreshPrice() }
        // The pair as typed. A sheet that cannot take it says so; nothing is guessed.
        guard model.setPair(spend: trade.spend, receive: trade.receive) else {
            return .problem(GuardRefusal.unsupportedPair.sentence)
        }
        switch trade.amount {
        case .usd(let dollars):
            model.usdText = dollars
        case .token(let units):
            // The sheet is sized in dollars. An amount in ETH becomes its dollars at the
            // app's own price, rounded down to the cent; the review then shows the ETH that
            // will be sold.
            // Integration (lanes ask + fix): the trade sheet can open on EXACTLY that much
            // ETH (`TradeModel.sellExactly`), so the review shows the amount as typed. When it
            // cannot (more places than the sheet takes), the dollars path below still applies.
            if !model.sellExactly(units) {
                guard let price = model.price, price > 0,
                      let dollars = Self.dollars(ofEth: units, price: price) else { return .problem(Self.noPrice) }
                model.usdText = dollars
            }
        }
        if model.walletReady {
            await model.loadBalance()
            if model.canReview { await model.review() }
        }
        return .trade(model)
    }

    /// Fills the send sheet and runs its review. Nothing is signed.
    private func open(_ send: AskSend) async -> AskResult {
        guard let wallet else { return .logIn }
        switch await settled() {
        case .readyToSign: break
        case .needsSecondStep: return .problem(WalletStanding.secondStepSentence)
        case .opening: return .problem(Self.stillOpening)
        case .logInToSign: return .logIn
        }
        let amount: String
        switch send.amount {
        case .token(let units):
            amount = units
        case .usd(let dollars):
            // Only ETH arrives here in dollars (a dollar of USDC is already a USDC).
            guard let price = await price(send.symbol), price > 0 else { return .problem(Self.noPrice) }
            guard let units = Self.eth(forDollars: dollars, price: price) else { return .problem(Self.tooSmall) }
            amount = units
        }
        let model = await makeSend(wallet)
        model.symbol = send.symbol
        model.amountText = amount
        model.recipientText = send.to
        await model.review()
        return .send(model)
    }

    /// Where the wallet stands once it has stopped opening (or the wait ran out).
    private func settled() async -> WalletStanding {
        guard let wallet else { return .logInToSign }
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: Self.openingWait)
        while true {
            let standing = WalletStanding.of(wallet.state, mfaEnrolled: wallet.mfaEnrolled)
            guard standing == .opening, clock.now < deadline else { return standing }
            guard (try? await sleep(.milliseconds(200))) != nil else { return standing }
        }
    }

    // MARK: Pure pieces (tested)

    private static let posix = Locale(identifier: "en_US_POSIX")

    /// "0.001" ETH at 1709.9 → "1.7": dollars rounded DOWN to the cent, so a swap typed
    /// in ETH never sells more than was typed (security L10). Nil when that is nothing.
    static func dollars(ofEth units: String, price: Double) -> String? {
        guard let eth = Decimal(string: units, locale: posix), eth > 0, price.isFinite, price > 0,
              let rate = Decimal(string: String(price), locale: posix) else { return nil }
        var value = eth * rate
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 2, .down)
        return rounded > 0 ? "\(rounded)" : nil
    }

    /// "5" dollars at 1709.9 → "0.002924" ETH, rounded DOWN to six places. Nil when that is zero.
    static func eth(forDollars dollars: String, price: Double) -> String? {
        guard let usd = Decimal(string: dollars, locale: posix), usd > 0, price.isFinite, price > 0,
              let rate = Decimal(string: String(price), locale: posix) else { return nil }
        var value = usd / rate
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 6, .down)
        return rounded > 0 ? "\(rounded)" : nil
    }
}

// MARK: - The icon

enum AskGlyph {
    /// 25 pt template image: the cut tile with a prompt in it (a chevron and a cursor).
    static let image: UIImage = {
        let size = CGSize(width: 25, height: 25)
        let image = UIGraphicsImageRenderer(size: size).image { _ in
            UIColor.black.setStroke()
            let tile = TabGlyph.cut(CGRect(x: 2.5, y: 2.5, width: 20, height: 20), cut: 5)
            tile.lineWidth = 1.75
            tile.stroke()
            let chevron = UIBezierPath()
            chevron.move(to: CGPoint(x: 7.75, y: 8.75))
            chevron.addLine(to: CGPoint(x: 11.75, y: 12.5))
            chevron.addLine(to: CGPoint(x: 7.75, y: 16.25))
            chevron.lineWidth = 1.75
            chevron.lineJoinStyle = .miter
            chevron.stroke()
            let cursor = UIBezierPath()
            cursor.move(to: CGPoint(x: 13.25, y: 16.25))
            cursor.addLine(to: CGPoint(x: 17.75, y: 16.25))
            cursor.lineWidth = 1.75
            cursor.stroke()
        }
        return image.withRenderingMode(.alwaysTemplate)
    }()
}

/// The way into Ask: one icon at the top right of Markets and Wallet, opposite the
/// account button. It owns the prompt and the sheet a sentence leads to.
///
/// `AppRouter.ask` is answered here: the icon that is on screen, with nothing over it,
/// opens the prompt with the request's words typed in and clears the request.
struct AskButton: View {
    /// Where the icon sits, so the prompt's examples fit: a market's chart, a holding.
    var context: AskContext?
    /// Beside other icons in one toolbar group: the glyph alone, sized like a system
    /// icon (the bar gives it its target). Alone in its own `ToolbarItem`, leave it false.
    var compact = false
    @Environment(AppWallet.self) private var wallet: AppWallet?
    @Environment(Account.self) private var account
    /// Optional: a harness that shows a screen by itself has no router.
    @Environment(AppRouter.self) private var router: AppRouter?
    /// The app's one read of the wallet, read again after a sheet Ask opened has closed.
    @Environment(WalletStore.self) private var store: WalletStore?

    @State private var prompt: Prompt?
    @State private var next: Destination?
    @State private var open: Destination?
    @State private var showLogIn = false
    @State private var showWalletLogIn = false
    /// The sheet now open (or just closed) is the send sheet.
    @State private var openedSend = false
    /// The send sheet Ask opened, kept until it closes so the Wallet tab can show the send.
    @State private var sendModel: SendModel?
    @State private var probe = AskProbe()
    /// Counts the times this icon came on screen, so a waiting request is looked at again.
    @State private var arrivals = 0

    /// One opening of the prompt: the words typed in and where it was opened from.
    struct Prompt: Identifiable {
        let id = UUID()
        var text = ""
        var context: AskContext?
        /// The words came from a link, the Home Screen action or an intent.
        var fromOutside = false
        /// Only the `-ask … -askGo YES` launch arguments set this. Never the router.
        var runAtOnce = false
    }

    /// What the prompt closes into.
    enum Destination: Identifiable {
        case trade(TradeModel)
        case send(SendModel)
        case place(AskPlace)
        case logIn

        var id: String {
            switch self {
            case .trade: return "trade"
            case .send: return "send"
            case .place: return "place"
            case .logIn: return "logIn"
            }
        }
    }

    private struct Waiting: Equatable {
        let request: UUID?
        let arrivals: Int
    }

    var body: some View {
        Button { prompt = Prompt(context: context) } label: {
            Image(uiImage: AskGlyph.image)
                .frame(minWidth: compact ? nil : 44, minHeight: compact ? nil : 44)
                .contentShape(Rectangle())
                .background { AskProbeView(probe: probe) { arrivals += 1 }.allowsHitTesting(false).accessibilityHidden(true) }
        }
        .accessibilityLabel("Ask")
        .accessibilityHint("Type what you want to do")
        .accessibilityIdentifier("ask-button")
        // The prompt closes first; what it led to opens once it is gone.
        .sheet(item: $prompt, onDismiss: present) { prompt in
            AskSheet(runner: runner, text: prompt.text, context: prompt.context, runAtOnce: prompt.runAtOnce,
                     fromOutside: prompt.fromOutside) { destination in
                next = destination
                self.prompt = nil
            }
            .tint(Palette.violet)
        }
        .sheet(item: $open, onDismiss: readWalletAgain) { destination in
            switch destination {
            case .trade(let model):
                TradeSheet(model: model).task { await model.keepPriceFresh() }.tint(Palette.violet)
            case .send(let model):
                SendSheet(model: model).tint(Palette.violet)
            case .place, .logIn:
                EmptyView()
            }
        }
        .accountFlow(isPresented: $showLogIn, reason: .manual)
        .sheet(isPresented: $showWalletLogIn) {
            NavigationStack {
                AccountFlow(reason: .wallet)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showWalletLogIn = false } }
                    }
            }
            .tint(Palette.violet)
        }
        .onChange(of: wallet?.address) { _, ready in
            if ready != nil { showWalletLogIn = false }
        }
        .task {
            // `-ask "<sentence>"`: open the prompt once, on the first screen that has the icon.
            if let text = AskDebug.takeLaunchText() {
                prompt = Prompt(text: AskSeed.clean(text), context: context, runAtOnce: AskDebug.launchGo)
            } else if let request = AskDebug.takeRouteRequest() {
                // `-askRoute` / `-askContext`: the same request any screen or link makes.
                // Its own task: it must outlive this icon leaving the screen.
                let router = router
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(DebugLaunch.askRouteAfter))
                    router?.openAsk(request.text, context: request.context)
                }
            }
        }
        .task(id: Waiting(request: router?.ask?.id, arrivals: arrivals)) { await answerRouter() }
    }

    /// `AppRouter.ask`: the words are TYPED into the prompt and nothing more. Only the
    /// icon on screen answers, and only once nothing is over it: a request that arrives
    /// while a sheet is closing waits for it; one that arrives over a trade or send
    /// sheet never interrupts it (`MarketsView` forgets a request nobody answered).
    private func answerRouter() async {
        guard let router, let request = router.ask else { return }
        for _ in 0..<24 {
            guard !Task.isCancelled, router.ask?.id == request.id else { return }
            if probe.isFront, prompt == nil, open == nil, next == nil, !showLogIn, !showWalletLogIn {
                router.ask = nil
                prompt = Prompt(text: AskSeed.clean(request.text), context: request.context ?? context,
                                fromOutside: request.fromOutside)
                return
            }
            try? await Task.sleep(for: .milliseconds(125))
        }
    }

    private var runner: AskRunner {
        var runner = AskRunner(wallet: wallet)
        // `-tradeDemo` / `-sendDemo`: the sheets from fixtures, nothing sent.
        if DebugLaunch.tradeDemo != nil { runner.makeTrade = { _ in await TradeDemo.model("entry") } }
        if DebugLaunch.sendDemo != nil {
            runner.makeSend = { _ in await SendDemo.model("entry") }
            runner.price = { _ in 1709.9 }
        }
        return runner
    }

    private func present() {
        guard let destination = next else { return }
        next = nil
        switch destination {
        case .logIn:
            if account.isConnected { showWalletLogIn = true } else { showLogIn = true }
        case .place(let place):
            // Only the router moves between screens. It puts a person in front of one.
            switch place {
            case .chart(let symbol): router?.openChart(symbol)
            case .receive: router?.openWallet(.receive)
            case .wallet: router?.openWallet()
            case .activity: router?.openWallet(.activity)
            }
        case .trade:
            openedSend = false
            open = destination
        case .send(let model):
            openedSend = true
            sendModel = model
            open = destination
        }
    }

    /// A swap or a send made through Ask changes what the wallet holds: the shared read
    /// is made again when the sheet closes, so the Wallet tab and the chart are not left
    /// showing the balance from before. It only reads.
    private func readWalletAgain() {
        guard let store, let address = wallet?.address ?? account.address else { return }
        let sent = openedSend
        // Integration (lanes ask + wallet): a confirmed send shows on the Wallet tab at once.
        if let model = sendModel { store.noteSent(by: model, shown: address) }
        sendModel = nil
        Task {
            if sent { await store.loadAfterSend(address) } else { await store.load(address, fresh: true) }
        }
    }
}

// MARK: - Is this icon the one on screen?

/// Holds the small UIKit view behind an Ask icon. Tabs that are not picked and pages
/// under a pushed page keep their SwiftUI state alive, so "appeared" is not enough to
/// know which icon a person is looking at: the view's own window is.
@MainActor
final class AskProbe {
    weak var view: UIView?

    /// In a window, and inside whatever is on top of it (no sheet or cover over it).
    var isFront: Bool {
        guard let view, let window = view.window, var top = window.rootViewController else { return false }
        while let over = top.presentedViewController { top = over }
        return view.isDescendant(of: top.view)
    }
}

private struct AskProbeView: UIViewRepresentable {
    let probe: AskProbe
    let arrived: () -> Void

    final class Marker: UIView {
        var arrived: (() -> Void)?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, let arrived else { return }
            // Not during the layout pass that moved it.
            DispatchQueue.main.async(execute: arrived)
        }
    }

    func makeUIView(context: Context) -> Marker {
        let view = Marker()
        view.isUserInteractionEnabled = false
        view.arrived = arrived
        probe.view = view
        return view
    }

    func updateUIView(_ view: Marker, context: Context) {
        view.arrived = arrived
        probe.view = view
    }
}

// MARK: - The prompt

struct AskSheet: View {
    let runner: AskRunner
    /// Where the prompt was opened from: its examples are about that market or holding.
    let context: AskContext?
    /// Only the `-askGo YES` launch argument: run the launch sentence once the prompt is open.
    let runAtOnce: Bool
    /// Called when a sentence leads somewhere else: the prompt then closes.
    let leave: (AskButton.Destination) -> Void
    /// The words the prompt opened with when they came from outside the app (a link, the
    /// Home Screen action, an intent); nil otherwise. While the field still holds them
    /// unchanged, the prompt says where they came from.
    private let outsideWords: String?
    static let outsideSentence = "These words came from a link. Read them before you press Go."

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    /// At the largest text sizes the second line under the field pushed Go under the
    /// keyboard (lane qa): there, the one line that reads the sentence back is enough.
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var text: String
    @State private var outcome: Outcome = .none
    @State private var working = false
    @State private var recents = AskRecentsStore.shared
    @FocusState private var focused: Bool

    /// `text` is typed into the field. It is never run from here: only Go, Return, or
    /// the debug launch argument runs a sentence.
    init(runner: AskRunner, text: String = "", context: AskContext? = nil, runAtOnce: Bool = false,
         fromOutside: Bool = false, leave: @escaping (AskButton.Destination) -> Void) {
        let cleaned = AskSeed.clean(text)
        self.outsideWords = fromOutside && !cleaned.isEmpty ? cleaned : nil
        self.runner = runner
        self.context = context
        self.runAtOnce = runAtOnce
        self.leave = leave
        _text = State(initialValue: AskSeed.clean(text))
    }

    enum Outcome: Equatable {
        case none
        case problem(String)
        /// The sentence that was handed off, as typed.
        case handOff(String)
        case logIn
    }

    static let handOffSentence = AskReading.siteLine
    static let handOffDetail = "It opens with your words typed in. You sign there, in your own wallet."
    static let logInSentence = "Log in to your wallet to send from this iPhone."

    /// What Go would do with the words in the field right now. The reader is pure and
    /// instant, so this is read on every keystroke.
    private var reading: AskReading? { AskReading.of(text) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 10) {
                        TextField("What do you want to do?", text: $text, axis: .vertical)
                            .font(.ui(.title3))
                            .foregroundStyle(Palette.text)
                            .lineLimit(1...5)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.asciiCapable)
                            .submitLabel(.go)
                            .focused($focused)
                            .disabled(working)
                            .accessibilityIdentifier("ask.field")
                        Hairline()
                        if let outsideWords, text == outsideWords {
                            Text(Self.outsideSentence)
                                .font(.ui(.footnote, weight: .medium))
                                .foregroundStyle(Palette.magenta)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("ask.outside")
                        }
                        if outcome == .none, let reading {
                            readingLine(reading)
                        }
                    }
                    result
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
            .background(Palette.background)
            .toolbarBackground(Palette.background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .navigationTitle("Ask")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
        }
        .onAppear { focused = true }
        // Return on the keyboard, at the end of the words, runs the sentence (a tall field
        // would add a line instead). A line break from a paste never runs anything.
        .onChange(of: text) { old, new in
            switch AskField.change(from: old, to: new) {
            case .run(let sentence):
                text = sentence
                go()
            case .flattened(let words):
                text = words
            case .typed:
                if outcome != .none, !working { outcome = .none }
            }
        }
        .task {
            if runAtOnce, !text.isEmpty { go() }
            // `-askPaste "<text>"`: one second in, the field gets that text in ONE change,
            // as a paste does.
            if let pasted = DebugLaunch.askPaste {
                try? await Task.sleep(for: .seconds(1))
                text = pasted
            }
        }
    }

    /// The sentence read back, and where it happens. One quiet block under the field's
    /// hairline; it is the only thing on the sheet that changes as the person types.
    private func readingLine(_ reading: AskReading) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(reading.line)
                .font(.ui(.subheadline, weight: .medium))
                .foregroundStyle(reading.kind == .problem ? Palette.muted : Palette.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("ask.reading")
            if let detail = reading.detail, !typeSize.isAccessibilitySize {
                Text(detail)
                    .font(.ui(.footnote))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("ask.reading.detail")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 2)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var result: some View {
        switch outcome {
        case .handOff(let asked):
            VStack(alignment: .leading, spacing: 12) {
                Text(Self.handOffSentence)
                    .font(.ui(.body, weight: .semibold)).foregroundStyle(Palette.text)
                Text(Self.handOffDetail)
                    .font(.ui(.subheadline)).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    // The ONE place Ask opens pantessa.com: this button, under a tap. The
                    // words are kept only now, and only if they pass the stricter rule
                    // for words the app itself did not understand.
                    recents.remember(asked, handedOff: true)
                    openURL(Site.ask(asked))
                } label: {
                    Label("Continue on pantessa.com", systemImage: "arrow.up.right").frame(maxWidth: .infinity)
                }
                .buttonStyle(CutButtonStyle(.primary))
                .accessibilityIdentifier("ask.handoff")
            }
            .accessibilityElement(children: .contain)
        case .logIn:
            Text(Self.logInSentence)
                .font(.ui(.body)).foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
            Button { leave(.logIn) } label: { Text("Log in").frame(maxWidth: .infinity) }
                .buttonStyle(CutButtonStyle(.primary))
                .accessibilityIdentifier("ask.login")
        case .problem(let sentence):
            Text(sentence)
                .font(.ui(.subheadline, weight: .medium)).foregroundStyle(Palette.magenta)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("ask.problem")
            goButton
        case .none:
            goButton
            if text.isEmpty { suggestions }
        }
    }

    /// Before anything is typed: sentences about the screen the prompt was opened from,
    /// else the last sentences that led somewhere, else three or four to try.
    @ViewBuilder private var suggestions: some View {
        if context == nil, !recents.list.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Recent").kitLabel()
                    Spacer()
                    // The kit's quiet button (violet words), at the label's size, with a
                    // full-height target that does not push the list down.
                    Button { recents.clear() } label: {
                        Text("Clear")
                            .font(.ui(.footnote, weight: .semibold))
                            .foregroundStyle(Palette.violet)
                            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, -14)
                    .accessibilityLabel("Clear recent sentences")
                        .accessibilityIdentifier("ask.recents.clear")
                }
                .padding(.bottom, 4)
                ForEach(recents.list, id: \.self) { sentence in
                    suggestion(sentence)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("ask.recents")
        } else {
            let list = AskExamples.list(for: context)
            VStack(alignment: .leading, spacing: 0) {
                Text(list.title).kitLabel().padding(.bottom, 4)
                ForEach(list.sentences, id: \.self) { sentence in
                    suggestion(sentence)
                }
            }
        }
    }

    /// A sentence that fills the field when tapped. It never runs.
    private func suggestion(_ sentence: String) -> some View {
        Button {
            text = sentence
            focused = true
        } label: {
            Text(sentence.hasSuffix(" ") ? sentence + "0x\u{2026}" : sentence)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(CutButtonStyle(.quiet, flush: true))
    }

    private var goButton: some View {
        Button { go() } label: {
            Group {
                if working { BusyLabel(text: "Working", tint: Palette.onFill) } else { Text("Go") }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(CutButtonStyle(.primary))
        .disabled(working || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        .accessibilityIdentifier("ask.go")
    }

    private func go() {
        let asked = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !working, !asked.isEmpty else { return }
        working = true
        focused = false
        Task {
            let result = await runner.run(asked)
            working = false
            switch result {
            case .trade(let model):
                recents.remember(asked)
                leave(.trade(model))
            case .send(let model):
                // A send has an address in it: `remember` would refuse it, so it is not offered.
                leave(.send(model))
            case .go(let place):
                recents.remember(asked)
                leave(.place(place))
            case .problem(let sentence):
                outcome = .problem(sentence)
                focused = true
            // Security M4: Go only SHOWS the way to pantessa.com. Nothing is opened and
            // nothing is kept until the person taps that button (`result`, `.handOff`).
            case .handOff: outcome = .handOff(asked)
            case .logIn: outcome = .logIn
            case .nothing: outcome = .none
            }
        }
    }
}

// MARK: - Debug launch

enum AskDebug {
    @MainActor private static var taken = false
    @MainActor private static var routed = false

    /// `-ask "swap $5 of ETH to USDC"`: the sentence the prompt opens with.
    static var launchText: String? { DebugLaunch.ask }
    /// `-askGo YES`: run it as soon as the prompt is open.
    static var launchGo: Bool { DebugLaunch.askGo }

    /// The launch sentence, once: the first Ask icon on screen opens the prompt with it.
    @MainActor static func takeLaunchText() -> String? {
        guard !taken, let text = launchText else { return nil }
        taken = true
        return text
    }

    /// `-askRoute "<sentence>"` and/or `-askContext market:AAPL|holding:USDC:42161`, once:
    /// the first Ask icon on screen asks the ROUTER to open the prompt, as another screen
    /// or a link would. The words are typed in; nothing runs.
    @MainActor static func takeRouteRequest() -> AskRequest? {
        guard !routed, DebugLaunch.askRoute != nil || DebugLaunch.askContext != nil else { return nil }
        routed = true
        return AskRequest(text: DebugLaunch.askRoute ?? "", context: DebugLaunch.askContext.flatMap(context))
    }

    /// "market:AAPL" · "holding:USDC:42161". Nil for anything else.
    static func context(_ raw: String) -> AskContext? {
        let parts = raw.split(separator: ":").map(String.init)
        switch (parts.first, parts.count) {
        case ("market", 2): return .market(symbol: parts[1], price: nil)
        case ("holding", 3): return Int(parts[2]).map { .holding(symbol: parts[1], chainId: $0) }
        default: return nil
        }
    }
}
#endif
