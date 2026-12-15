import SwiftUI

/// THE one way into an account in this app: create one, log in, or log in
/// again. Every screen that needs it presents this view (as a sheet, with
/// `.accountFlow(isPresented:reason:)`, or as a page of the first run). Only
/// the heading and one sentence change with the reason.
///
/// It must sit inside a NavigationStack (the sheet and the first run both give
/// it one): pairing and the access key are pushed pages of the flow.
struct AccountFlow: View {
    enum Reason: Equatable {
        /// Step 3 of the first run.
        case firstRun
        /// The Links tab's signed-out door.
        case links
        /// The site ended the connection (or the person signed out). The string is the notice.
        case reconnect(String?)
        /// A trade that needs a wallet.
        case trade
        /// The account button, About, a link into the app.
        case manual
        /// Connected, but the wallet session ended: log in to the wallet again to
        /// sign (from the account screen). Only the providers.
        case wallet

        var heading: String {
            switch self {
            case .firstRun, .manual: return "Create an account or log in"
            case .links: return "Log in to see your links"
            case .reconnect: return "Log in again"
            case .trade: return "Log in to trade"
            case .wallet: return "Log in again to sign"
            }
        }

        var sentence: String {
            switch self {
            case .firstRun: return "One Pantessa account, on pantessa.com and on this iPhone."
            case .manual: return "Your watchlists and your links from pantessa.com, on this iPhone."
            case .links: return "Your links and what they earned, on this iPhone."
            case .reconnect(let notice): return notice ?? "This iPhone is signed out. Log in to pick up where you left off."
            case .trade: return "A trade is signed in a wallet only you control. Log in to use yours."
            case .wallet: return "Your account is still connected. Log in to your wallet again to sign from this iPhone."
            }
        }
    }

    /// What the inline status line shows.
    enum Status: Equatable {
        case none, waiting, finishing, closed, working(String), problem(Account.Problem), failed(NativeSignInProblem)
    }

    static let newHere = "New here? Any of these makes your account and a wallet only you control."
    static let readOnlyPromise = "This iPhone can read your account. It cannot trade or move money."
    /// The app has a wallet, so the read-only promise is no longer true; this replaces it.
    static let walletPromise = "Your wallet is yours alone. Pantessa never holds your money, and every trade asks you first."
    /// The one promise line.
    static var promise: String { walletPromise }

    let reason: Reason
    /// "Step 3 of 4", spoken with the heading in the first run.
    var position: String?

    init(reason: Reason, position: String? = nil) {
        self.reason = reason
        self.position = position
    }

    @Environment(Account.self) private var account
    @Environment(\.nativeSignIn) private var injected
    @Environment(\.colorScheme) private var scheme
    @AccessibilityFocusState private var headingFocused: Bool

    @State private var showPair = AccountFlow.debugScreen == "pair"
    @State private var showKey = AccountFlow.debugScreen == "key"
    /// The sign-in sheet closed without signing in: said quietly, not as an error.
    @State private var sheetClosed = false
    // In-app sign-in only:
    @State private var askEmail: Bool = {
        #if DEBUG
        return DebugLaunch.accountFlowNative == "email"
        #else
        return false
        #endif
    }()
    @State private var email = ""
    @State private var code = ""

    private static var debugScreen: String? {
        #if DEBUG
        return DebugLaunch.connectScreen
        #else
        return nil
        #endif
    }

    private var debugState: String? {
        #if DEBUG
        return DebugLaunch.accountFlowState
        #else
        return nil
        #endif
    }

    /// The in-app sign-in, when one was injected.
    private var native: (any NativeSignIn)? {
        injected
    }

    private var showsConnected: Bool {
        if debugState == "connected" { return true }
        if reason == .wallet {
            if case .ready? = native?.state { return true }
            return false
        }
        return account.isConnected
    }

    private var status: Status {
        switch debugState {
        case "waiting": return .waiting
        case "finishing": return .finishing
        case "closed", "cancelled": return .closed
        case "failed": return .problem(Account.Problem(kind: .offline, retry: .signIn))
        default: break
        }
        if let problem = account.problem { return .problem(problem) }
        switch account.activity {
        case .waitingForSignIn: return .waiting
        case .finishingSignIn, .pairing: return .finishing
        default: break
        }
        if let native {
            switch native.state {
            case .working(let text): return .working(text)
            case .failed(let problem): return .failed(problem)
            case .closed: return .closed
            default: break
            }
        }
        return sheetClosed ? .closed : .none
    }

    private var busy: Bool {
        switch status {
        case .waiting, .finishing, .working: return true
        default: return account.isBusy
        }
    }

    var body: some View {
        reactions(page)
    }

    // Split from `body` so Xcode 26's compiler (CI's) type-checks it in time.
    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if showsConnected {
                    connected
                } else {
                    header
                    providers
                    statusLine
                    if reason != .wallet { otherWays }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Palette.background)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showPair) { PairView() }
        .navigationDestination(isPresented: $showKey) { AccessKeyView() }
    }

    private func reactions(_ page: some View) -> some View {
        page
        .onChange(of: account.activity) { old, new in
            // The sheet went away with no code and no problem: the person closed it.
            let wasWaiting: Bool = old == .waitingForSignIn && new == .idle
            let nothingWrong: Bool = account.problem == nil && !account.isConnected
            sheetClosed = wasWaiting && nothingWrong
        }
        .onChange(of: account.isConnected) { _, isConnected in
            if isConnected {
                showPair = false
                showKey = false
            }
        }
        // A pair link opened the app: show the pair page with the code filled in.
        .onChange(of: account.offeredPairCode, initial: true) {
            if account.offeredPairCode != nil, !account.isConnected { showPair = true }
        }
        // The wallet inside the app signed in: get this iPhone's token, with no web page.
        .onChange(of: native?.state) { _, state in
            if case .ready? = state { Task { await account.finishNative() } }
        }
        // Lane join: the wallet session outlived the device token (the site removed
        // this iPhone, or a connect failed): opening the flow asks for Face ID or the
        // passcode ("Log in again: connect this iPhone to your Pantessa account", fix-ios #7),
        // then signs a new message and connects, with no provider sheet.
        .task {
            if case .ready? = native?.state, !account.isConnected { await account.finishNative() }
        }
        .onDisappear { account.clearProblem() }
    }

    // MARK: Heading

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            TileStrip(count: 4, size: 12)
                .accessibilityHidden(true)
            Text(reason.heading)
                .font(.display(30))
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityValue(position ?? "")
                .accessibilityFocused($headingFocused)
                .accessibilityIdentifier("account-flow-heading")
                .task {
                    try? await Task.sleep(for: .milliseconds(500))
                    headingFocused = true
                }
            Text(reason.sentence)
                .font(.ui(.body))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("account-flow-sentence")
        }
    }

    // MARK: The providers

    private var providers: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Apple, Google and X are their marks alone, side by side: the logo says it,
            // "Continue with" does not need saying twice. VoiceOver still hears the words.
            HStack(spacing: 10) {
                Button { start(.apple) } label: {
                    // The system's look for this button: its own logo, black or white by appearance.
                    Image(systemName: "apple.logo")
                        .font(.system(size: 22, weight: .medium))
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(AppleButtonStyle())
                .accessibilityLabel("Continue with Apple")
                .accessibilityIdentifier("connect-apple")

                Button { start(.google) } label: {
                    GoogleMark()
                        .frame(width: 22, height: 22)
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(CutButtonStyle(.secondary))
                .accessibilityLabel("Continue with Google")
                .accessibilityIdentifier("connect-google")

                Button { start(.x) } label: {
                    XMark()
                        .foregroundStyle(Palette.text)
                        .frame(width: 20, height: 20)
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(CutButtonStyle(.secondary))
                .accessibilityLabel("Continue with X")
                .accessibilityIdentifier("connect-x")
            }

            Button { start(.email) } label: {
                Text("Continue with email").frame(maxWidth: .infinity)
            }
            .buttonStyle(CutButtonStyle(.secondary))
            .accessibilityIdentifier("connect-email")

            if native != nil { emailEntry }

            Text(Self.newHere)
                .font(.ui(.footnote))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
        }
        .disabled(busy)
    }

    /// THE one place a sign-in starts: the wallet's in-app sign-in. Only when none was
    /// injected (a harness) is it the web sign-in sheet, opened on that provider.
    private func start(_ method: SignInMethod) {
        sheetClosed = false
        account.clearProblem()
        if let native {
            if method == .email {
                askEmail = true
            } else {
                askEmail = false
                Task { await native.signIn(method, email: nil) }
            }
        } else {
            Task { await account.signIn(method) }
        }
    }

    /// In-app sign-in only: the email, then the code that was sent to it.
    @ViewBuilder
    private var emailEntry: some View {
        if let native {
            if native.state == .awaitingEmailCode {
                entry(
                    label: "The code we emailed you", prompt: "123456", text: $code, button: "Log in",
                    keyboard: .numberPad, content: .oneTimeCode
                ) {
                    Task { await native.verifyEmail(code: code) }
                }
            } else if askEmail {
                entry(
                    label: "Your email", prompt: "you@example.com", text: $email, button: "Email me a code",
                    keyboard: .emailAddress, content: .emailAddress
                ) {
                    Task { await native.signIn(.email, email: email.trimmingCharacters(in: .whitespaces)) }
                }
            }
        }
    }

    private func entry(
        label: String, prompt: String, text: Binding<String>, button: String,
        keyboard: UIKeyboardType, content: UITextContentType, action: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(label).kitLabel()
            TextField(prompt, text: text)
                .keyboardType(keyboard)
                .textContentType(content)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.mono(.body))
                .padding(12)
                .frame(minHeight: 48)
                .background(Palette.surface, in: CutCorner(cut: 8))
                .overlay(CutCorner(cut: 8).strokeBorder(Palette.line, lineWidth: 1))
                .accessibilityLabel(label)
            Button(action: action) {
                Text(button).frame(maxWidth: .infinity)
            }
            .buttonStyle(CutButtonStyle(.primary))
            .disabled(text.wrappedValue.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .cutCard()
    }

    // MARK: Inline state

    @ViewBuilder
    private var statusLine: some View {
        switch status {
        case .none:
            EmptyView()
        case .waiting:
            statusRow(loading: true, "Waiting for pantessa.com. Finish there, then come back.")
        case .finishing:
            statusRow(loading: true, "Connecting this iPhone.")
        case .working(let text):
            statusRow(loading: true, text)
        case .closed:
            statusRow(loading: false, icon: "arrow.uturn.backward", "Sign-in closed. Nothing changed. Try again when you are ready.")
        case .failed(let problem):
            NativeProblemCard(problem: problem) {
                Task { await native?.retry() }
            }
        case .problem(let problem):
            ProblemCard(problem: problem)
        }
    }

    private func statusRow(loading: Bool, icon: String = "", _ text: String) -> some View {
        HStack(alignment: .center, spacing: 12) {
            if loading {
                MosaicLoader(size: 22)
            } else {
                Image(systemName: icon)
                    .foregroundStyle(Palette.muted)
                    .frame(width: 22)
                    .accessibilityHidden(true)
            }
            Text(text)
                .font(.ui(.footnote))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("account-flow-status")
    }

    // MARK: The other ways in

    private var otherWays: some View {
        VStack(alignment: .leading, spacing: 14) {
            Rectangle().fill(Palette.hairline).frame(height: 1)

            Text("Already signed in on a computer?")
                .kitLabel()

            Button {
                account.clearProblem()
                showPair = true
            } label: {
                Text("Pair with your computer").frame(maxWidth: .infinity)
            }
            .buttonStyle(CutButtonStyle(.secondary))
            .accessibilityHint("Type or scan the code your signed-in computer shows")
            .accessibilityIdentifier("connect-pair")

            do {
                Label {
                    Text(Self.promise)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "lock")
                        .accessibilityHidden(true)
                }
                .font(.ui(.footnote))
                .foregroundStyle(Palette.muted)
                .accessibilityIdentifier("account-flow-promise")
            }

            Button("Use an access key") {
                account.clearProblem()
                showKey = true
            }
            .font(.ui(.footnote, weight: .medium))
            .buttonStyle(CutButtonStyle(.quiet))
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("connect-key")
        }
        .disabled(busy)
    }

    // MARK: Connected

    /// The one celebratory moment. The sheet closes itself a beat later; the
    /// first run moves on by itself.
    private var connected: some View {
        VStack(alignment: .leading, spacing: 14) {
            ConnectedMosaic(celebrate: true)
            Text("Connected")
                .font(.display(30))
                .foregroundStyle(Palette.text)
                .accessibilityAddTraits(.isHeader)
            Label {
                Group {
                    if reason == .wallet, case .ready(let address)? = native?.state {
                        Text("Ready to sign as ") + Text(WalletAddress.short(address)).font(.mono(.body))
                    } else if let address = account.address {
                        Text("Connected as ") + Text(WalletAddress.short(address)).font(.mono(.body))
                    } else {
                        Text("This iPhone is connected.")
                    }
                }
                .foregroundStyle(Palette.text)
            } icon: {
                Image(systemName: "checkmark")
                    .foregroundStyle(Palette.up)
                    .accessibilityHidden(true)
            }
            .font(.ui(.body))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("account-flow-connected")
    }
}

/// X's mark, from X's published logo (1200 x 1227), in the text colour so it reads on
/// black and on white. Shown only beside "Continue with X".
struct XMark: View {
    var body: some View {
        Canvas { context, size in
            let k = min(size.width / 1200, size.height / 1227)
            let dx = (size.width - 1200 * k) / 2, dy = (size.height - 1227 * k) / 2
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: dx + x * k, y: dy + y * k) }
            var mark = Path()
            mark.move(to: p(714.163, 519.284)); mark.addLine(to: p(1160.89, 0))
            mark.addLine(to: p(1055.03, 0)); mark.addLine(to: p(667.137, 450.887))
            mark.addLine(to: p(357.328, 0)); mark.addLine(to: p(0, 0))
            mark.addLine(to: p(468.492, 681.821)); mark.addLine(to: p(0, 1226.37))
            mark.addLine(to: p(105.866, 1226.37)); mark.addLine(to: p(515.491, 750.218))
            mark.addLine(to: p(842.672, 1226.37)); mark.addLine(to: p(1200, 1226.37))
            mark.addLine(to: p(714.137, 519.284)); mark.closeSubpath()
            mark.move(to: p(569.165, 687.828)); mark.addLine(to: p(521.697, 616.976))
            mark.addLine(to: p(144.011, 76.6944)); mark.addLine(to: p(306.615, 76.6944))
            mark.addLine(to: p(611.412, 512.664)); mark.addLine(to: p(658.88, 583.517))
            mark.addLine(to: p(1055.08, 1150.3)); mark.addLine(to: p(892.476, 1150.3))
            mark.addLine(to: p(569.165, 687.854)); mark.closeSubpath()
            context.fill(mark, with: .foreground)
        }
        .accessibilityHidden(true)
    }
}

/// Google's "G", in its four colours, drawn from Google's published 48 x 48 sign-in mark.
/// Shown only beside "Continue with Google", as Google's branding asks.
struct GoogleMark: View {
    var body: some View {
        Canvas { context, size in
            let k = min(size.width, size.height) / 48
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: y * k) }
            var red = Path()
            red.move(to: p(24, 9.5))
            red.addCurve(to: p(33.21, 13.1), control1: p(27.54, 9.5), control2: p(30.71, 10.72))
            red.addLine(to: p(40.06, 6.25))
            red.addCurve(to: p(24, 0), control1: p(35.9, 2.38), control2: p(30.47, 0))
            red.addCurve(to: p(2.56, 13.22), control1: p(14.62, 0), control2: p(6.51, 5.38))
            red.addLine(to: p(10.54, 19.41))
            red.addCurve(to: p(24, 9.5), control1: p(12.43, 13.72), control2: p(17.74, 9.5))
            red.closeSubpath()
            var blue = Path()
            blue.move(to: p(46.98, 24.55))
            blue.addCurve(to: p(46.6, 20), control1: p(46.98, 22.98), control2: p(46.83, 21.46))
            blue.addLine(to: p(24, 20))
            blue.addLine(to: p(24, 29.02))
            blue.addLine(to: p(36.94, 29.02))
            blue.addCurve(to: p(32.16, 36.2), control1: p(36.36, 31.98), control2: p(34.68, 34.5))
            blue.addLine(to: p(39.89, 42.2))
            blue.addCurve(to: p(46.98, 24.55), control1: p(44.4, 38.02), control2: p(46.98, 31.84))
            blue.closeSubpath()
            var yellow = Path()
            yellow.move(to: p(10.53, 28.59))
            yellow.addCurve(to: p(9.77, 24), control1: p(10.05, 27.14), control2: p(9.77, 25.6))
            yellow.addCurve(to: p(10.53, 19.41), control1: p(9.77, 22.4), control2: p(10.04, 20.86))
            yellow.addLine(to: p(2.55, 13.22))
            yellow.addCurve(to: p(0, 24), control1: p(0.92, 16.46), control2: p(0, 20.12))
            yellow.addCurve(to: p(2.56, 34.78), control1: p(0, 27.88), control2: p(0.92, 31.54))
            yellow.closeSubpath()
            var green = Path()
            green.move(to: p(24, 48))
            green.addCurve(to: p(39.89, 42.19), control1: p(30.48, 48), control2: p(35.93, 45.87))
            green.addLine(to: p(32.16, 36.19))
            green.addCurve(to: p(24, 38.49), control1: p(30.01, 37.64), control2: p(27.24, 38.49))
            green.addCurve(to: p(10.53, 28.58), control1: p(17.74, 38.49), control2: p(12.43, 34.27))
            green.addLine(to: p(2.55, 34.77))
            green.addCurve(to: p(24, 48), control1: p(6.51, 42.62), control2: p(14.62, 48))
            green.closeSubpath()
            context.fill(red, with: .color(Color(red: 0xEA / 255, green: 0x43 / 255, blue: 0x35 / 255)))
            context.fill(blue, with: .color(Color(red: 0x42 / 255, green: 0x85 / 255, blue: 0xF4 / 255)))
            context.fill(yellow, with: .color(Color(red: 0xFB / 255, green: 0xBC / 255, blue: 0x05 / 255)))
            context.fill(green, with: .color(Color(red: 0x34 / 255, green: 0xA8 / 255, blue: 0x53 / 255)))
        }
    }
}

/// "Continue with Apple" the way the system draws it: black on a light screen,
/// white on a dark one, square-cornered, the same height as the kit's buttons.
/// It is the one button that does not take the cut corner.
private struct AppleButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let fill: Color = scheme == .dark ? .white : .black
        let ink: Color = scheme == .dark ? .black : .white
        configuration.label
            .font(.ui(.body, weight: .semibold))
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .foregroundStyle(ink)
            .background(fill.opacity(configuration.isPressed ? 0.8 : 1), in: RoundedRectangle(cornerRadius: 2, style: .continuous))
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(Rectangle())
    }
}

// MARK: - Presenting it

/// The sheet every screen presents. Signed out it is the flow, and it closes
/// itself a beat after this iPhone connects. Opened while connected it is the
/// account screen, and it closes when the person signs out.
struct AccountSheet: View {
    let reason: AccountFlow.Reason

    @Environment(Account.self) private var account
    @Environment(\.dismiss) private var dismiss
    @State private var showsAccount: Bool

    init(reason: AccountFlow.Reason, connected: Bool) {
        self.reason = reason
        _showsAccount = State(initialValue: connected)
    }

    var body: some View {
        NavigationStack {
            Group {
                if showsAccount {
                    AccountScreen()
                } else {
                    AccountFlow(reason: reason)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(showsAccount ? "Close" : "Cancel") { dismiss() }
                }
            }
        }
        .tint(Palette.violet)
        .onChange(of: account.isConnected) { _, connected in
            if !connected {
                // Signed out (or removed) while the account screen was open.
                if showsAccount { dismiss() }
            } else if !showsAccount {
                Haptics.success()
                Task {
                    try? await Task.sleep(for: .milliseconds(1100))
                    dismiss()
                }
            }
        }
    }
}

private struct AccountFlowPresenter: ViewModifier {
    @Binding var isPresented: Bool
    let reason: AccountFlow.Reason
    @Environment(Account.self) private var account

    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented) {
            AccountSheet(reason: reason, connected: account.isConnected)
        }
    }
}

extension View {
    /// Presents THE account flow. Every sign-in, reconnect and "account" entry
    /// point in the app uses this; none builds its own buttons.
    func accountFlow(isPresented: Binding<Bool>, reason: AccountFlow.Reason) -> some View {
        modifier(AccountFlowPresenter(isPresented: isPresented, reason: reason))
    }
}

/// A problem with the in-app sign-in: one plain sentence, the raw words under
/// "Details" (so an allow-list or attestation refusal can be read off the phone),
/// and "Try again".
struct NativeProblemCard: View {
    let problem: NativeSignInProblem
    let retry: () -> Void
    @State private var open: Bool = {
        #if DEBUG
        return DebugLaunch.openDetails
        #else
        return false
        #endif
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label {
                Text(problem.sentence)
                    .font(.ui(.body))
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "exclamationmark.circle")
                    .foregroundStyle(Palette.magenta)
                    .accessibilityHidden(true)
            }
            .accessibilityIdentifier("native-problem")
            DisclosureGroup(isExpanded: $open) {
                Text(problem.detail)
                    .font(.mono(.caption))
                    .foregroundStyle(Palette.muted)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 6)
                    .accessibilityIdentifier("native-problem-detail")
            } label: {
                Text("Details").font(.ui(.footnote, weight: .medium)).foregroundStyle(Palette.muted)
            }
            .tint(Palette.muted)
            Button(action: retry) {
                Text("Try again").frame(maxWidth: .infinity)
            }
            .buttonStyle(CutButtonStyle(.secondary))
            .accessibilityIdentifier("native-retry")
        }
        .cutCard()
    }
}
