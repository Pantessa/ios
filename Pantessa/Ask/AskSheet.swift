import SwiftUI
import UIKit

// Ask (2026-12-01): the prompt. One sentence in, and one of five things out:
// the trade sheet (already on its review), the send sheet (already on its review),
// a screen of the app (a chart, Receive, the wallet, its activity),
// one sentence about what to change, or an answer in the app (it was pantessa.com in the
// browser until 2026-12-08).
// Ask itself signs nothing and sends nothing: it only fills in the two sheets whose
// own guards and Face ID stand between a sentence and a transaction.
//
// Squad ios-act (2026-12-01): a line under the field says what Go will do before it is
// pressed (`AskReading`); the prompt opens through `AppRouter.ask` with words typed in
// (never run); its examples fit the screen it was opened from (`AskExamples`); and the
// last sentences that led somewhere replace "Try" (`AskRecents`, never an address).
//
// Squad ios-seamless (2026-12-08): the prompt is the app's chat bar. The field sits on the
// keyboard with Go beside it and the person's apps under it (`AppStrip`); a sentence the
// phone does not run itself is answered in the app (`TalkScreen`) instead of being handed
// to the browser; and a request the person submitted in the app's own bar is run at once
// (`AskRequest.submit`). Words from outside the app are still typed and never run.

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
        TradeModel(symbol: "ETH", price: nil, signer: { wallet?.signer })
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
        model.side = trade.spend == "ETH" ? .sell : .buy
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
        /// Run the words as soon as the prompt is open, as if Go were pressed: the
        /// `-ask … -askGo YES` launch arguments, and a request the person submitted in the
        /// app's own bar (`AskRequest.submit`). Never words from outside the app.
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
                     fromOutside: prompt.fromOutside, address: wallet?.address ?? account.address) { destination in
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
        #if DEBUG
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
                    if request.fromOutside, request.submit {
                        // `-askOutside YES -askSubmit YES`: the pair `openAsk` refuses, put
                        // on the router as it is. The prompt must refuse it by itself.
                        router?.ask = request
                    } else {
                        router?.openAsk(request.text, context: request.context, fromOutside: request.fromOutside,
                                        submit: request.submit)
                    }
                }
            }
        }
        #endif
        .task(id: Waiting(request: router?.ask?.id, arrivals: arrivals)) { await answerRouter() }
    }

    /// `AppRouter.ask`: the words are TYPED into the prompt. Only the icon on screen
    /// answers, and only once nothing is over it: a request that arrives while a sheet is
    /// closing waits for it; one that arrives over a trade or send sheet never interrupts
    /// it (`MarketsView` forgets a request nobody answered).
    ///
    /// A request the person SUBMITTED in the app's own bar is then run as if Go were
    /// pressed (`AskSubmit.runs`): a swap or a send still stops on its review, a question
    /// opens on its answer, and a sentence that only goes somewhere goes there with no
    /// prompt flashing by. Words from outside the app are never run.
    private func answerRouter() async {
        guard let router, let request = router.ask else { return }
        for _ in 0..<24 {
            guard !Task.isCancelled, router.ask?.id == request.id else { return }
            if probe.isFront, prompt == nil, open == nil, next == nil, !showLogIn, !showWalletLogIn {
                router.ask = nil
                let asked = Prompt(answering: request, on: context)
                if asked.runAtOnce, case .go(let place) = AskReader.read(asked.text) {
                    AskRecentsStore.shared.remember(asked.text)
                    next = .place(place)
                    present()
                } else {
                    prompt = asked
                }
                return
            }
            try? await Task.sleep(for: .milliseconds(125))
        }
    }

    private var runner: AskRunner {
        var runner = AskRunner(wallet: wallet)
        #if DEBUG
        // `-tradeDemo` / `-sendDemo`: the sheets from fixtures, nothing sent.
        if DebugLaunch.tradeDemo != nil { runner.makeTrade = { _ in await TradeDemo.model("entry") } }
        if DebugLaunch.sendDemo != nil {
            runner.makeSend = { _ in await SendDemo.model("entry") }
            runner.price = { _ in 1709.9 }
        }
        #endif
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

// MARK: - A screen with no icon

extension View {
    /// This screen answers `AppRouter.ask` with no Ask icon on it: the prompt opens from
    /// here for the bar's Return, an app's sentence, a link or the Home Screen action. It
    /// is the icon's own presenter, unseen and untouchable, so everything the icon does
    /// (the review sheets, the log-in, the wallet read again afterwards) is the same.
    ///
    /// One per screen is enough, and one at the app's root would do for every screen: the
    /// answerer that is in front, with nothing over it, takes the request, and only one does.
    func answersAsk(context: AskContext? = nil) -> some View {
        background {
            AskButton(context: context)
                .opacity(0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Submitted words

/// May a request's words be run with no further tap?
///
/// Only when the person typed them in the app's own bar and pressed Return there
/// (`AskRequest.submit`), and never when they came from outside the app: a link, the Home
/// Screen action, an intent. `AppRouter.openAsk` already drops `submit` for those; this
/// is the prompt's own refusal, for a request that was put on the router any other way.
/// Words too long for the reader, or empty once cleaned, are not run either.
enum AskSubmit {
    static func runs(_ request: AskRequest) -> Bool {
        request.submit && !request.fromOutside && !AskSeed.clean(request.text).isEmpty
    }
}

extension AskButton.Prompt {
    /// The prompt a router request opens, on the screen whose icon answered it.
    init(answering request: AskRequest, on context: AskContext?) {
        self.init(text: AskSeed.clean(request.text), context: request.context ?? context,
                  fromOutside: request.fromOutside, runAtOnce: AskSubmit.runs(request))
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

/// One question on its way to an answer in the app.
struct AskQuestion: Hashable, Identifiable {
    let id = UUID()
    let text: String
}

/// The prompt, as the app's chat bar. Bottom to top, the way a thumb meets it:
///   the keyboard
///   the person's apps, as marks
///   the field, with Go beside it
///   one line that reads the sentence back (only once something is typed)
///   sentences to try: about the screen it was opened from, the recent ones, or a picked
///   app's own. They sit on the field and only ever fill it.
///   at the top, the sheet's name and the way out.
/// Nothing else is on the sheet at rest.
///
/// A question the phone does not run itself is answered on the same sheet: `TalkScreen`
/// (lane talk) takes the sheet over, with its own head, conversation and field. The head
/// here is drawn to the same measure as Talk's, and both fields sit on the keyboard, so
/// the way out and the field stay where they were when the answer arrives.
struct AskSheet: View {
    let runner: AskRunner
    /// Where the prompt was opened from: its examples are about that market or holding.
    let context: AskContext?
    /// Run the opening words once the prompt is open: the `-askGo YES` launch argument, or
    /// a request the person submitted in the app's own bar. Never words from outside.
    let runAtOnce: Bool
    /// The connected wallet, if any: the sentences its apps offer are read for it.
    let address: String?
    /// Called when a sentence leads somewhere else: the prompt then closes.
    let leave: (AskButton.Destination) -> Void
    /// The words the prompt opened with when they came from outside the app (a link, the
    /// Home Screen action, an intent); nil otherwise. While the field still holds them
    /// unchanged, the prompt says where they came from.
    private let outsideWords: String?
    static let outsideSentence = "These words came from a link. Read them before you press Go."

    @Environment(\.dismiss) private var dismiss
    /// At the largest text sizes the second line pushed the field off the screen (lane
    /// qa, squad ios-act): there, the one line that reads the sentence back is enough.
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var text: String
    @State private var outcome: Outcome = .none
    @State private var working = false
    @State private var recents = AskRecentsStore.shared
    /// The apps that are on. Read by the strip; sent along with a question.
    @State private var apps = AskApps.store
    /// The app whose sentences are showing.
    @State private var picked: WalletApp?
    @State private var picking = false
    /// The question being answered in the app, if one is: `TalkScreen` has the sheet.
    @State private var answering: AskQuestion?
    @FocusState private var focused: Bool

    /// `text` is typed into the field. It is never run from here unless `runAtOnce` says
    /// so, and `runAtOnce` is refused for words from outside the app whoever passed it.
    init(runner: AskRunner, text: String = "", context: AskContext? = nil, runAtOnce: Bool = false,
         fromOutside: Bool = false, address: String? = nil, leave: @escaping (AskButton.Destination) -> Void) {
        let cleaned = AskSeed.clean(text)
        let runs = runAtOnce && !fromOutside && !cleaned.isEmpty
        self.outsideWords = fromOutside && !cleaned.isEmpty ? cleaned : nil
        self.runner = runner
        self.context = context
        self.runAtOnce = runs
        self.address = address
        self.leave = leave
        _text = State(initialValue: cleaned)
        // A submitted question opens on its answer, with no prompt flashing by first.
        _answering = State(initialValue: runs && AskReader.read(cleaned) == .handOff ? AskQuestion(text: cleaned) : nil)
        #if DEBUG
        // `-askApp uniswap`: that app picked when the prompt opens.
        _picked = State(initialValue: AskDebug.pickedApp)
        #endif
    }

    enum Outcome: Equatable {
        case none
        case problem(String)
        case logIn
    }

    static let placeholder = "Ask anything"
    static let logInSentence = "Log in to your wallet to send from this iPhone."

    /// What Go would do with the words in the field right now. The reader is pure and
    /// instant, so this is read on every keystroke.
    private var reading: AskReading? { AskReading.of(text) }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ZStack {
            if let answering {
                // The answer: the site's chat, in the app. It closes the sheet itself, and
                // offers pantessa.com itself where an answer needs a signature. Its words
                // were submitted by the person (Go, or Return in the app's own bar).
                // "Open the chart" in an answer leaves the way "chart ETH" does: the sheet
                // closes, then the router opens that chart.
                TalkScreen(question: answering.text, apps: apps.on, context: context,
                           onOpenChart: { leave(.place(.chart($0))) })
                    .id(answering.id)
                    .transition(.opacity)
            } else {
                prompt.transition(.opacity)
            }
        }
        .background(Palette.background.ignoresSafeArea())
        .animation(Motion.reduce ? nil : .easeOut(duration: 0.18), value: answering)
        .sheet(isPresented: $picking) {
            AppPicker(store: apps).tint(Palette.violet)
        }
        .onAppear { if answering == nil { focused = true } }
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
                // The words changed: the app's sentences have done their work.
                if picked != nil { picked = nil }
            }
        }
        .onChange(of: apps.on) { _, on in
            if let picked, !on.contains(picked) { self.picked = nil }
        }
        // The sentences the site offers this wallet for the picked app. A public read,
        // made only once a person picks an app. Nothing is read for a wallet not connected.
        .task(id: picked) {
            if picked != nil, let address { await apps.load(address) }
        }
        .task {
            if runAtOnce {
                // Already on its answer (see `init`): only the keeping is left to do.
                if answering == nil { go() } else { recents.remember(text, handedOff: true) }
            }
            #if DEBUG
            // `-askPaste "<text>"`: one second in, the field gets that text in ONE change,
            // as a paste does.
            if let pasted = DebugLaunch.askPaste {
                try? await Task.sleep(for: .seconds(1))
                text = pasted
            }
            #endif
        }
    }

    // MARK: The prompt

    private var prompt: some View {
        VStack(spacing: 0) {
            head
            Hairline()
            ScrollView {
                offered
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                    .padding(.bottom, 8)
            }
            // The sentences sit on the field, where the thumb is, not under the head.
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            // The bar is measured first and the sentences get what is left. Sharing the
            // height evenly squeezed the field at the largest text sizes.
            bar.layoutPriority(1)
        }
    }

    /// The sheet's name and the way out, to the measure of Talk's head: the answer takes
    /// the sheet over without the way out moving.
    private var head: some View {
        HStack(spacing: 6) {
            Text("Ask")
                .font(.ui(.headline))
                .foregroundStyle(Palette.text)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Palette.muted)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Close")
            .accessibilityIdentifier("ask.close")
        }
        .padding(.leading, 16)
        .padding(.trailing, 4)
        .frame(minHeight: 48)
        // A head is one line at every text size, like the system's own bars.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    // MARK: The bar

    /// The field on the keyboard, Go beside it, the apps under it, and above it the one
    /// line that says what Go will do.
    private var bar: some View {
        VStack(alignment: .leading, spacing: 10) {
            said
            HStack(alignment: .bottom, spacing: 8) {
                // The field takes its height from the same words laid out as plain text.
                // Left to measure itself, it came out too short around a long address and
                // cut its first line (seen with a send sentence from a link).
                Text(text.isEmpty ? Self.placeholder : text)
                    .font(.ui(.body))
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .hidden()
                    .accessibilityHidden(true)
                    .overlay(alignment: .topLeading) {
                        TextField(Self.placeholder, text: $text, axis: .vertical)
                            .font(.ui(.body))
                            .foregroundStyle(Palette.text)
                            .lineLimit(1...4)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.asciiCapable)
                            .submitLabel(.go)
                            .focused($focused)
                            .disabled(working)
                            .accessibilityIdentifier("ask.field")
                    }
                    // The typed words stop growing at the largest standard size, so four
                    // lines of them, the line read back and the apps all fit over the
                    // keyboard. The line read back, which is what the person checks,
                    // grows further.
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 11)
                    .frame(minHeight: 44)
                    .background(Palette.surface, in: CutCorner(cut: 9))
                    .overlay(CutCorner(cut: 9).strokeBorder(focused ? Palette.line : Palette.hairline, lineWidth: 1))
                    .contentShape(Rectangle())
                    .onTapGesture { focused = true }
                action
            }
            AppStrip(apps: apps.on, picked: picked, onPick: pick, onEdit: { picking = true })
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Hairline() }
        // Above this size the line read back and the field no longer both fit over the
        // keyboard (seen at the largest size: the field fell to one line). The sentences
        // above the bar scroll, so they grow all the way.
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
    }

    /// Above the field: where the words came from, then the sentence read back, or what
    /// has to change. With nothing typed there is nothing here.
    @ViewBuilder private var said: some View {
        if let outsideWords, text == outsideWords {
            Text(Self.outsideSentence)
                .font(.ui(.footnote, weight: .medium))
                .foregroundStyle(Palette.magenta)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("ask.outside")
        }
        switch outcome {
        case .problem(let sentence):
            Text(sentence)
                .font(.ui(.subheadline, weight: .medium)).foregroundStyle(Palette.magenta)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("ask.problem")
        case .logIn:
            Text(Self.logInSentence)
                .font(.ui(.subheadline, weight: .medium)).foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("ask.login.sentence")
        case .none:
            if let reading { readingLine(reading) }
        }
    }

    /// The sentence read back, and what stands between Go and a signature. It is the only
    /// thing on the sheet that changes as the person types.
    private func readingLine(_ reading: AskReading) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(reading.line)
                .font(.ui(.subheadline, weight: .medium))
                .foregroundStyle(reading.kind == .problem ? Palette.muted : Palette.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("ask.reading")
            if let detail = reading.detail(connected: address != nil), !typeSize.isAccessibilitySize {
                Text(detail)
                    .font(.ui(.footnote))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("ask.reading.detail")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    /// The one filled button, beside the field: Go, or Log in when that is what is left to do.
    @ViewBuilder private var action: some View {
        if outcome == .logIn {
            Button { leave(.logIn) } label: { Text("Log in") }
                .buttonStyle(CutButtonStyle(.primary))
                .accessibilityIdentifier("ask.login")
        } else {
            Button { go() } label: {
                ZStack {
                    Text("Go").opacity(working ? 0 : 1)
                    if working { MosaicLoader(size: 20) }
                }
            }
            .buttonStyle(CutButtonStyle(.primary))
            .disabled(working || trimmed.isEmpty)
            .accessibilityLabel(working ? "Working" : "Go")
            .accessibilityIdentifier("ask.go")
        }
    }

    // MARK: What is offered

    /// A picked app's sentences; else, before anything is typed, sentences about the
    /// screen the prompt was opened from, the last ones that led somewhere, or a few to try.
    @ViewBuilder private var offered: some View {
        if outcome == .none {
            if let picked {
                sentences(of: picked)
            } else if text.isEmpty {
                suggestions
            }
        }
    }

    /// The strip gives the tap's haptic itself. The picked mark pressed again puts its
    /// sentences away.
    private func pick(_ app: WalletApp) {
        picked = picked == app ? nil : app
    }

    /// The app's name, and what it offers: the sentences about this wallet when they have
    /// arrived, then the site's starters. With none, the one line that says what it does.
    private func sentences(of app: WalletApp) -> some View {
        let asks = AskAppSentences.list(live: AskAppSentences.live(app, in: apps, address: address),
                                        starters: AppStarters.asks(for: app))
        return VStack(alignment: .leading, spacing: 0) {
            Text(app.name).kitLabel().padding(.bottom, 4)
            if asks.isEmpty {
                Text(app.does)
                    .font(.ui(.body))
                    .foregroundStyle(Palette.muted)
                    .frame(minHeight: 44, alignment: .leading)
                    .accessibilityIdentifier("ask.app.does")
            } else {
                ForEach(asks) { ask in
                    suggestion(ask.label, types: ask.prompt)
                        .accessibilityHint("Types this into the field")
                        .accessibilityIdentifier("ask.app.sentence")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ask.app")
    }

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
                    suggestion(sentence, types: sentence)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("ask.recents")
        } else {
            let list = AskExamples.list(for: context)
            VStack(alignment: .leading, spacing: 0) {
                Text(list.title).kitLabel().padding(.bottom, 4)
                ForEach(list.sentences, id: \.self) { sentence in
                    // One that ends in a space is waiting for an address.
                    suggestion(sentence.hasSuffix(" ") ? sentence + "0x\u{2026}" : sentence, types: sentence)
                }
            }
        }
    }

    /// A sentence that fills the field when tapped. It never runs.
    private func suggestion(_ shown: String, types sentence: String) -> some View {
        Button {
            text = sentence
            focused = true
        } label: {
            Text(shown)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(CutButtonStyle(.quiet, flush: true))
    }

    // MARK: Go

    private func go() {
        let asked = trimmed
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
            // The phone does not run this one: Pantessa's chat answers it, in the app. The
            // words leave the phone on this Go (the line above the field said so), and
            // they are kept only under the stricter rule for words the app did not read.
            case .handOff:
                recents.remember(asked, handedOff: true)
                answering = AskQuestion(text: asked)
            case .logIn: outcome = .logIn
            case .nothing: outcome = .none
            }
        }
    }
}

// MARK: - Debug launch

#if DEBUG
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
        return AskRequest(text: DebugLaunch.askRoute ?? "", context: DebugLaunch.askContext.flatMap(context),
                          fromOutside: DebugLaunch.askOutside, submit: DebugLaunch.askSubmit)
    }

    /// `-askApp uniswap`: the app picked in the prompt's strip when it opens.
    static var pickedApp: WalletApp? { DebugLaunch.askApp.flatMap { AppCatalog.app($0) } }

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
