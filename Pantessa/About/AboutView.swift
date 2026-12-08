import SwiftUI

// Squad ios-seamless: About is a page behind the left menu, not a tab. The account, the
// site, X, Telegram, privacy, terms and the version are in the menu now, so they are not
// repeated here. What is left is what Pantessa is, and the few things to read.
struct AboutView: View {
    /// The frame this page is shown in. Nil in a harness.
    @Environment(ShellState.self) private var shell: ShellState?
    #if DEBUG
    @State private var walletOn = Features.wallet
    #endif

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    header

                    VStack(spacing: 0) {
                        Hairline()
                        row("How links work", icon: "link", url: Site.linksDocs)
                        row("Creator earnings", icon: "dollarsign.circle", url: Site.earningsDocs)
                        row("hello@pantessa.com", icon: "envelope", url: Site.email)
                        row("Formerly Yeetful", icon: "arrow.triangle.2.circlepath", url: Site.rebrand)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Prices come from public market feeds and can lag the market. Nothing in this app is investment advice.")
                            .font(.ui(.footnote))
                            .foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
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
                                // Pushed: a swipe from the left edge is this stack's back swipe.
                                .onAppear { shell?.pageDepth = 1 }
                                .onDisappear { shell?.pageDepth = 0 }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "hammer")
                                    .font(.body)
                                    .foregroundStyle(Palette.violet)
                                    .frame(minWidth: 24)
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
            .toolbar {
                // A page behind the left menu: back goes to where the person was.
                ToolbarItem(placement: .topBarLeading) { ShellBackButton() }
            }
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

            Text("Charts, a wallet and your links in one app. Every trade is signed in a wallet only you control. Pantessa never holds your money.")
                .font(.ui(.subheadline))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("about-what")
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
                .frame(minWidth: 24)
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
