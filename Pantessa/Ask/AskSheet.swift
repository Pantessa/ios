#if DEBUG
// Ask: compiled into Debug builds only and shown only while `Features.wallet` is on,
// like the trade sheet and the Wallet tab it leads to. A Release build has no Ask.
import SwiftUI
import UIKit

// Ask (2026-12-01): the prompt. One sentence in, and one of four things out:
// the trade sheet (already on its review), the send sheet (already on its review),
// one sentence about what to change, or pantessa.com with the words typed in.
// Ask itself signs nothing and sends nothing: it only fills in the two sheets whose
// own guards and Face ID stand between a sentence and a transaction.

// MARK: - From a sentence to a sheet

enum AskResult {
    case trade(TradeModel)
    case send(SendModel)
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
            // app's own price, to the cent; the review then shows the ETH that will be sold.
            guard let price = model.price, price > 0,
                  let dollars = Self.dollars(ofEth: units, price: price) else { return .problem(Self.noPrice) }
            model.usdText = dollars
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

    /// "0.001" ETH at 1709.9 → "1.71". Nil when it is not a positive amount.
    static func dollars(ofEth units: String, price: Double) -> String? {
        guard let eth = Decimal(string: units, locale: posix), eth > 0, price.isFinite, price > 0,
              let rate = Decimal(string: String(price), locale: posix) else { return nil }
        var value = eth * rate
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 2, .plain)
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
struct AskButton: View {
    /// Where the icon sits, so the prompt can suggest sentences that fit (squad ios-act).
    var context: AskContext?
    @Environment(AppWallet.self) private var wallet: AppWallet?
    @Environment(Account.self) private var account

    @State private var showAsk = false
    @State private var next: Destination?
    @State private var open: Destination?
    @State private var showLogIn = false
    @State private var showWalletLogIn = false

    /// What the prompt closes into.
    enum Destination: Identifiable {
        case trade(TradeModel)
        case send(SendModel)
        case logIn

        var id: String {
            switch self {
            case .trade: return "trade"
            case .send: return "send"
            case .logIn: return "logIn"
            }
        }
    }

    var body: some View {
        Button { showAsk = true } label: {
            Image(uiImage: AskGlyph.image)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Ask")
        .accessibilityHint("Type what you want to do")
        .accessibilityIdentifier("ask-button")
        // The prompt closes first; what it led to opens once it is gone.
        .sheet(isPresented: $showAsk, onDismiss: present) {
            AskSheet(runner: runner) { destination in
                next = destination
                showAsk = false
            }
            .tint(Palette.violet)
        }
        .sheet(item: $open) { destination in
            switch destination {
            case .trade(let model):
                TradeSheet(model: model).task { await model.keepPriceFresh() }.tint(Palette.violet)
            case .send(let model):
                SendSheet(model: model).tint(Palette.violet)
            case .logIn:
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
            if AskDebug.takeLaunchText() != nil { showAsk = true }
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
        if case .logIn = destination {
            if account.isConnected { showWalletLogIn = true } else { showLogIn = true }
        } else {
            open = destination
        }
    }
}

// MARK: - The prompt

struct AskSheet: View {
    let runner: AskRunner
    /// Called when a sentence leads somewhere else: the prompt then closes.
    let leave: (AskButton.Destination) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text = AskDebug.launchText ?? ""
    @State private var outcome: Outcome = .none
    @State private var working = false
    @FocusState private var focused: Bool

    enum Outcome: Equatable {
        case none
        case problem(String)
        /// The sentence that was handed off, as typed.
        case handOff(String)
        case logIn
    }

    static let examples = ["Swap $5 of ETH to USDC", "Send 5 USDC to ", "Buy $10 of AAPL"]
    static let handOffSentence = "This one runs on pantessa.com."
    static let handOffDetail = "It opens with your words typed in. You sign there, in your own wallet."
    static let logInSentence = "Log in to your wallet to send from this iPhone."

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
        // Return on the keyboard runs the sentence (a tall field would add a line instead).
        .onChange(of: text) { _, new in
            if new.contains("\n") {
                text = new.replacingOccurrences(of: "\n", with: " ")
                go()
            } else if outcome != .none, !working {
                outcome = .none
            }
        }
        .task {
            if AskDebug.launchGo, !text.isEmpty { go() }
        }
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
                Link(destination: Site.ask(asked)) {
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
            if text.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Try").kitLabel().padding(.bottom, 4)
                    ForEach(Self.examples, id: \.self) { example in
                        Button {
                            text = example
                            focused = true
                        } label: {
                            Text(example.hasSuffix(" ") ? example + "0x…" : example)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(CutButtonStyle(.quiet, flush: true))
                    }
                }
            }
        }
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
            case .trade(let model): leave(.trade(model))
            case .send(let model): leave(.send(model))
            case .problem(let sentence):
                outcome = .problem(sentence)
                focused = true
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
}
#endif
