import SwiftUI

struct AboutView: View {
    @Environment(Account.self) private var account
    @State private var showAccount = false
    #if DEBUG
    @State private var walletOn = Features.wallet
    #endif
    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    header

                    section("Account") {
                        Button { showAccount = true } label: {
                            rowLabel(
                                account.isConnected
                                    ? "Connected as \(account.address.map(WalletAddress.short) ?? "your account")"
                                    : "Create an account or log in",
                                icon: account.isConnected ? "person.crop.circle.fill" : "person.crop.circle",
                                trailing: "chevron.right"
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("about-account")
                        Hairline()
                        if account.isConnected {
                            SignOutButton()
                                .padding(.top, 12)
                        }
                    }

                    section("Pantessa") {
                        row("Open pantessa.com", icon: "safari", url: Site.base)
                        row("How links work", icon: "link", url: Site.linksDocs)
                        row("Creator earnings", icon: "dollarsign.circle", url: Site.earningsDocs)
                    }

                    section("Talk to us") {
                        row("hello@pantessa.com", icon: "envelope", url: Site.email)
                        row("@askPantessa on X", icon: "at", url: Site.x)
                        row("Telegram", icon: "paperplane", url: Site.telegram)
                    }

                    section("Legal") {
                        row("Privacy", icon: "hand.raised", url: Site.privacy)
                        row("Terms", icon: "doc.text", url: Site.terms)
                        row("Formerly Yeetful", icon: "arrow.triangle.2.circlepath", url: Site.rebrand)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Prices come from public market feeds and can lag the market. Nothing in this app is investment advice.")
                            .font(.ui(.footnote))
                            .foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("Version").kitLabel()
                            Text(version)
                                .font(.mono(.footnote))
                                .foregroundStyle(Palette.text)
                        }
                        .accessibilityElement(children: .combine)
                        Text("Yeetful, Inc. dba Pantessa.")
                            .font(.ui(.footnote))
                            .foregroundStyle(Palette.muted)
                    }

                    // BEGIN spike cdp-wallet: debug builds only, never in Release.
                    #if DEBUG
                    section("Debug") {
                        // Lane account-flow: the one switch for everything that signs or sends.
                        Toggle(isOn: $walletOn) {
                            Text("Wallet (in development)")
                                .font(.ui(.body))
                                .foregroundStyle(Palette.text)
                        }
                        .tint(Palette.violet)
                        .frame(minHeight: 48)
                        .onChange(of: walletOn) { _, on in Features.setWallet(on) }
                        .accessibilityIdentifier("wallet-toggle")
                        Text("Takes effect the next time the app opens.")
                            .font(.ui(.footnote))
                            .foregroundStyle(Palette.muted)
                        Hairline()
                        NavigationLink {
                            WalletSpikeView()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "hammer")
                                    .font(.body)
                                    .foregroundStyle(Palette.violet)
                                    .frame(width: 24)
                                    .accessibilityHidden(true)
                                Text("Wallet diagnostics")
                                    .font(.ui(.body))
                                    .foregroundStyle(Palette.text)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.footnote)
                                    .foregroundStyle(Palette.muted)
                                    .accessibilityHidden(true)
                            }
                            .frame(minHeight: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Hairline()
                    }
                    #endif
                    // END spike cdp-wallet
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
            .debugScrollBottom()
            .background(Palette.background)
            .screenTitle("About")
            // Squad ios-act: Ask is on every tab. Switch on only.
            #if DEBUG
            .toolbar {
                if Features.wallet {
                    ToolbarItem(placement: .topBarTrailing) { AskButton() }
                }
            }
            #endif
            .accountFlow(isPresented: $showAccount, reason: .manual)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 12) {
                Image("CutP")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 40, height: 40)
                Image("Wordmark")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 28)
                    .foregroundStyle(Palette.text)
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 3) {
                    TileStrip(count: 3, size: 10, offset: 0)
                    TileStrip(count: 3, size: 10, offset: 3)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Pantessa")

            Text("The live market you can act on.")
                .font(.display(28))
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)

            Text("Check charts and your links here. Trades are built on pantessa.com and signed in your own wallet. Pantessa never holds your money.")
                .font(.ui(.subheadline))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)

            Text("To see your own links, log in here or pair with a computer where you are already signed in. \(AccountFlow.promise)")
                .font(.ui(.subheadline))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 8)
    }

    private func section<Rows: View>(_ title: String, @ViewBuilder rows: () -> Rows) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .kitLabel()
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                Hairline()
                rows()
            }
        }
    }

    private func rowLabel(_ title: String, icon: String, trailing: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.body)
                .foregroundStyle(Palette.violet)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(title)
                .font(.ui(.body))
                .foregroundStyle(Palette.text)
                .multilineTextAlignment(.leading)
            Spacer()
            Image(systemName: trailing)
                .font(.footnote)
                .foregroundStyle(Palette.muted)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }

    private func row(_ title: String, icon: String, url: URL) -> some View {
        VStack(spacing: 0) {
            Link(destination: url) {
                rowLabel(title, icon: icon, trailing: "arrow.up.right")
            }
            .buttonStyle(.plain)
            Hairline()
        }
    }
}
