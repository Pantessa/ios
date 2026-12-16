import SwiftUI

// Apps, reached from one row on the Wallet tab. The prompt and the bar show the same apps
// as a strip of marks (`AppStrip`); these screens are where a person sees what they hold.
//   The list   one line per app that is on: its mark, its name, what it does, one figure.
//              Its last line adds or removes apps.
//   An app     what this wallet holds there, then the sentences to ask it: the ones the
//              site wrote for this wallet first, then the app's starters. Never a dead end.
//   The picker every app, each with a switch.
// At rest nothing here explains itself. A sentence is typed into the prompt (Ask), never run.

// MARK: - The list

struct AppsScreen: View {
    let store: AppsStore
    let address: String
    /// Opens the wallet's own trade sheet (slice 2). The Wallet tab owns that sheet and
    /// its checks; this screen only asks for it. Nil: no "Swap" button.
    var swap: (() -> Void)? = nil

    @State private var open: WalletApp? = {
        #if DEBUG
        return AppsDebug.opened
        #else
        return nil
        #endif
    }()
    @State private var picking: Bool = {
        #if DEBUG
        return DebugLaunch.appsPicker
        #else
        return false
        #endif
    }()
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        #if DEBUG
        if let gallery = AppsGallery.asked {
            AppsGallery(kind: gallery).navigationTitle("Apps").navigationBarTitleDisplayMode(.inline)
        } else {
            screen
        }
        #else
        screen
        #endif
    }

    private var screen: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if store.on.isEmpty, held.isEmpty {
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
        .refreshable {
            await store.load(address, fresh: true)
            await MovesStore.shared.load(address, fresh: true)
        }
        // Again when the list of apps changes (the picker here, or the prompt's).
        .task(id: Reading(address: address, on: store.on.map(\.id))) {
            await store.load(address)
            await MovesStore.shared.load(address)
        }
        .navigationDestination(item: $open) { app in
            AppPage(store: store, app: app, address: address, swap: app.id == "uniswap" ? swap : nil)
        }
        .sheet(isPresented: $picking) {
            AppPicker(store: store)
        }
    }

    private struct Reading: Hashable {
        let address: String
        let on: [String]
    }

    /// Squad ios-plan: apps that are switched off but hold this wallet's money, as a recipe
    /// read it from Base. They are listed after the apps that are on: money in an app is
    /// never out of reach because of a switch.
    private var held: [AppSection] {
        MovesStore.shared.appsHeld(for: address, on: store.on).map { AppSection(app: $0, tiles: []) }
    }

    private var list: some View {
        VStack(spacing: 0) {
            Hairline()
            ForEach(store.sections(for: address) + held) { section in
                Button { open = section.app } label: {
                    HStack(spacing: 12) {
                        AppMark(app: section.app)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(section.app.name).font(.ui(.body)).foregroundStyle(Palette.text)
                            Text(section.app.does).font(.ui(.footnote)).foregroundStyle(Palette.muted)
                                .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                            if typeSize.isAccessibilitySize, let figure = section.figure {
                                self.figure(figure)
                            }
                        }
                        Spacer(minLength: 8)
                        // One figure when the site has one. While it reads, nothing: a
                        // spinner on every line is three things moving for no news.
                        if !typeSize.isAccessibilitySize, let figure = section.figure {
                            self.figure(figure).transition(.opacity)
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
            // The same plus as the strip's, where the next app's mark would be.
            Button { picking = true } label: {
                HStack(spacing: 12) {
                    AddMark()
                    Text("Add or remove apps").font(.ui(.body)).foregroundStyle(Palette.violet)
                    Spacer(minLength: 8)
                }
                .frame(minHeight: 60)
            }
            .buttonStyle(WalletRowButtonStyle())
            .accessibilityIdentifier("apps-edit")
            Hairline()
        }
        .animation(Motion.reduce ? nil : .easeOut(duration: 0.18), value: store.tiles)
    }

    private func figure(_ text: String) -> some View {
        Text(text)
            .font(.mono(.body))
            .monospacedDigit()
            .foregroundStyle(Palette.text)
            .lineLimit(1)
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
                Text("Add apps").frame(maxWidth: .infinity)
            }
            .buttonStyle(CutButtonStyle(.primary))
            .accessibilityIdentifier("apps-edit")
        }
    }
}

/// The outlined square with a plus: "add", wherever a mark would be. The strip draws the
/// same one at its own size.
struct AddMark: View {
    var size: CGFloat = 36

    var body: some View {
        Image(systemName: "plus")
            .font(.system(size: size * 0.4, weight: .medium))
            .foregroundStyle(Palette.muted)
            .frame(width: size, height: size)
            .overlay(Rectangle().strokeBorder(Palette.line, lineWidth: 1))
            .accessibilityHidden(true)
    }
}

// MARK: - One app

struct AppPage: View {
    let store: AppsStore
    let app: WalletApp
    let address: String
    var swap: (() -> Void)? = nil

    @Environment(AppRouter.self) private var router: AppRouter?
    /// The app's one read of the wallet. Optional: a harness that shows the page by itself has none.
    @Environment(WalletStore.self) private var wallet: WalletStore?
    @Environment(\.dynamicTypeSize) private var typeSize

    private var section: AppSection { store.section(app, for: address) }
    private var reading: Bool { store.isReading(app, for: address) }
    private var failed: Bool { store.failed.contains(app.id) && store.holds(address) }

    /// The cards that say something about the wallet: a figure, rows, or a failure.
    private var cards: [AppTile] {
        section.tiles.filter { $0.headline != nil || !$0.rows.isEmpty || ($0.failed && $0.message != nil) }
    }

    /// The wallet's own sentences first, then the app's starters. Shown once the read is
    /// over, so a row never changes under a thumb.
    private var asks: [AppAsk] {
        Moves.others(AppStarters.asks(for: app, live: section.asks, limit: AppTile.askLimit), beside: moves)
    }

    /// Squad ios-plan: the sentences the phone can sign itself, composed from what this
    /// wallet holds and has here (`Moves`). They lead. An app with no recipe has none, and
    /// its page is as it was.
    private var moves: [Move] {
        MovesStore.shared.moves(forApp: app.id, in: wallet?.view, address: address)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 14) {
                    AppMark(app: app, size: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.name)
                            .font(.display(26))
                            .foregroundStyle(Palette.text)
                            .accessibilityAddTraits(.isHeader)
                        Text(app.does).font(.ui(.subheadline)).foregroundStyle(Palette.muted)
                    }
                }
                .accessibilityElement(children: .combine)

                if let swap {
                    VStack(alignment: .leading, spacing: 8) {
                        Button(action: swap) { Text("Swap").frame(maxWidth: .infinity) }
                            .buttonStyle(CutButtonStyle(.primary))
                            .accessibilityIdentifier("app-swap")
                        Text("ETH, WETH, USDC, USDbC and DAI on Base. You sign in your own wallet.")
                            .font(.ui(.footnote)).foregroundStyle(Palette.muted)
                    }
                }
                if reading {
                    MosaicLoader(size: 36)
                        .frame(maxWidth: .infinity, minHeight: 120)
                        .accessibilityLabel("Reading \(app.name)")
                } else {
                    // With nothing held here the page is the app and what to ask it: no
                    // sentence says so. Only a read that failed, or an app with nothing to
                    // ask either, gets a line.
                    if failed, cards.isEmpty {
                        line(AppsStore.failedSentence)
                    } else if cards.isEmpty, asks.isEmpty, moves.isEmpty {
                        line(Self.nothing)
                    }
                    ForEach(cards) { tile in card(tile) }
                    if !asks.isEmpty || !moves.isEmpty { sentences }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .background(Palette.background)
        // The name is the screen's one display line, in the page. The bar keeps it for the
        // back button and VoiceOver, and does not say it a second time.
        .navigationTitle(app.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) }
        }
        // The page reads for itself: the list's own read stops when this page covers it.
        .refreshable {
            await store.load(address, fresh: true)
            await MovesStore.shared.load(address, fresh: true)
        }
        .task(id: address) {
            await store.load(address)
            await MovesStore.shared.load(address)
        }
    }

    static let nothing = "Nothing to show for this wallet."

    private func line(_ text: String) -> some View {
        Text(text)
            .fixedSize(horizontal: false, vertical: true)
            .font(.ui(.body))
            .foregroundStyle(Palette.muted)
            .accessibilityIdentifier("app-nothing")
    }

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
                // Only a card that failed says so in the site's words.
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
                                    Text(sub).font(.ui(.footnote)).foregroundStyle(Palette.muted)
                                        .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                                }
                                if typeSize.isAccessibilitySize, let value = row.value { figure(value) }
                            }
                            Spacer(minLength: 8)
                            if !typeSize.isAccessibilitySize, let value = row.value { figure(value) }
                        }
                        .frame(minHeight: 52)
                        .accessibilityElement(children: .combine)
                        Hairline()
                    }
                }
            }
        }
    }

    private func figure(_ text: String) -> some View {
        Text(text)
            .font(.mono(.body))
            .monospacedDigit()
            .foregroundStyle(Palette.text)
            .lineLimit(1)
    }

    /// What to ask this app. Each one puts its sentence in the prompt's field, and looks
    /// as a sentence does in the prompt and behind the bar (`SentenceButton`): nothing is
    /// opened and nothing runs.
    private var sentences: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Rows above end on a hairline of their own: one line between, not two.
            if cards.last?.rows.isEmpty ?? true { Hairline().padding(.bottom, 8) }
            ForEach(moves) { move in
                MoveSentence(move: move) { type(AppAsk(label: move.title, prompt: move.title)) }
            }
            ForEach(asks) { ask in
                SentenceButton(ask.label) { type(ask) }
                    .accessibilityHint("Types this into Ask")
                    .accessibilityIdentifier("app-ask")
            }
        }
    }

    /// Types the sentence into the prompt. The person reads it there and presses Go; the
    /// prompt runs what the phone can do behind its own review, and answers the rest. With
    /// no prompt to open (a harness with no router) nothing happens: a card's words never
    /// open a page by themselves, and never run.
    private func type(_ ask: AppAsk) {
        guard let router else { return }
        Haptics.tap()
        router.openAsk(ask.prompt)
    }
}

// MARK: - The picker

/// Every app, each with a switch. Opened from the Apps list and from the strip's plus
/// (in the prompt and behind the bar). A sheet of our own, with the prompt's head: its
/// name at the left, the way out at the right.
struct AppPicker: View {
    let store: AppsStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            SheetHead(title: "Apps", closeId: "apps-done") { dismiss() }
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(AppCatalog.all) { app in
                        Toggle(isOn: Binding(
                            get: { store.isOn(app) },
                            set: { _ in
                                Haptics.tap()
                                Task { await store.toggle(app) }
                            })) {
                            HStack(spacing: 12) {
                                AppMark(app: app)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(app.name).font(.ui(.body)).foregroundStyle(Palette.text)
                                    Text(app.does).font(.ui(.footnote)).foregroundStyle(Palette.muted)
                                        .lineLimit(2)
                                }
                            }
                        }
                        .tint(Palette.violet)
                        // The system's switch is drawn a hair wider than its frame.
                        .padding(.trailing, 2)
                        .frame(minHeight: 60)
                        .accessibilityIdentifier("apps-toggle-\(app.id)")
                        Hairline()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .background(Palette.background.ignoresSafeArea())
    }
}

// MARK: - Debug stand-ins (they talk to nothing)

#if DEBUG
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
    /// The app's one store (`AppsStore.shared`), which in a debug build is `made()`.
    @MainActor
    static func store() -> AppsStore { .shared }

    @MainActor
    static func made() -> AppsStore {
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
