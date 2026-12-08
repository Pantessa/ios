import SwiftUI

struct LinksView: View {
    @Environment(Account.self) private var account
    @Environment(LinksStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    /// The frame this page is shown in (squad ios-seamless). Nil in a harness.
    @Environment(ShellState.self) private var shell: ShellState?

    @State private var showConnect: Bool = {
        #if DEBUG
        return DebugLaunch.connectSheet || DebugLaunch.connectScreen != nil
        #else
        return false
        #endif
    }()
    @State private var path: [CreatorLink] = []
    /// Why the account flow is open: the door, the removed-phone notice, or a link into the app.
    @State private var flowReason: AccountFlow.Reason = .links

    private struct PollKey: Equatable {
        let key: String?
        let active: Bool
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if account.isConnected {
                        connected
                    } else {
                        signedOut
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .debugScrollBottom()
            .background(Palette.background)
            .screenTitle("Links")
            .toolbar {
                // Links is a page behind the left menu: back goes to where the person was.
                ToolbarItem(placement: .topBarLeading) { ShellBackButton() }
            }
            // With a link's page pushed, a swipe from the left edge is this stack's back swipe.
            .onChange(of: path.count, initial: true) { shell?.pageDepth = path.count }
            .navigationDestination(for: CreatorLink.self) { LinkDetailView(link: $0) }
            .refreshable { await store.refresh(key: account.bearer) }
            .task(id: PollKey(key: account.connectionID, active: scenePhase == .active)) {
                guard scenePhase == .active else { return }
                await account.refreshIdentity()
                await store.poll(key: account.bearer)
            }
            // A 401 on a read: the phone was removed on the site. Sign out here and say so.
            .onChange(of: store.error) {
                if store.error == .unauthorized, account.isConnected {
                    account.connectionEnded()
                }
            }
            // A pair link or a sign-in callback opened the app: show what is happening.
            // Once per link: this screen is made again each time it opens.
            .onChange(of: account.attention, initial: true) {
                guard account.attention > (shell?.attentionSeen ?? 0) else { return }
                shell?.attentionSeen = account.attention
                open(.manual)
            }
            .accountFlow(isPresented: $showConnect, reason: flowReason)
            #if DEBUG
            .onAppear {
                if let slug = DebugLaunch.link, path.isEmpty, let link = store.mine?.links.first(where: { $0.slug == slug }) {
                    path = [link]
                }
            }
            #endif
        }
    }

    // MARK: Connected

    @ViewBuilder
    private var connected: some View {
        if let error = store.error {
            ErrorBanner(error: error) { EmptyView() }
        }

        if let mine = store.mine {
            EarningsCard(earnings: mine.earnings)

            if !mine.links.isEmpty {
                SectionTitle("All links")
                FunnelBars(funnel: mine.totalFunnel)
                    .cutCard()
            }

            let weeks = Array(mine.earnings.weekly.prefix(12).reversed())
            if weeks.contains(where: { $0.signedUsd > 0 }) {
                SectionTitle("Signed volume by week")
                TileWeeks(weeks: weeks)
                    .cutCard()
            }

            SectionTitle(mine.links.isEmpty ? "Your links" : "Your links (\(mine.links.count))")
            if mine.links.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("No links yet. Make your first one on pantessa.com, then watch it here.")
                        .font(.subheadline)
                        .foregroundStyle(Palette.muted)
                    Link("Make a link", destination: Site.linksStudio)
                        .buttonStyle(CutButtonStyle(.quiet, flush: true))
                }
                .cutCard()
            } else {
                VStack(spacing: 0) {
                    ForEach(mine.links) { link in
                        NavigationLink(value: link) {
                            CreatorLinkRow(link: link)
                        }
                        .buttonStyle(.plain)
                        Hairline()
                    }
                }
            }

            if let updated = store.lastUpdated {
                Text("Updated \(Format.clock(updated))")
                    .font(.mono(.caption))
                    .foregroundStyle(Palette.muted)
            }
        } else if store.error == nil {
            MosaicLoader(size: 44)
                .frame(maxWidth: .infinity, minHeight: 200)
        }
    }

    private func open(_ reason: AccountFlow.Reason) {
        flowReason = reason
        showConnect = true
    }

    // MARK: Signed out

    @ViewBuilder
    private var signedOut: some View {
        if let notice = account.notice {
            VStack(alignment: .leading, spacing: 12) {
                Label {
                    Text(notice)
                        .font(.ui(.subheadline))
                        .foregroundStyle(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "iphone.slash")
                        .foregroundStyle(Palette.magenta)
                        .accessibilityHidden(true)
                }
                .accessibilityIdentifier("account-notice")
                Button { open(.reconnect(notice)) } label: {
                    Text("Log in again").frame(maxWidth: .infinity)
                }
                .buttonStyle(CutButtonStyle(.secondary))
                .accessibilityIdentifier("log-in-again")
            }
            .cutCard()
            .padding(.top, 8)
        }

        VStack(alignment: .leading, spacing: 16) {
            TileStrip(count: 5, size: 12)
            Text("See how your links are doing")
                .font(.display(28))
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
            Text("A link carries one trade. When someone swaps through yours, the fee is 0.50% and half of it is yours.")
                .font(.ui(.body))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            Button { open(.links) } label: {
                Text("Create an account or log in").frame(maxWidth: .infinity)
            }
            .buttonStyle(CutButtonStyle(.primary))
            .accessibilityIdentifier("links-door")
            Link(destination: Site.linksDocs) {
                Text("How links work").frame(maxWidth: .infinity)
            }
            .buttonStyle(CutButtonStyle(.quiet))
        }
        .cutCard(padding: 20)
        .padding(.top, 8)

        if let error = store.error, store.board == nil {
            ErrorBanner(error: error) { EmptyView() }
        }

        if let board = store.board {
            if !board.byMoved.isEmpty {
                SectionTitle("Most moved")
                boardList(board.byMoved)
            }
            if !board.byRecent.isEmpty {
                SectionTitle("Newest links")
                boardList(board.byRecent)
            }
        } else if store.error == nil {
            MosaicLoader(size: 44)
                .frame(maxWidth: .infinity, minHeight: 120)
        }
    }

    private func boardList(_ rows: [BoardRow]) -> some View {
        VStack(spacing: 0) {
            Hairline()
            ForEach(rows) { row in
                Link(destination: row.publicURL) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .top) {
                            Text(row.ask)
                                .font(.ui(.subheadline, weight: .medium))
                                .foregroundStyle(Palette.text)
                                .multilineTextAlignment(.leading)
                                .lineLimit(2)
                            Spacer(minLength: 8)
                            Image(systemName: "arrow.up.right")
                                .font(.footnote)
                                .foregroundStyle(Palette.muted)
                        }
                        MetricGrid {
                            Metric(label: "Opens", value: Format.count(row.opens))
                            Metric(label: "Trades", value: Format.count(row.claims))
                            Metric(label: "Moved", value: Format.usd(row.movedUsd))
                        }
                    }
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Hairline()
            }
        }
    }
}

// MARK: - Pieces

struct ErrorBanner<Action: View>: View {
    let error: APIError
    @ViewBuilder let action: () -> Action

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: error == .offline ? "wifi.slash" : "exclamationmark.triangle")
                .foregroundStyle(Palette.muted)
            VStack(alignment: .leading, spacing: 8) {
                Text(error == .offline ? "No connection. Pull down to try again." : error.message)
                    .font(.ui(.subheadline))
                    .foregroundStyle(Palette.text)
                action()
            }
        }
        .cutCard()
    }
}

private struct EarningsCard: View {
    let earnings: Earnings

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Earned from links")
                    .kitLabel()
                Text(Format.usd(earnings.totalEarnedUsd))
                    .font(.mono(.largeTitle))
                    .monospacedDigit()
                    .foregroundStyle(Palette.text)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            Hairline()
            MetricGrid(minimum: 96) {
                Metric(label: "Claimable", value: Format.usd(earnings.claimableUsd))
                Metric(label: "Paid in swaps", value: Format.usd(earnings.paidOnchainUsd), color: earnings.paidOnchainUsd > 0 ? Palette.up : Palette.text)
                Metric(label: "Claimed", value: Format.usd(earnings.claimedUsd), color: earnings.claimedUsd > 0 ? Palette.up : Palette.text)
                Metric(label: "Signed volume", value: Format.usd(earnings.totalSignedUsd))
                Metric(label: "Wallets referred", value: Format.count(earnings.referredWallets))
            }
            Text("Payouts start at \(Format.usd(earnings.minClaimUsd)). Claim on pantessa.com.")
                .font(.ui(.footnote))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .cutCard(padding: 18)
        .padding(.top, 8)
    }
}

private struct CreatorLinkRow: View {
    let link: CreatorLink

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                Text(link.ask)
                    .font(.ui(.subheadline, weight: .medium))
                    .foregroundStyle(Palette.text)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.muted)
            }
            MetricGrid {
                Metric(label: "Opens", value: Format.count(link.funnel.open))
                Metric(label: "Signed", value: Format.count(link.funnel.signed))
                Metric(label: "Moved", value: Format.usd(link.signedUsd))
                Metric(label: "Earned", value: Format.usd(link.earnedUsd), color: link.earnedUsd > 0 ? Palette.up : Palette.text)
            }
        }
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}
