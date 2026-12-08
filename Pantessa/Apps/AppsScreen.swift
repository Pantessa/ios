#if DEBUG
import SwiftUI

// Apps (2026-12-08), reached from one row on the Wallet tab.
//   The list   one line per app that is on: its mark, its name, what it does, one figure.
//   An app     what this wallet holds there, and the sentences the site offers for it.
//   The picker every app, each with a switch.
// At rest nothing here explains itself. A sentence is typed into the prompt (Ask), never run.

/// An app's mark on a flat square. One colour, the text colour: the mark names the app,
/// it is not decoration, and the palette's colours stay Pantessa's and the market's.
struct AppMark: View {
    let app: WalletApp
    var size: CGFloat = 36

    var body: some View {
        Image(app.mark)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .foregroundStyle(Palette.text)
            .padding(size * 0.24)
            .frame(width: size, height: size)
            .background(Palette.surface)
            .accessibilityHidden(true)
    }
}

// MARK: - The list

struct AppsScreen: View {
    let store: AppsStore
    let address: String
    /// Opens the wallet's own trade sheet (slice 2). The Wallet tab owns that sheet and
    /// its checks; this screen only asks for it. Nil: no "Swap" button.
    var swap: (() -> Void)? = nil

    @State private var open: WalletApp? = AppsDebug.opened
    @State private var picking = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if store.on.isEmpty {
                    none
                } else {
                    list
                    if !store.failed.isEmpty, store.holds(address) {
                        Text(AppsStore.failedSentence)
                            .font(.ui(.footnote))
                            .foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("apps-failed")
                    }
                    Button { picking = true } label: {
                        Text("Add or remove apps").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(CutButtonStyle(.secondary))
                    .accessibilityIdentifier("apps-edit")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .background(Palette.background)
        .navigationTitle("Apps")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { AskButton() }
        }
        .refreshable { await store.load(address, fresh: true) }
        .task(id: address) { await store.load(address) }
        .navigationDestination(item: $open) { app in
            AppPage(store: store, app: app, address: address, swap: app.id == "uniswap" ? swap : nil)
        }
        .sheet(isPresented: $picking) {
            AppPicker(store: store)
        }
    }

    private var list: some View {
        VStack(spacing: 0) {
            Hairline()
            ForEach(store.sections(for: address)) { section in
                Button { open = section.app } label: {
                    HStack(spacing: 12) {
                        AppMark(app: section.app)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(section.app.name).font(.ui(.body)).foregroundStyle(Palette.text)
                            Text(section.app.does).font(.ui(.footnote)).foregroundStyle(Palette.muted)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        if let figure = section.figure {
                            Text(figure)
                                .font(.mono(.body))
                                .monospacedDigit()
                                .foregroundStyle(Palette.text)
                                .lineLimit(1)
                        } else if store.isReading(section.app, for: address) {
                            ProgressView().controlSize(.small)
                        }
                        Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Palette.muted)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 60)
                }
                .buttonStyle(WalletRowButtonStyle())
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("apps-row-\(section.app.id)")
                Hairline()
            }
        }
    }

    /// Every app switched off.
    private var none: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("No apps on.")
                .font(.display(26))
                .foregroundStyle(Palette.text)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("apps-none")
            Button { picking = true } label: {
                Text("Add an app").frame(maxWidth: .infinity)
            }
            .buttonStyle(CutButtonStyle(.primary))
            .accessibilityIdentifier("apps-edit")
        }
    }
}

// MARK: - One app

struct AppPage: View {
    let store: AppsStore
    let app: WalletApp
    let address: String
    var swap: (() -> Void)? = nil

    @Environment(AppRouter.self) private var router: AppRouter?

    private var section: AppSection { store.section(app, for: address) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 12) {
                    AppMark(app: app, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.name)
                            .font(.display(26))
                            .foregroundStyle(Palette.text)
                            .accessibilityAddTraits(.isHeader)
                        Text(app.does).font(.ui(.subheadline)).foregroundStyle(Palette.muted)
                    }
                }
                if let swap {
                    VStack(alignment: .leading, spacing: 8) {
                        Button(action: swap) { Text("Swap").frame(maxWidth: .infinity) }
                            .buttonStyle(CutButtonStyle(.primary))
                            .accessibilityIdentifier("app-swap")
                        Text("ETH, WETH, USDC, USDbC and DAI on Base. You sign in your own wallet.")
                            .font(.ui(.footnote)).foregroundStyle(Palette.muted)
                    }
                }
                if section.tiles.isEmpty {
                    if store.isReading(app, for: address) {
                        MosaicLoader(size: 36).frame(maxWidth: .infinity, minHeight: 120)
                    } else {
                        Text(store.failed.contains(app.id) ? AppsStore.failedSentence : Self.nothing)
                            .fixedSize(horizontal: false, vertical: true)
                            .font(.ui(.body))
                            .foregroundStyle(Palette.muted)
                            .accessibilityIdentifier("app-nothing")
                    }
                } else {
                    ForEach(section.tiles) { tile in card(tile) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .background(Palette.background)
        .navigationTitle(app.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { AskButton() }
        }
        // The page reads for itself: the list's own read stops when this page covers it.
        .refreshable { await store.load(address, fresh: true) }
        .task(id: address) { await store.load(address) }
    }

    static let nothing = "Nothing to show for this wallet."

    @ViewBuilder
    private func card(_ tile: AppTile) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let headline = tile.headline {
                VStack(alignment: .leading, spacing: 2) {
                    Text(headline)
                        .font(.mono(.largeTitle))
                        .monospacedDigit()
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .accessibilityIdentifier("app-headline")
                    if let caption = tile.caption {
                        Text(caption).font(.ui(.footnote)).foregroundStyle(Palette.muted)
                    }
                }
            } else if tile.failed, let message = tile.message {
                // Only a card that failed says so in the site's words. A card with nothing
                // in it is its short title and its sentences: no paragraph at rest.
                Text(message)
                    .font(.ui(.body))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("app-message")
            } else {
                Text(tile.title).font(.ui(.body, weight: .medium)).foregroundStyle(Palette.text)
            }

            if !tile.rows.isEmpty {
                VStack(spacing: 0) {
                    Hairline()
                    ForEach(tile.rows) { row in
                        HStack(alignment: .center, spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.label).font(.ui(.body)).foregroundStyle(Palette.text).lineLimit(1)
                                if let sub = row.sub {
                                    Text(sub).font(.ui(.footnote)).foregroundStyle(Palette.muted).lineLimit(1)
                                }
                            }
                            Spacer(minLength: 8)
                            if let value = row.value {
                                Text(value)
                                    .font(.mono(.body))
                                    .monospacedDigit()
                                    .foregroundStyle(Palette.text)
                                    .lineLimit(1)
                            }
                        }
                        .frame(minHeight: 52)
                        .accessibilityElement(children: .combine)
                        Hairline()
                    }
                }
            }

            if !tile.asks.isEmpty {
                VStack(spacing: 0) {
                    if tile.rows.isEmpty { Hairline() }
                    ForEach(tile.asks) { ask in
                        Button { type(ask) } label: {
                            HStack(spacing: 8) {
                                Text(ask.label).font(.ui(.body)).foregroundStyle(Palette.violet)
                                    .lineLimit(2).multilineTextAlignment(.leading)
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Palette.muted)
                                    .accessibilityHidden(true)
                            }
                            .frame(minHeight: 48)
                        }
                        .buttonStyle(WalletRowButtonStyle())
                        .accessibilityHint("Types this into Ask")
                        .accessibilityIdentifier("app-ask")
                        Hairline()
                    }
                }
            }
        }
    }

    /// Types the sentence into the prompt. The person reads it there and presses Go; the
    /// prompt runs what the phone can do behind its own review, and offers the rest to
    /// pantessa.com. With no prompt to open (a harness with no router) nothing happens: a
    /// card's words never open a page by themselves.
    private func type(_ ask: AppAsk) {
        guard let router, Features.wallet else { return }
        Haptics.tap()
        router.openAsk(ask.prompt)
    }
}

// MARK: - The picker

struct AppPicker: View {
    let store: AppsStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    Hairline()
                    ForEach(AppCatalog.all) { app in
                        Toggle(isOn: Binding(
                            get: { store.isOn(app) },
                            set: { _ in Task { await store.toggle(app) } })) {
                            HStack(spacing: 12) {
                                AppMark(app: app)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(app.name).font(.ui(.body)).foregroundStyle(Palette.text)
                                    Text(app.does).font(.ui(.footnote)).foregroundStyle(Palette.muted)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .tint(Palette.violet)
                        .frame(minHeight: 60)
                        .accessibilityIdentifier("apps-toggle-\(app.id)")
                        Hairline()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(Palette.background)
            .navigationTitle("Apps")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(.ui(.body, weight: .medium))
                        .tint(Palette.violet)
                        .accessibilityIdentifier("apps-done")
                }
            }
        }
    }
}

// MARK: - Debug stand-ins (they talk to nothing)

/// `-appsDemo sample|empty|error`: the apps read without the network.
struct SampleApps: AppsReading {
    enum Mode: String, Sendable { case sample, empty, error }
    let mode: Mode

    func appTiles(address: String, slugs: [String]) async throws -> [AppTile] {
        switch mode {
        case .error: throw APIError.offline
        case .empty: return []
        case .sample: return Self.tiles.filter { slugs.contains($0.slug) }
        }
    }

    static let tiles: [AppTile] = [
        AppTile(id: "uniswap-free-preview", slug: "uniswap-free", title: "Ready when you are",
                message: "Your holdings are on the Wallet tab. Here is what Uniswap can do with them.",
                asks: [AppAsk(label: "Swap 0.01 ETH for USDC on Base", prompt: "Swap 0.01 ETH for USDC on Base"),
                       AppAsk(label: "Quote a swap", prompt: "Quote swapping 100 USDC to ETH on Base")]),
        AppTile(id: "cow-free-preview", slug: "cow-free", title: "Nothing here yet",
                message: "No CoW trades from this wallet yet.",
                asks: [AppAsk(label: "Quote a swap", prompt: "Quote swapping 100 USDC to WETH on CoW")]),
        AppTile(id: "aave-position", slug: "aave", title: "Your Aave position", subtitle: "health factor 2.41",
                headline: "$1,204.00", caption: "supplied on Ethereum",
                rows: [AppRow(id: 0, label: "USDC", value: "$1,000.00", sub: "supplied \u{00B7} 4.1% APY", tone: .pos),
                       AppRow(id: 1, label: "WETH", value: "$204.00", sub: "supplied \u{00B7} 1.9% APY", tone: .pos)],
                asks: [AppAsk(label: "Supply 10 USDC", prompt: "Supply 10 USDC to Aave on Ethereum"),
                       AppAsk(label: "Withdraw my USDC", prompt: "Withdraw all my USDC from Aave")]),
        AppTile(id: "lido-position", slug: "lido-free", title: "Your Lido position",
                headline: "$310.20", caption: "0.2163 stETH total staked",
                rows: [AppRow(id: 0, label: "stETH", value: "$310.20", sub: "rebasing daily", tone: .pos)],
                asks: [AppAsk(label: "Stake 0.1 ETH", prompt: "Stake 0.1 ETH on Lido")]),
    ]
}

enum AppsDebug {
    @MainActor
    static func store() -> AppsStore {
        // A stand-in wallet, read or account (`-walletPreview`, `-walletBalances`, `-demoLinks`)
        // has a made-up address: it never reads the live site for it, so it gets the stand-in
        // cards whether or not `-appsDemo` was passed.
        let asked = DebugLaunch.appsDemo.flatMap({ SampleApps.Mode(rawValue: $0) })
        let standIn = DebugLaunch.walletPreview != nil || DebugLaunch.walletBalances != nil || DebugLaunch.demoLinks
        guard let mode = asked ?? (standIn ? .sample : nil) else { return AppsStore() }
        // A stand-in run keeps its picks to itself: nothing is written to the app's own.
        let defaults = UserDefaults(suiteName: "apps.demo") ?? .standard
        defaults.removePersistentDomain(forName: "apps.demo")
        if let on = DebugLaunch.appsOn { defaults.set(on, forKey: AppPicks.key) }
        return AppsStore(reader: SampleApps(mode: mode), defaults: defaults)
    }

    /// `-appsOpen <app id>`: the Apps screen opens on that app's page.
    static var opened: WalletApp? { DebugLaunch.appsOpen.flatMap { AppCatalog.app($0) } }
}
#endif
