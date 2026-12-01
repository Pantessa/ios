import SwiftUI
import UIKit

/// Who is connected on this iPhone, how, and the way out. Reached from the
/// account button on Markets and Links, and from About.
struct AccountScreen: View {
    @Environment(Account.self) private var account
    /// The app's wallet: in the environment only while `Features.wallet` is on.
    @Environment(AppWallet.self) private var wallet: AppWallet?
    @State private var copied = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 14) {
                    ConnectedMosaic(celebrate: false)
                    Text("Your account")
                        .font(.display(30))
                        .foregroundStyle(Palette.text)
                        .accessibilityAddTraits(.isHeader)
                }

                VStack(alignment: .leading, spacing: 0) {
                    if let address = account.address {
                        addressRow(address)
                        Hairline()
                    }
                    // fix-ios #8: say which is which when the wallet is not the account's.
                    if let mismatch = WalletMatch.mismatch(account: account.address, wallet: wallet?.address) {
                        Text(mismatch)
                            .font(.ui(.body)).foregroundStyle(Palette.text)
                            .padding(.vertical, 10)
                            .accessibilityIdentifier("wallet-mismatch")
                        Hairline()
                    }
                    if let handle = account.handle {
                        FactRow(label: "Page", value: "pantessa.com/l/\(handle)")
                        Hairline()
                    }
                    if case .accessKey(let key)? = account.credential {
                        FactRow(label: "Access key", value: AccessKey.preview(key), mono: true)
                        Hairline()
                    }
                    FactRow(label: "How", value: account.isDemo ? "Sample numbers" : (account.method ?? .signedIn).sentence)
                    if account.credential?.isDeviceToken == true, let name = account.deviceName {
                        Hairline()
                        FactRow(label: "Listed as", value: name)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.surface, in: CutCorner(cut: 12))
                .overlay(CutCorner(cut: 12).strokeBorder(Palette.hairline, lineWidth: 1))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("connected-card")

                // Lane join: the wallet's own screens, switch on only.
                #if DEBUG
                if Features.wallet, let wallet {
                    AccountWalletSection(wallet: wallet)
                }
                #endif

                VStack(spacing: 0) {
                    Hairline()
                    siteRow("Manage sign-in methods on pantessa.com", icon: "person.badge.key", url: Site.signInMethods)
                        .accessibilityIdentifier("manage-sign-in")
                    siteRow("Make or claim links on pantessa.com", icon: "link", url: Site.linksStudio)
                }

                Text(account.credential?.isDeviceToken == false
                    ? "This iPhone only reads your account with the key. Signing out removes the key from this iPhone. To switch it off everywhere, revoke it on your keys page."
                    : "\(AccountFlow.promise) You can also remove this iPhone from your account at \(Site.pairPageLabel).")
                    .font(.ui(.footnote))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)

                SignOutButton()
            }
            .padding(20)
        }
        .background(Palette.background)
        .navigationTitle("Account")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Security N1 (squad ios-act): the address is called "Wallet" only when this iPhone
    /// holds that wallet (signed in to it here, or connected by its own signature). On a
    /// phone that was paired or signed in on the web it is the account's address, which the
    /// site named: it says who is connected, not where to send money.
    private var addressIsThisPhonesWallet: Bool {
        wallet?.address != nil || account.method == .wallet
    }

    /// The short address, with a copy button. Copying takes the whole address.
    private func addressRow(_ address: String) -> some View {
        let name = addressIsThisPhonesWallet ? "Wallet" : "Account"
        return HStack(alignment: .center) {
            Text(name).kitLabel()
            Spacer(minLength: 16)
            Text(WalletAddress.short(address))
                .font(.mono(.subheadline))
                .foregroundStyle(Palette.text)
                .accessibilityLabel("\(name) \(WalletAddress.short(address))")
            Button {
                UIPasteboard.general.string = address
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
            .accessibilityLabel(copied ? "Copied" : (addressIsThisPhonesWallet ? "Copy wallet address" : "Copy account address"))
            .accessibilityIdentifier("copy-address")
            .padding(.trailing, -12)
        }
        .frame(minHeight: 48)
    }

    private func siteRow(_ title: String, icon: String, url: URL) -> some View {
        VStack(spacing: 0) {
            Link(destination: url) {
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
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Image(systemName: "arrow.up.right")
                        .font(.footnote)
                        .foregroundStyle(Palette.muted)
                        .accessibilityHidden(true)
                }
                .padding(.vertical, 8)
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Hairline()
        }
    }
}

/// THE one "Sign out" in the app (the account screen and About both show this
/// view). It asks once, then calls `Account.signOut()`, the only sign-out there is.
struct SignOutButton: View {
    @Environment(Account.self) private var account
    @State private var confirm: Bool = {
        #if DEBUG
        return DebugLaunch.confirmSignOut
        #else
        return false
        #endif
    }()

    var body: some View {
        Button {
            confirm = true
        } label: {
            Group {
                if account.activity == .signingOut {
                    BusyLabel(text: "Signing out", tint: Palette.text)
                } else {
                    Text("Sign out")
                }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(CutButtonStyle(.secondary))
        .disabled(account.isBusy)
        .accessibilityIdentifier("sign-out")
        .confirmationDialog("Sign out of this iPhone?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) {
                Task { await account.signOut() }
            }
        } message: {
            Text("Your account stays on pantessa.com. You can log in again at any time.")
        }
    }
}

/// The connected moment: a small mosaic assembles once (the kit's drop and lock),
/// right after this iPhone connected. Otherwise, and under Reduce Motion, it simply
/// stands there.
struct ConnectedMosaic: View {
    let celebrate: Bool

    var body: some View {
        Group {
            if celebrate {
                MosaicView(columns: 8, rows: 2, assembled: true, seed: 11)
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    TileStrip(count: 8, size: 14, offset: 0)
                    TileStrip(count: 8, size: 14, offset: 3)
                }
            }
        }
        .frame(height: 34)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityHidden(true)
    }
}
