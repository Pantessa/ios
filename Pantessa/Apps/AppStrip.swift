import SwiftUI

// Squad ios-seamless. The apps a person has on, as one row of marks, for the prompt and
// the bar. Lane `apps` owns this file; lanes `ask` and `one-bar` PLACE the strip and read
// the starters, and must not edit it. The initialiser and `AppStarters.asks(for:)` are the
// contract: parameters are only ever ADDED, with defaults.
//
// At rest it is the marks and nothing else: no title, no names. The picked app is the one
// thing that says its name.
//   unpicked   the mark on its flat square (`AppMark`)
//   picked     the kit's picked state (violet 16% fill, violet hairline, cut corners), the
//              mark and the app's name beside it
//   add        an outlined square with a plus, last in the row; with no app on it is the
//              only thing in the row and says "Add apps"
// The row scrolls sideways when it is longer than the screen and is not clipped at its own
// edges, so in a padded column it runs to the edge of the screen instead of stopping short.
// Give it the full width of its screen. The strip gives the tap's haptic; the host does not.

struct AppStrip: View {
    /// The apps to show, in order (`AppPicks.read()` or `AppsStore.on`).
    let apps: [WalletApp]
    /// The app whose sentences are showing, if any: drawn as picked.
    var picked: WalletApp?
    /// A mark was pressed. Pressing the picked one calls this again: the host decides
    /// whether that unpicks it.
    var onPick: (WalletApp) -> Void
    /// The trailing "add" control was pressed (open `AppPicker`). Nil hides it.
    var onEdit: (() -> Void)?

    @ScaledMetric(relativeTo: .body) private var scaled: CGFloat = AppStrip.mark
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// A mark's side at the default text size. It grows with the text, to `largest`.
    static let mark: CGFloat = 36
    static let largest: CGFloat = 52
    /// Between two marks. Half of it on each side belongs to the mark's own target.
    static let gap: CGFloat = 8
    static let addId = "app-strip-edit"

    private var side: CGFloat { min(max(scaled, Self.mark), Self.largest) }
    /// Every control is at least 44 points tall; the gap makes it 44 wide.
    private var height: CGFloat { max(44, side) }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(apps) { app in
                        cell(app).id(app.id)
                    }
                    if let onEdit { add(onEdit).id(Self.addId) }
                }
                // The first mark still starts on the column's edge.
                .padding(.horizontal, -Self.gap / 2)
                .frame(minHeight: height)
                .animation(reduceMotion ? nil : Motion.lock, value: picked)
            }
            .scrollClipDisabled()
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .onAppear {
                // A strip that comes back with an app already picked shows that app.
                if let picked { proxy.scrollTo(picked.id) }
            }
            .onChange(of: picked) { _, now in
                // The picked app's name must be on screen, wherever in the row it was.
                guard let now else { return }
                if reduceMotion {
                    proxy.scrollTo(now.id)
                } else {
                    withAnimation(Motion.lock) { proxy.scrollTo(now.id) }
                }
            }
        }
        // The name never grows past the row: a strip is one line at every text size.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Apps")
        .accessibilityIdentifier("app-strip")
    }

    private func cell(_ app: WalletApp) -> some View {
        let isPicked = picked == app
        return Button {
            Haptics.tap()
            onPick(app)
        } label: {
            HStack(spacing: 0) {
                AppMark(app: app, size: side, plate: !isPicked)
                if isPicked {
                    Text(app.name)
                        .font(.ui(.subheadline, weight: .semibold))
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.trailing, 12)
                        .transition(.opacity)
                }
            }
            .background {
                if isPicked {
                    CutCorner(cut: 7)
                        .fill(Palette.violet.opacity(0.16))
                        .overlay(CutCorner(cut: 7).strokeBorder(Palette.violet, lineWidth: 1))
                }
            }
            // Half the gap on each side is the mark's own: a 44 point target, honestly.
            .padding(.horizontal, Self.gap / 2)
            .frame(minHeight: height)
            .contentShape(Rectangle())
        }
        .buttonStyle(AppStripPress())
        .accessibilityLabel(app.name)
        .accessibilityHint(isPicked ? "" : "Shows what you can ask it")
        .accessibilityAddTraits(isPicked ? .isSelected : [])
        .accessibilityIdentifier("app-strip-\(app.id)")
    }

    private func add(_ action: @escaping () -> Void) -> some View {
        let alone = apps.isEmpty
        return Button {
            Haptics.tap()
            action()
        } label: {
            Group {
                if alone {
                    HStack(spacing: 8) {
                        Image(systemName: "plus").font(.system(size: side * 0.4, weight: .medium))
                        Text("Add apps").font(.ui(.subheadline, weight: .semibold)).lineLimit(1).fixedSize()
                    }
                    .foregroundStyle(Palette.violet)
                    .padding(.horizontal, 12)
                    .frame(minHeight: side)
                    .overlay(Rectangle().strokeBorder(Palette.line, lineWidth: 1))
                } else {
                    AddMark(size: side)
                }
            }
            // Half the gap on each side is the mark's own: a 44 point target, honestly.
            .padding(.horizontal, Self.gap / 2)
            .frame(minHeight: height)
            .contentShape(Rectangle())
        }
        .buttonStyle(AppStripPress())
        .accessibilityLabel(alone ? "Add apps" : "Add or remove apps")
        .accessibilityIdentifier(Self.addId)
    }
}

/// A mark under a thumb: it dims at once and comes back. Nothing moves.
private struct AppStripPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.5 : 1)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

/// Sentences an app offers before anything is known about the wallet: the site's own
/// starters (`lib/splash/sources.ts SOURCE_PREVIEWS`, read 2026-12-08), kept on the phone
/// so the prompt and the bar have them at once, with no network.
///
/// Every sentence here passes `AppAskRule` like one the site sent (no recurring buy, no
/// send, no address or name), and `AppStartersTests` pins that none is lost to it. A
/// sentence is typed into the prompt, never run from here.
///
/// Where the phone's words differ from the site's:
///   - Uniswap leads with the one sentence the phone runs itself (an ETH and USDC swap on
///     Base, behind its review and Face ID). The site's two follow.
///   - NEAR Intents has no starters in `SOURCE_PREVIEWS`; the site falls back to the
///     server's own example asks (`scripts/seed-near-intents-free.ts`), and so does this.
///   - A label is the site's unless the row would be the sentence anyway (`AppAskRule.label`).
enum AppStarters {
    /// The most sentences a prompt shows for one app.
    static let limit = 4

    /// Squad ios-plan: when the phone can sign something through this app itself, that
    /// sentence leads, composed from what the wallet holds ("Lend 120 USDC on Morpho"), and
    /// the starter it replaces is left out (`Moves.others`). An app with no recipe, a wallet
    /// with nothing to move and a caller off the main thread get the starters as written.
    static func asks(for app: WalletApp) -> [AppAsk] {
        let starters = table[app.id] ?? []
        guard Thread.isMainThread else { return starters }
        let moves = MainActor.assumeIsolated { MovesStore.shared.moves(leading: app.id) }
        guard !moves.isEmpty else { return starters }
        return moves.map { AppAsk(label: $0.title, prompt: $0.title) } + Moves.others(starters, beside: moves)
    }

    /// The starters alone, as written and ruled.
    static func starters(for app: WalletApp) -> [AppAsk] { table[app.id] ?? [] }

    /// What the prompt shows for an app: the sentences the site wrote for THIS wallet
    /// (`AppSection.asks`, from `AppsStore`) when there are any, then the starters, without
    /// repeats, at most `limit` (an app's own page has room for more than a prompt).
    static func asks(for app: WalletApp, live: [AppAsk], limit: Int = AppStarters.limit) -> [AppAsk] {
        var seen = Set<String>()
        var labels = Set<String>()
        return (live + starters(for: app))
            .filter { seen.insert($0.prompt.lowercased()).inserted && labels.insert($0.label.lowercased()).inserted }
            .prefix(limit)
            .map { $0 }
    }

    /// As written, before the rule. Internal so the tests can see what the rule was given.
    static let written: [String: [(label: String, prompt: String)]] = [
        "uniswap": [
            ("Swap 0.01 ETH for USDC", "Swap 0.01 ETH for USDC on Base"),
            ("Price of ETH", "What is the current price of ETH in USDC on Uniswap?"),
            ("Quote a swap", "Quote swapping 100 USDC to ETH on Base"),
        ],
        "cow": [
            ("Quote a swap", "Quote swapping 100 USDC to WETH on CoW"),
            ("Why CoW?", "What makes CoW Protocol swaps different from a regular DEX swap?"),
        ],
        "aave": [
            ("Supply 10 USDC", "Supply 10 USDC to Aave on Ethereum"),
            ("Best supply APYs", "What are the best supply APYs on Aave right now?"),
        ],
        "morpho": [
            ("Lend 100 USDC", "Lend 100 USDC on Morpho"),
            ("Best lending rates", "What are the best supply APYs on Morpho right now?"),
        ],
        "lido": [
            ("Help me stake on Lido", "Help me stake on Lido"),
            ("Current APR", "What is the current Lido staking APR?"),
        ],
        "hyperliquid": [
            ("Deposit 10 USDC", "Deposit 10 USDC to Hyperliquid"),
            ("Top markets", "What are the top Hyperliquid markets by volume today?"),
        ],
        "robinhood": [
            ("Buy $10 of AAPL", "Buy $10 of AAPL on Robinhood Chain"),
            ("What can I trade here?", "What tokenized stocks can I trade on Robinhood Chain?"),
        ],
        "near": [
            ("Swap USDC from Base to Arbitrum", "Swap 1 USDC from Base to Arbitrum"),
            ("Move USDC from Base to Solana", "Move my USDC from Base to Solana"),
            ("How cross-chain swaps work", "How do cross-chain swaps work?"),
        ],
        "opensea": [
            ("Trending collections", "What NFT collections are trending on OpenSea right now?"),
            ("Check a floor price", "What is the floor price of Pudgy Penguins on OpenSea?"),
            ("Cheapest Pudgy", "Show me the cheapest live Pudgy Penguins listings on OpenSea"),
        ],
        "snapshot": [
            ("Find popular DAOs", "What are the most active DAOs on Snapshot right now?"),
            ("What\u{2019}s hot in governance?", "Show me interesting governance proposals closing soon on Snapshot"),
        ],
    ]

    private static let table: [String: [AppAsk]] = written.mapValues { rows in
        AppAskRule.asks(rows.map { AppAskRule.RawAsk(label: $0.label, prompt: $0.prompt) })
    }
}
