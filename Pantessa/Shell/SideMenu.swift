import SwiftUI

// Squad ios-seamless, lane shell. What is in the left menu, top to bottom: the mark, the
// account, Links, About, and at the foot the small things every app's menu carries (the
// site, X, Telegram, privacy, terms, the version). Nothing else earns a place by default.

struct SideMenu: View {
    /// What a person picked. The frame closes the menu and shows it.
    enum Pick: Equatable {
        case account
        case page(Shell.Page)
    }

    let pick: (Pick) -> Void

    @Environment(Account.self) private var account
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    head
                    accountRow
                    Hairline()
                    row("Links", id: "menu-links") { pick(.page(.links)) }
                    Hairline()
                    row("About", id: "menu-about") { pick(.page(.about)) }
                    Hairline()
                    Spacer(minLength: 32)
                    foot
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 12)
                .frame(minHeight: geo.size.height, alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    // MARK: The head: the mark, once

    private var head: some View {
        HStack(alignment: .center, spacing: 10) {
            Image("CutP")
                .resizable()
                .scaledToFit()
                .frame(width: 30, height: 30)
            Image("Wordmark")
                .resizable()
                .scaledToFit()
                .frame(height: 21)
                .foregroundStyle(Palette.text)
        }
        .frame(minHeight: 44)
        .padding(.bottom, 28)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pantessa")
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("menu-head")
    }

    // MARK: The account

    @ViewBuilder
    private var accountRow: some View {
        if account.isConnected, let who = Shell.who(handle: account.handle, address: account.address) {
            Button { pick(.account) } label: {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Account").kitLabel()
                        Text(who.name)
                            .font(who.detail == nil ? .mono(.body) : .ui(.title3, weight: .medium))
                            .foregroundStyle(Palette.text)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .truncationMode(.middle)
                        if let detail = who.detail {
                            Text(detail)
                                .font(.mono(.footnote))
                                .foregroundStyle(Palette.muted)
                                .lineLimit(1)
                                .minimumScaleFactor(0.5)
                        }
                    }
                    Spacer(minLength: 8)
                    chevron
                }
                .padding(.vertical, 14)
                .frame(minHeight: 56)
                .contentShape(Rectangle())
            }
            .buttonStyle(MenuRowStyle())
            .accessibilityLabel("Account, \(who.name)")
            .accessibilityValue("Connected")
            .accessibilityHint("Opens your account")
            .accessibilityIdentifier("menu-account")
        } else if account.isConnected {
            row("Your account", id: "menu-account") { pick(.account) }
        } else {
            // One row, the one account flow. After the site ended the connection it says so.
            Button { pick(.account) } label: {
                HStack(spacing: 12) {
                    Text(account.notice == nil ? "Log in" : "Log in again")
                        .font(.ui(.title3, weight: .medium))
                        .foregroundStyle(Palette.violet)
                    Spacer(minLength: 8)
                    chevron
                }
                .padding(.vertical, 12)
                .frame(minHeight: 56)
                .contentShape(Rectangle())
            }
            .buttonStyle(MenuRowStyle())
            .accessibilityValue("Not logged in")
            .accessibilityHint("Create an account or log in")
            .accessibilityIdentifier("menu-account")
        }
    }

    // MARK: Rows

    private var chevron: some View {
        Image(systemName: "chevron.forward")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Palette.muted)
            .accessibilityHidden(true)
    }

    private func row(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(title)
                    .font(.ui(.title3, weight: .medium))
                    .foregroundStyle(Palette.text)
                Spacer(minLength: 8)
                chevron
            }
            .padding(.vertical, 12)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(MenuRowStyle())
        .accessibilityIdentifier(id)
    }

    // MARK: The foot

    private var foot: some View {
        VStack(alignment: .leading, spacing: 0) {
            out("pantessa.com", says: "Open pantessa.com", url: Site.base, id: "menu-site")
            pair(
                out("X @askPantessa", says: "Pantessa on X, @askPantessa", url: Site.x, id: "menu-x"),
                out("Telegram", says: "Pantessa on Telegram", url: Site.telegram, id: "menu-telegram")
            )
            pair(
                out("Privacy", says: "Privacy", url: Site.privacy, id: "menu-privacy"),
                out("Terms", says: "Terms", url: Site.terms, id: "menu-terms")
            )
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Version").kitLabel()
                Text(Shell.version)
                    .font(.mono(.caption))
                    .foregroundStyle(Palette.muted)
            }
            .padding(.top, 10)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("menu-version")
        }
    }

    /// Two small links on one line, or one above the other when the text is large.
    @ViewBuilder
    private func pair(_ first: some View, _ second: some View) -> some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 0) { first; second }
        } else {
            HStack(spacing: 24) { first; second }
        }
    }

    /// A small link that leaves the app. It opens only when pressed.
    private func out(_ title: String, says label: String, url: URL, id: String) -> some View {
        Link(destination: url) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.ui(.subheadline))
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Image(systemName: "arrow.up.forward")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Palette.muted)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(MenuRowStyle())
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
}

/// A menu row under a finger: it dims, flat, and comes back. No second button look.
private struct MenuRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.5 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
