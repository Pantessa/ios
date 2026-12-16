import SwiftUI

// Squad ios-act (2026-12-01): one holding's own page. The wallet is a place to act, so a
// holding leads to what can really be done with it, and to nothing else:
//   ETH or USDC on Base   → Send and Swap, the app's own sheets (review, then Face ID)
//   a market the app charts → See the chart
//   everything else        → pantessa.com, with a sentence typed in
// At rest: where it is, how much, what it is worth, and those buttons.

// MARK: - What a holding leads to (pure)

struct WalletHoldingPlan: Equatable {
    /// ETH or USDC on Base: the app can send it and swap it.
    let canMove: Bool
    /// "Swap to USDC" on ETH, "Swap to ETH" on USDC.
    let swapTitle: String?
    /// The market to chart, when the app charts one by this name.
    let chart: String?
    /// The sentence typed into pantessa.com for a holding the app cannot move.
    let siteSentence: String?

    static let siteTitle = "Move it on pantessa.com"
    static let chartTitle = "See the chart"

    /// `charted` says whether the app has a chart for a symbol (`MarketCatalog`).
    /// The row's symbol and chain were cleaned when the row was made (`WalletSymbol.clean`,
    /// `WalletSymbol.chain`), and a look-alike ETH or USDC never becomes a row at all, so a
    /// row named ETH or USDC on Base IS the token the app's sheets move.
    static func of(_ row: WalletHoldingRow, charted: (String) -> Bool) -> WalletHoldingPlan {
        let symbol = row.symbol.uppercased()
        let pinned = PinnedBase.token(symbol) != nil
        let canMove = pinned && row.chainId == PinnedBase.chainId
        // A chart only for a holding the site itself put a price on: a token anyone made
        // and named after a market gets no link to that market.
        let chart = row.valueUsd != nil && charted(symbol) ? symbol : nil
        return WalletHoldingPlan(
            canMove: canMove,
            swapTitle: canMove ? (symbol == "ETH" ? "Swap to USDC" : "Swap to ETH") : nil,
            chart: chart,
            siteSentence: canMove ? nil : sentence(symbol: row.symbol, chain: row.chain, pinned: pinned))
    }

    /// "Bridge my ETH from Ethereum to Base" for the two tokens the app moves once they are
    /// on Base; "Swap my AAPL on Robinhood Chain" for the rest. The person finishes or
    /// changes it on the site, which never sends by itself.
    static func sentence(symbol: String, chain: String, pinned: Bool) -> String {
        let known = chain != WalletSymbol.chain("")
        if pinned { return known ? "Bridge my \(symbol) from \(chain) to Base" : "Bridge my \(symbol) to Base" }
        return known ? "Swap my \(symbol) on \(chain)" : "Swap my \(symbol)"
    }
}

// MARK: - The page

struct WalletHoldingScreen: View {
    let row: WalletHoldingRow
    /// "Send", or "Log in to send" while the wallet is signed out on this iPhone.
    let sendTitle: String
    /// False while the wallet cannot sign here (a second step is set, or it does not match).
    let canAct: Bool
    /// Why not, in the tab's own words.
    var note: String?
    let send: () -> Void
    let swap: () -> Void
    let chart: (String) -> Void
    /// Squad ios-plan: what the phone can do with this holding through an app, each a whole
    /// sentence (`Moves`). Pressing one types it into the prompt; nothing runs from here.
    var moves: [Move] = []

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Optional: a harness that shows the page by itself has no router.
    @Environment(AppRouter.self) private var router: AppRouter?

    /// Only where the wallet can act at all: a row is never an offer the phone cannot keep.
    private var shownMoves: [Move] { canAct ? moves : [] }

    private var plan: WalletHoldingPlan {
        .of(row) { MarketCatalog.bundled.market($0) != nil }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        ChainLogo(chainId: row.chainId, size: 16)
                        Text(row.chain).font(.ui(.subheadline)).foregroundStyle(Palette.muted)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("holding-chain")
                    Text(row.amount)
                        .font(.mono(.largeTitle))
                        .monospacedDigit()
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .accessibilityLabel("\(row.amount) \(row.symbol)")
                        .accessibilityIdentifier("holding-amount")
                    if let value = row.valueUsd {
                        Text(WalletBalanceText.usd(value))
                            .font(.mono(.body))
                            .monospacedDigit()
                            .foregroundStyle(Palette.muted)
                            .accessibilityIdentifier("holding-value")
                    }
                }

                actions

                if !shownMoves.isEmpty || plan.chart != nil {
                    VStack(spacing: 0) {
                        Hairline()
                        ForEach(shownMoves) { move in
                            MoveRow(move: move) { type(move) }
                            Hairline()
                        }
                        if let symbol = plan.chart {
                            Button { chart(symbol) } label: {
                                HStack {
                                    Text(WalletHoldingPlan.chartTitle).font(.ui(.body)).foregroundStyle(Palette.text)
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Palette.muted)
                                        .accessibilityHidden(true)
                                }
                                .frame(minHeight: 48)
                            }
                            .buttonStyle(WalletRowButtonStyle())
                            .accessibilityIdentifier("holding-chart")
                            Hairline()
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .background(Palette.background)
        .navigationTitle(row.symbol)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                AskButton(context: .holding(symbol: row.symbol, chainId: row.chainId))
            }
        }
    }

    /// The sentence is typed into the prompt and waits there: the person sees the amount,
    /// can change it, and presses Go. The same way an app's sentences reach the prompt.
    private func type(_ move: Move) {
        guard let router else { return }
        Haptics.tap()
        router.openAsk(move.title, context: .holding(symbol: row.symbol, chainId: row.chainId))
    }

    @ViewBuilder private var actions: some View {
        if plan.canMove {
            // Side by side; one under the other at the largest text sizes, so neither is cut.
            let row = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
            row {
                Button(action: send) { Text(sendTitle).frame(maxWidth: .infinity) }
                    .buttonStyle(CutButtonStyle(.primary))
                    .accessibilityIdentifier("holding-send")
                if let title = plan.swapTitle {
                    Button(action: swap) { Text(title).frame(maxWidth: .infinity) }
                        .buttonStyle(CutButtonStyle(.secondary))
                        .accessibilityIdentifier("holding-swap")
                }
            }
            .disabled(!canAct)
            if let note {
                Text(note)
                    .font(.ui(.footnote))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("holding-note")
            }
        } else if let sentence = plan.siteSentence {
            // Our own address with our own words in it: never a link the site sent.
            Link(destination: Site.ask(sentence)) {
                Label(WalletHoldingPlan.siteTitle, systemImage: "arrow.up.right").frame(maxWidth: .infinity)
            }
            .buttonStyle(CutButtonStyle(.primary))
            .accessibilityIdentifier("holding-site")
        }
    }
}
