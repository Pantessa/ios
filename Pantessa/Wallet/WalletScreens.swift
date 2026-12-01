import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

// Lane join (squad app-transact, 2026-11-30): the wallet's own screens, reached from
// the account screen, and only while `Features.wallet` is on. Nothing here sends,
// swaps or transfers: there is no such button anywhere in this file.
// Compiled into Debug builds only, like the switch's on position: a Release build
// has no wallet screens at all (decision 2). Remove the `#if` when the switch ships.
#if DEBUG

// MARK: - Where the wallet stands, for the account screen (pure)

enum WalletStanding: Equatable {
    /// The wallet is starting or signing in.
    case opening
    /// Ready, and signing works as far as the app can tell.
    case readyToSign(address: String)
    /// Ready, but the user has MFA enrolled: SDK 0.1.1 cannot give the second step.
    case needsSecondStep(address: String)
    /// No wallet session (expired or signed out) while the account may still be
    /// connected read-only: "Log in again to sign", in the account screen only.
    case logInToSign

    static let readySentence = "Ready to sign"
    static let secondStepSentence = WalletProblem(.mfaNeeded).sentence
    static let logInSentence = "Log in again to sign"

    static func of(_ state: AppWallet.State, mfaEnrolled: [String]) -> WalletStanding {
        switch state {
        case .working: return .opening
        case .ready(let address):
            return mfaEnrolled.isEmpty ? .readyToSign(address: address) : .needsSecondStep(address: address)
        case .signedOut, .failed: return .logInToSign
        }
    }

    var signingSentence: String {
        switch self {
        case .opening: return "Opening your wallet"
        case .readyToSign: return Self.readySentence
        case .needsSecondStep: return Self.secondStepSentence
        case .logInToSign: return Self.logInSentence
        }
    }
}

// MARK: - Balances on Base (ETH and USDC), read through EvmRPC

protocol WalletBalanceReading: Sendable {
    /// Hex quantities: wei, and USDC's 6-decimal units.
    func read(_ address: String) async throws -> (eth: String, usdc: String)
}

struct RPCBalanceReader: WalletBalanceReading {
    static let usdcOnBase = "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913"
    let rpc: EvmRPC
    init(rpc: EvmRPC = EvmRPC()) { self.rpc = rpc }

    func read(_ address: String) async throws -> (eth: String, usdc: String) {
        async let eth = rpc.ethBalance(address)
        async let usdc = rpc.erc20Balance(token: Self.usdcOnBase, owner: address)
        return try await (eth, usdc)
    }
}

enum WalletAmount {
    /// A hex quantity in base units to a short decimal: "0.004213", "12.50". Never rounds up.
    static func format(hex: String, decimals: Int, shown: Int) -> String? {
        guard let digits = EvmRPC.decimal(hex) else { return nil }
        let padded = String(repeating: "0", count: max(0, decimals + 1 - digits.count)) + digits
        let whole = String(padded.dropLast(decimals))
        var fraction = String(padded.suffix(decimals).prefix(shown))
        let minimum = min(2, shown)
        while fraction.count > minimum, fraction.hasSuffix("0") { fraction.removeLast() }
        return fraction.isEmpty ? whole : "\(whole).\(fraction)"
    }
}

@MainActor
@Observable
final class WalletBalances {
    enum State: Equatable {
        case idle, loading
        case loaded(eth: String, usdc: String)
        case failed(String)
    }

    private(set) var state: State = .idle
    @ObservationIgnored private let reader: WalletBalanceReading

    init(reader: WalletBalanceReading = RPCBalanceReader()) {
        self.reader = reader
    }

    func load(_ address: String) async {
        state = .loading
        do {
            let raw = try await reader.read(address)
            guard let eth = WalletAmount.format(hex: raw.eth, decimals: 18, shown: 6),
                  let usdc = WalletAmount.format(hex: raw.usdc, decimals: 6, shown: 2)
            else {
                state = .failed("unreadable balance: \(raw.eth) / \(raw.usdc)")
                return
            }
            state = .loaded(eth: eth, usdc: usdc)
        } catch {
            state = .failed("\(error)")
        }
    }
}

// MARK: - The QR code (CoreImage)

enum WalletQR {
    /// The address as a QR code, black on white, with a 4-module quiet zone built
    /// into the image (so it scans in dark mode too). `scale` pixels per module.
    static func image(for text: String, scale: CGFloat = 10) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let code = filter.outputImage else { return nil }
        let scaled = code.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let margin = 4 * scale
        let canvas = scaled.extent.insetBy(dx: -margin, dy: -margin)
        let framed = scaled.composited(over: CIImage(color: .white).cropped(to: canvas))
        guard let cg = CIContext().createCGImage(framed, from: canvas) else { return nil }
        return UIImage(cgImage: cg)
    }
}

// MARK: - The wallet section of the account screen

/// Shown in `AccountScreen` only while `Features.wallet` is on and the app's wallet exists.
struct AccountWalletSection: View {
    let wallet: AppWallet
    @State private var showCard: Bool = ["card", "receive", "methods"].contains(WalletDebug.screen ?? "")
    @State private var showReceive: Bool = WalletDebug.screen == "receive"
    @State private var showMethods: Bool = WalletDebug.screen == "methods"

    private var standing: WalletStanding { .of(wallet.state, mfaEnrolled: wallet.mfaEnrolled) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Wallet on this iPhone").kitLabel()
            VStack(spacing: 0) {
                switch standing {
                case .logInToSign:
                    NavigationLink {
                        AccountFlow(reason: .wallet)
                    } label: {
                        WalletRow(icon: "key", title: WalletStanding.logInSentence, detail: nil)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("wallet-log-in-to-sign")
                case .opening:
                    WalletRow(icon: "hourglass", title: "Opening your wallet", detail: nil, chevron: false)
                case .readyToSign(let address), .needsSecondStep(let address):
                    Button { showCard = true } label: {
                        WalletRow(icon: "wallet.bifold", title: "Wallet", detail: WalletAddress.short(address), mono: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("wallet-open-card")
                    Hairline()
                    SigningStatusRow(standing: standing)
                }
            }
            .padding(.horizontal, 16)
            .background(Palette.surface, in: CutCorner(cut: 12))
            .overlay(CutCorner(cut: 12).strokeBorder(Palette.hairline, lineWidth: 1))
        }
        .navigationDestination(isPresented: $showCard) {
            WalletCardView(wallet: wallet, showReceive: $showReceive, showMethods: $showMethods)
        }
    }
}

/// THE signing status: one row, plainly.
struct SigningStatusRow: View {
    let standing: WalletStanding

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: isReady ? "checkmark.seal" : "exclamationmark.circle")
                .foregroundStyle(isReady ? Palette.up : Palette.magenta)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Signing").kitLabel()
                Text(standing.signingSentence)
                    .font(.ui(.body))
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
        .frame(minHeight: 48)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("signing-status")
    }

    private var isReady: Bool {
        if case .readyToSign = standing { return true }
        return false
    }
}

extension WalletStanding {
    var address: String? {
        switch self {
        case .readyToSign(let a), .needsSecondStep(let a): return a
        default: return nil
        }
    }
}

private struct WalletRow: View {
    let icon: String
    let title: String
    let detail: String?
    var mono = false
    var chevron = true

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(Palette.violet)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(title)
                .font(.ui(.body))
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let detail {
                Text(detail)
                    .font(mono ? .mono(.subheadline) : .ui(.subheadline))
                    .foregroundStyle(Palette.muted)
            }
            if chevron {
                Image(systemName: "chevron.right")
                    .font(.footnote)
                    .foregroundStyle(Palette.muted)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 8)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }
}

// MARK: - The wallet card

struct WalletCardView: View {
    let wallet: AppWallet
    @Binding var showReceive: Bool
    @Binding var showMethods: Bool
    @State private var balances = WalletDebug.balances()
    @State private var copied = false
    @State private var showFull = false

    private var address: String? { wallet.address }
    private var standing: WalletStanding { .of(wallet.state, mfaEnrolled: wallet.mfaEnrolled) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 12) {
                    TileStrip(count: 4, size: 12).accessibilityHidden(true)
                    Text("Your wallet")
                        .font(.display(30))
                        .foregroundStyle(Palette.text)
                        .accessibilityAddTraits(.isHeader)
                }
                if let address {
                    addressCard(address)
                    balanceCard(address)
                    VStack(spacing: 0) {
                        Button { showReceive = true } label: {
                            WalletRow(icon: "qrcode", title: "Receive", detail: nil)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("wallet-receive")
                        Hairline()
                        Button { showMethods = true } label: {
                            WalletRow(icon: "person.badge.key", title: "Sign-in methods", detail: nil)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("wallet-methods")
                        Hairline()
                        SigningStatusRow(standing: standing)
                    }
                    .padding(.horizontal, 16)
                    .background(Palette.surface, in: CutCorner(cut: 12))
                    .overlay(CutCorner(cut: 12).strokeBorder(Palette.hairline, lineWidth: 1))
                    Text(AccountFlow.walletPromise)
                        .font(.ui(.footnote))
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(WalletStanding.logInSentence)
                        .font(.ui(.body))
                        .foregroundStyle(Palette.muted)
                }
            }
            .padding(20)
        }
        .background(Palette.background)
        .navigationTitle("Wallet")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showReceive) {
            if let address { ReceiveView(address: address) }
        }
        .navigationDestination(isPresented: $showMethods) {
            SignInMethodsView(wallet: wallet)
        }
        .task(id: address) {
            if let address { await balances.load(address) }
        }
    }

    private func addressCard(_ address: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Address").kitLabel()
                Spacer(minLength: 16)
                Text(WalletAddress.short(address))
                    .font(.mono(.subheadline))
                    .foregroundStyle(Palette.text)
                    .accessibilityIdentifier("wallet-short-address")
                CopyButton(text: address, copied: $copied)
            }
            .frame(minHeight: 48)
            DisclosureGroup(isExpanded: $showFull) {
                Text(address)
                    .font(.mono(.footnote))
                    .foregroundStyle(Palette.text)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 10)
                    .accessibilityIdentifier("wallet-full-address")
            } label: {
                Text("Full address").font(.ui(.footnote, weight: .medium)).foregroundStyle(Palette.muted)
            }
            .tint(Palette.muted)
            .padding(.bottom, 6)
            Hairline()
            FactRow(label: "Made with", value: madeWith)
        }
        .padding(.horizontal, 16)
        .background(Palette.surface, in: CutCorner(cut: 12))
        .overlay(CutCorner(cut: 12).strokeBorder(Palette.hairline, lineWidth: 1))
    }

    private var madeWith: String {
        guard let method = wallet.lastMethod ?? wallet.methods.first else { return "Your Coinbase sign-in" }
        return method.label
    }

    private func balanceCard(_ address: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("On Base").kitLabel()
                Spacer()
                Button {
                    Task { await balances.load(address) }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                        .font(.ui(.footnote, weight: .medium))
                        .frame(minHeight: 44)
                }
                .disabled(balances.state == .loading)
                .accessibilityIdentifier("wallet-refresh")
            }
            switch balances.state {
            case .idle, .loading:
                HStack(spacing: 12) {
                    MosaicLoader(size: 18)
                    Text("Reading the chain").font(.ui(.footnote)).foregroundStyle(Palette.muted)
                }
                .frame(minHeight: 48)
            case .loaded(let eth, let usdc):
                balanceRow("ETH", eth)
                Hairline()
                balanceRow("USDC", usdc)
            case .failed(let detail):
                VStack(alignment: .leading, spacing: 6) {
                    Text("Could not read the balances. Check your connection, then refresh.")
                        .font(.ui(.body))
                        .foregroundStyle(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(detail)
                        .font(.mono(.caption2))
                        .foregroundStyle(Palette.muted)
                        .lineLimit(2)
                }
                .padding(.vertical, 10)
                .accessibilityIdentifier("wallet-balances-failed")
            }
        }
        .padding(.horizontal, 16)
        .background(Palette.surface, in: CutCorner(cut: 12))
        .overlay(CutCorner(cut: 12).strokeBorder(Palette.hairline, lineWidth: 1))
    }

    private func balanceRow(_ symbol: String, _ amount: String) -> some View {
        HStack {
            Text(symbol).font(.ui(.body, weight: .medium)).foregroundStyle(Palette.text)
            Spacer()
            Text(amount)
                .font(.mono(.body))
                .foregroundStyle(Palette.text)
                .accessibilityIdentifier("wallet-balance-\(symbol)")
        }
        .frame(minHeight: 48)
        .accessibilityElement(children: .combine)
    }
}

private struct CopyButton: View {
    let text: String
    @Binding var copied: Bool

    var body: some View {
        Button {
            UIPasteboard.general.string = text
            Haptics.tap()
            copied = true
            Task {
                try? await Task.sleep(for: .seconds(2))
                copied = false
            }
        } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(copied ? Palette.up : Palette.violet)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(copied ? "Copied" : "Copy wallet address")
        .padding(.trailing, -12)
    }
}

extension AppWallet.Method {
    var label: String {
        switch self {
        case .apple: return "Apple"
        case .google: return "Google"
        case .email: return "Email"
        }
    }
}

// MARK: - Receive

struct ReceiveView: View {
    let address: String
    @State private var copied = false

    static let onlyBase = "Only send assets on Base to this address."

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Receive")
                    .font(.display(30))
                    .foregroundStyle(Palette.text)
                    .accessibilityAddTraits(.isHeader)
                if let image = WalletQR.image(for: address) {
                    // Black on white in both appearances: the quiet zone is in the image.
                    Image(uiImage: image)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 280)
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel("QR code of your wallet address")
                        .accessibilityIdentifier("receive-qr")
                }
                Text(address)
                    .font(.mono(.subheadline))
                    .foregroundStyle(Palette.text)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("receive-address")
                Label {
                    Text(Self.onlyBase).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.circle").accessibilityHidden(true)
                }
                .font(.ui(.body, weight: .medium))
                .foregroundStyle(Palette.text)
                HStack(spacing: 10) {
                    Button {
                        UIPasteboard.general.string = address
                        Haptics.tap()
                        copied = true
                    } label: {
                        Text(copied ? "Copied" : "Copy").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(CutButtonStyle(.primary))
                    .accessibilityIdentifier("receive-copy")
                    ShareLink(item: address) {
                        Text("Share").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(CutButtonStyle(.secondary))
                    .accessibilityIdentifier("receive-share")
                }
            }
            .padding(20)
        }
        .background(Palette.background)
        .navigationTitle("Receive")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Sign-in methods

struct SignInMethodsView: View {
    let wallet: AppWallet
    @State private var working: AppWallet.Method?
    @State private var problem: WalletProblem?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Sign-in methods")
                    .font(.display(30))
                    .foregroundStyle(Palette.text)
                    .accessibilityAddTraits(.isHeader)
                Text("Any of these opens the same wallet.")
                    .font(.ui(.body))
                    .foregroundStyle(Palette.muted)
                VStack(spacing: 0) {
                    ForEach(AppWallet.Method.allCases, id: \.self) { method in
                        row(method)
                        Hairline()
                    }
                    Link(destination: Site.signInMethods) {
                        HStack(spacing: 12) {
                            Image(systemName: "safari")
                                .foregroundStyle(Palette.violet)
                                .frame(width: 24)
                                .accessibilityHidden(true)
                            Text("Manage on pantessa.com")
                                .font(.ui(.body))
                                .foregroundStyle(Palette.text)
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.footnote)
                                .foregroundStyle(Palette.muted)
                                .accessibilityHidden(true)
                        }
                        .frame(minHeight: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("methods-manage-on-site")
                }
                .padding(.horizontal, 16)
                .background(Palette.surface, in: CutCorner(cut: 12))
                .overlay(CutCorner(cut: 12).strokeBorder(Palette.hairline, lineWidth: 1))
                if let problem {
                    NativeProblemCard(problem: WalletSignIn.shown(problem)) { self.problem = nil }
                }
            }
            .padding(20)
        }
        .background(Palette.background)
        .navigationTitle("Sign-in methods")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func row(_ method: AppWallet.Method) -> some View {
        let has = wallet.methods.contains(method)
        HStack(spacing: 12) {
            Image(systemName: has ? "checkmark" : "plus")
                .foregroundStyle(has ? Palette.up : Palette.violet)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(method.label)
                .font(.ui(.body))
                .foregroundStyle(Palette.text)
            Spacer()
            if has {
                Text("On").font(.ui(.footnote)).foregroundStyle(Palette.muted)
            } else if method != .email {
                if working == method {
                    MosaicLoader(size: 18)
                } else {
                    Button("Add \(method.label)") { add(method) }
                        .font(.ui(.footnote, weight: .medium))
                        .buttonStyle(CutButtonStyle(.quiet))
                        .accessibilityIdentifier("methods-add-\(method.rawValue)")
                }
            } else {
                Text("On pantessa.com").font(.ui(.footnote)).foregroundStyle(Palette.muted)
            }
        }
        .frame(minHeight: 48)
        .accessibilityElement(children: .combine)
    }

    private func add(_ method: AppWallet.Method) {
        problem = nil
        working = method
        Task {
            let result = method == .apple ? await wallet.linkApple() : await wallet.linkGoogle()
            working = nil
            if let result, result.kind != .cancelled { problem = result }
        }
    }
}

// MARK: - Debug stand-ins (screens only; they talk to nothing)


enum WalletDebug {
    static var screen: String? {
        #if DEBUG
        return DebugLaunch.walletScreen
        #else
        return nil
        #endif
    }

    @MainActor
    static func balances() -> WalletBalances {
        #if DEBUG
        switch DebugLaunch.walletBalances {
        case "sample": return WalletBalances(reader: SampleBalances(fail: false))
        case "error": return WalletBalances(reader: SampleBalances(fail: true))
        default: break
        }
        #endif
        return WalletBalances()
    }
}

#if DEBUG
struct SampleBalances: WalletBalanceReading {
    let fail: Bool
    func read(_ address: String) async throws -> (eth: String, usdc: String) {
        if fail { throw EvmRPCError.offline }
        // 0.004213 ETH and 12.50 USDC.
        return ("0xef7b380705000", "0xbebc20")
    }
}

/// `-walletPreview ready|mfa|signedout`: a backend that talks to nothing, for screenshots.
final class PreviewWalletBackend: WalletBackend, @unchecked Sendable {
    let mode: String
    init(_ mode: String) { self.mode = mode }
    func start() async throws {}
    func isSignedIn() async -> Bool { mode != "signedout" }
    func setListener(_ listener: @escaping @Sendable (WalletEvent) -> Void) async {}
    func sendEmailCode(_ email: String) async throws -> String { "preview" }
    func verifyEmailCode(flowId: String, code: String) async throws -> Bool { false }
    func signInWithOAuth(_ provider: WalletOAuthProvider) async throws {}
    func handleOAuthCallback(_ url: URL) async throws {}
    func currentUser() async throws -> WalletUser {
        WalletUser(
            evmAddresses: ["0x8f3a41C07d2bE95A66f01C2d94E7B35A0C1D2E4f"],
            methods: [.email, .apple],
            mfaEnrolled: mode == "mfa" ? ["totp"] : []
        )
    }
    func createEoa() async throws -> String { "0x8f3a41C07d2bE95A66f01C2d94E7B35A0C1D2E4f" }
    func signMessage(address: String, message: String) async throws -> String {
        throw WalletSDKError.other("preview: nothing is signed")
    }
    func sendTransaction(address: String, tx: EvmTx, nonce: Int?, idempotencyKey: String?) async throws -> String {
        throw WalletSDKError.other("preview: nothing is sent")
    }
    func link(_ provider: WalletOAuthProvider) async throws {
        throw WalletSDKError.api(status: 409, type: "ACCOUNT_EXISTS", message: "preview", correlationId: nil)
    }
    func signOut() async throws {}
    func projectInfo() async throws -> WalletProjectInfo {
        WalletProjectInfo(mfaEnabled: true, verificationWindowSeconds: nil, requireVerificationOnLogin: false, promptEnrollmentOnLogin: false)
    }
}
#endif
#endif
