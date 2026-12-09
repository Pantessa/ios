#if DEBUG
// Lane wallet-core (2026-11-30): the wallet diagnostics screen. Debug builds only.
// Reached with `-walletSpike YES` or the "Wallet diagnostics" row at the bottom of About.
// It drives `AppWallet.shared`. It signs one fixed harmless text and nothing else, and
// never calls `send`. In a simulator launched without `-wallet YES` it starts nothing
// (`Features.realWalletClient`).
import SwiftUI
import UIKit

struct WalletSpikeView: View {
    /// Set when shown as a cover (launch argument); the About row pushes it instead.
    var onClose: (() -> Void)?

    @State private var wallet = AppWallet.shared
    @State private var email = ""
    @State private var code = ""
    @State private var copied = false
    @State private var signature: String?
    @State private var lastProblem: WalletProblem?

    /// May this launch start the real Coinbase client? Always on an iPhone.
    private var isOn: Bool { Features.realWalletClient }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                banner
                Text("Wallet diagnostics")
                    .font(.display(28))
                    .foregroundStyle(Palette.text)
                switchRow
                if isOn {
                    stateLine
                    content
                } else {
                    Text("This simulator launch runs on a stand-in wallet. Nothing from Coinbase has started. Launch with -wallet YES for the real client.")
                        .font(.ui(.body)).foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("wallet.off")
                }
                if let problem = wallet.problem ?? lastProblem { problemView(problem) }
                details
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.background)
        .toolbar {
            if let onClose {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close", action: onClose)
                }
            }
        }
        .task(id: isOn) {
            if isOn { await wallet.restore() }
        }
    }

    // MARK: Parts

    private var banner: some View {
        Text("Debug only. Nothing here moves money. Sending is sealed in this version.")
            .font(.ui(.subheadline, weight: .semibold))
            .foregroundStyle(Palette.onFill)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Palette.magenta, in: CutCorner(cut: 8))
            .padding(.top, 8)
            .accessibilityAddTraits(.isHeader)
    }

    private var switchRow: some View {
        // Not a switch any more: it says whether this launch may start the real client.
        VStack(alignment: .leading, spacing: 2) {
            Text("Coinbase client").font(.ui(.body, weight: .semibold)).foregroundStyle(Palette.text)
            Text(isOn ? "Real" : "Stand-in (simulator)").font(.mono(.caption)).foregroundStyle(Palette.muted)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("wallet.switch")
    }

    private var stateLine: some View {
        HStack(spacing: 8) {
            Text("State").kitLabel()
            Text(stateText).font(.mono(.footnote)).foregroundStyle(Palette.text)
                .accessibilityIdentifier("wallet.state")
            if case .working = wallet.state { MosaicLoader(size: 16) }
        }
    }

    private var stateText: String {
        switch wallet.state {
        case .signedOut: return wallet.awaitingCode ? "signed out, code sent" : "signed out"
        case .working(let what): return "working: \(what)"
        case .ready: return "ready"
        case .failed(let p): return "failed: \(p.kind.rawValue)"
        }
    }

    @ViewBuilder
    private var content: some View {
        switch wallet.state {
        case .ready(let address): ready(address)
        case .working: EmptyView()
        case .signedOut, .failed:
            if wallet.awaitingCode { codeStep } else { signInStep }
        }
    }

    private var signInStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { run { await wallet.signIn(.apple) } } label: { label("Continue with Apple") }
                .buttonStyle(CutButtonStyle(.primary))
                .accessibilityIdentifier("wallet.apple")
            Button { run { await wallet.signIn(.google) } } label: { label("Continue with Google") }
                .buttonStyle(CutButtonStyle(.secondary))
                .accessibilityIdentifier("wallet.google")
            Text("Email").kitLabel().padding(.top, 8)
            TextField("name@example.com", text: $email)
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.send)
                .onSubmit(sendCode)
                .font(.ui(.body))
                .padding(12)
                .background(Palette.surface, in: CutCorner(cut: 6))
                .accessibilityIdentifier("wallet.email")
            Button(action: sendCode) { label("Send code") }
                .buttonStyle(CutButtonStyle(.secondary))
                .disabled(email.isEmpty)
                .accessibilityIdentifier("wallet.send")
        }
    }

    private var codeStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Enter the 6-digit code from the email.")
                .font(.ui(.body)).foregroundStyle(Palette.muted)
            TextField("123456", text: $code)
                .textContentType(.oneTimeCode)
                .keyboardType(.numberPad)
                .font(.mono(.title3))
                .padding(12)
                .background(Palette.surface, in: CutCorner(cut: 6))
                .accessibilityIdentifier("wallet.code")
            Button { run { await wallet.verifyEmail(code: code) } } label: { label("Verify") }
                .buttonStyle(CutButtonStyle(.primary))
                .disabled(code.filter(\.isNumber).count != 6)
            Button("Use another email") {
                code = ""
                wallet.cancelCode()
            }
            .buttonStyle(CutButtonStyle(.quiet))
        }
    }

    private func ready(_ address: String) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Wallet address").kitLabel()
                Text(address)
                    .font(.mono(.body))
                    .foregroundStyle(Palette.text)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("wallet.address")
                Button(copied ? "Copied" : "Copy") {
                    UIPasteboard.general.string = address
                    copied = true
                }
                .buttonStyle(CutButtonStyle(.secondary))
                fact("Account", wallet.accountOrigin ?? "restored session")
                fact("Sign-in methods", wallet.methods.map(\.rawValue).joined(separator: ", ").ifEmpty("none listed"))
                fact("MFA enrolled", wallet.mfaEnrolled.joined(separator: ", ").ifEmpty("no"))
            }
            .cutCard()

            VStack(alignment: .leading, spacing: 10) {
                Button { signTest() } label: { label("Sign a test message") }
                    .buttonStyle(CutButtonStyle(.primary))
                    .accessibilityIdentifier("wallet.signTest")
                Text("Signs only: \u{201C}\(WalletText.testMessage)\u{201D}")
                    .font(.ui(.footnote)).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                if let signature {
                    fact("Signature", WalletText.ends(of: signature))
                }
            }

            HStack(spacing: 12) {
                Button("Link Apple") { link { await wallet.linkApple() } }
                    .buttonStyle(CutButtonStyle(.secondary))
                Button("Link Google") { link { await wallet.linkGoogle() } }
                    .buttonStyle(CutButtonStyle(.secondary))
            }

            Button("Sign out") {
                run {
                    await wallet.signOut()
                    code = ""
                    copied = false
                    signature = nil
                }
            }
            .buttonStyle(CutButtonStyle(.quiet))
        }
    }

    private func problemView(_ problem: WalletProblem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(problem.sentence)
                .font(.ui(.body, weight: .semibold))
                .foregroundStyle(Palette.text)
                .accessibilityIdentifier("wallet.problem")
            Text("\(problem.kind.rawValue)  \(problem.detail)")
                .font(.mono(.caption))
                .foregroundStyle(Palette.muted)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("wallet.rawError")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .overlay(CutCorner(cut: 8).strokeBorder(Palette.magenta, lineWidth: 1))
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Details").kitLabel()
            Group {
                Text("SDK  privy-ios 2.19.1")
                Text("Bundle  \(Bundle.main.bundleIdentifier ?? "?")")
                Text("URL scheme  \(PrivyWallet.callbackScheme)")
                Text("Privy app  \(PrivyWallet.isConfigured ? PrivyWallet.appId : "not set")")
                Text("MFA on project  \(wallet.project.map { $0.mfaEnabled ? "yes" : "no" } ?? "unknown")")
                Text("SDK starts this launch  \(WalletStarter.started)")
            }
            .font(.mono(.caption))
            .foregroundStyle(Palette.muted)
            .textSelection(.enabled)
        }
        .padding(.top, 8)
    }

    private func fact(_ name: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(name).kitLabel()
            Text(value).font(.ui(.footnote)).foregroundStyle(Palette.text)
        }
    }

    private func label(_ title: String) -> some View {
        Text(title).frame(maxWidth: .infinity)
    }

    // MARK: Actions

    private func run(_ body: @escaping () async -> Void) {
        lastProblem = nil
        Task { await body() }
    }

    private func sendCode() {
        run { await wallet.signIn(.email, email: email) }
    }

    private func signTest() {
        signature = nil
        run {
            switch await wallet.signTestMessage() {
            case .success(let s): signature = s
            case .failure(let p): lastProblem = p
            }
        }
    }

    private func link(_ body: @escaping () async -> WalletProblem?) {
        run { lastProblem = await body() }
    }
}

private extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}
#endif
