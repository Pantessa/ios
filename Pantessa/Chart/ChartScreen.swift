import SwiftUI

/// The chart screen, assembled (lane screen, squad ios-chart round 2). Top to bottom: the
/// market in two lines (which become the held candle's readout), the read, the studies'
/// legend, THE CHART, then everything a thumb reaches: timeframes, study chips, whose calls
/// are pinned, and the one space a card can own. Stats, the trade button and the Called it
/// list follow. `ChartComposer` holds the pieces and decides who owns that space.
struct ChartScreen: View {
    let market: Market

    @Environment(MarketsStore.self) private var markets
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("chart.timeframe") private var savedTimeframe = Timeframe.d1.rawValue
    @AppStorage("chartCalls.pinsHidden") private var pinsHidden = false

    @State private var store: ChartStore?
    @State private var composer: ChartComposer
    @State private var expanded = false
    /// The market's open chat (Pantessa/Chat): behind one icon in the bar, never on the screen at rest.
    @State private var chatOpen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The timeframe row's own height, measured (it follows the person's text size). At rest
    /// the screen is the price line, the chart and this row; the chart takes the rest.
    @State private var timeframeRowHeight: CGFloat = 55
    // BEGIN lane chart (squad ios-act): what the wallet holds of this market. Debug only.
    #if DEBUG
    @Environment(AppRouter.self) private var router: AppRouter?
    @Environment(WalletStore.self) private var walletStore: WalletStore?
    @Environment(AppWallet.self) private var appWallet: AppWallet?
    @Environment(Account.self) private var account: Account?
    #endif
    // END lane chart
    // BEGIN lane trade
    @State private var tradeOpen = false
    #if DEBUG
    @State private var tradeModel: TradeModel?
    #endif
    // END lane trade

    init(market: Market) {
        self.market = market
        _composer = State(initialValue: ChartComposer(symbol: market.symbol))
    }

    private var isStock: Bool { markets.catalog.kind(of: market.symbol) == .equities }

    /// The site's candle route has no one-minute bars for stocks.
    private var timeframes: [Timeframe] {
        isStock ? Timeframe.allCases.filter { $0 != .m1 } : Timeframe.allCases
    }

    private var timeframe: Timeframe {
        let saved = Timeframe(rawValue: savedTimeframe) ?? .d1
        return timeframes.contains(saved) ? saved : .m15
    }

    private var timeframeBinding: Binding<Timeframe> {
        Binding(get: { timeframe }, set: { savedTimeframe = $0.rawValue })
    }

    /// The catalog's name, or one remembered for a market found by live search.
    private var name: String {
        let known = markets.market(for: market.symbol).name
        return known == market.symbol ? market.name : known
    }

    private var quote: Quote? {
        store?.quote ?? markets.quotes[market.symbol]
    }

    private var candles: [Candle] { store?.candles ?? [] }

    @ScaledMetric(relativeTo: .title2) private var headerHeight: CGFloat = 38

    private var held: Int? {
        guard let i = composer.crosshair?.index, candles.indices.contains(i) else { return nil }
        return i
    }

    private struct RunKey: Equatable {
        let timeframe: Timeframe
        let active: Bool
    }

    /// The chart takes what the screen has left after the price line above it and the
    /// timeframe row under it (and the stack's two gaps), so that row ends exactly where the
    /// screen's safe area does, on every phone. Never under 300 points (a small phone at a
    /// large text size); never over 760 (an iPad).
    private func chartHeight(_ available: CGFloat) -> CGFloat {
        min(max(available - headerHeight - 2 * Self.gap - timeframeRowHeight, 300), 760)
    }

    /// Between the screen's blocks.
    private static let gap: CGFloat = 8

    var body: some View {
        GeometryReader { geo in
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: Self.gap) {
                CrossingBanner(model: composer.levels)
                    .padding(.horizontal, 16)
                ChartHeader(symbol: market.symbol, name: name, quote: quote,
                            held: held.map { candles[$0] },
                            previous: held.flatMap { $0 > 0 ? candles[$0 - 1] : nil },
                            timeframe: timeframe)
                    .frame(height: headerHeight)
                    .padding(.horizontal, 16)
                chart
                    .frame(height: chartHeight(geo.size.height))
                    .id("chart")
                ChartDock(composer: composer, candles: candles, timeframe: timeframe, quote: quote, isStock: isStock)
                    .padding(.horizontal, 12)
                    .id("dock")
                controls(restGap: geo.safeAreaInsets.bottom)
                    .id("controls")
                below
                    .padding(.horizontal, 16)
            }
            .padding(.bottom, 24)
            .animation(Motion.lock, value: composer.dock)
            .animation(Motion.lock, value: composer.levels.banner)
        }
        .debugScrollBottom()
        // A card that opens under the chart comes into view; the chart keeps its height.
        .onChange(of: composer.dock) { _, dock in
            guard dock != .none, !expanded else { return }
            Task {
                try? await Task.sleep(for: .milliseconds(80))
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {   // lane finish: none under Reduce Motion
                    // A call's card is tall: the chart goes to the top so the call and what the
                    // price did next stay in view above it. The short cards only need to show.
                    if dock == .call || dock == .stack { proxy.scrollTo("chart", anchor: .top) } else { proxy.scrollTo("dock") }
                }
            }
        }
        #if DEBUG
        // `-chartScroll bottom` shows the hand-off, for screenshots.
        .task(id: store?.candles.count) {
            // `-chartScroll controls` (lane chart, squad ios-act) stops one short scroll down: the study chips.
            guard let to = UserDefaults.standard.string(forKey: "chartScroll"), to == "bottom" || to == "controls",
                  store?.candles.isEmpty == false else { return }
            try? await Task.sleep(for: .milliseconds(600))
            proxy.scrollTo(to == "bottom" ? "chart-bottom" : "controls", anchor: .bottom)
        }
        #endif
        }
        }
        // BEGIN lane trade: the sheet hangs on the screen, not the (lazy) button row. Debug only.
        #if DEBUG
        .sheet(isPresented: $tradeOpen, onDismiss: { tradeModel = nil }) { tradeSheet }
        .task {
            guard Features.wallet, DebugLaunch.tradeDemo != nil, TradeSupport.supports(market.symbol) else { return }
            try? await Task.sleep(for: .milliseconds(900))
            tradeOpen = true
        }
        #endif
        // END lane trade
        .sheet(isPresented: $chatOpen) { ChatSheet(symbol: market.symbol) }
        .fullScreenCover(isPresented: $expanded) {
            if let store {
                ChartFullScreen(composer: composer, store: store, quote: quote, timeframes: timeframes,
                                timeframe: timeframeBinding, pinsHidden: pinsHidden, isStock: isStock)
            }
        }
        .background(Palette.background)
        .navigationTitle(market.symbol)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            // One identity line: the symbol and its name are the bar's title.
            ToolbarItem(placement: .principal) {
                // Lane chart (squad ios-act): on a bar too narrow for both, the name goes whole
                // and the symbol stays, rather than "Ethere…".
                ViewThatFits(in: .horizontal) {
                    titleLine(named: true)
                    titleLine(named: false)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { expanded = true } label: {
                    Label("Full-screen chart", systemImage: "arrow.up.left.and.arrow.down.right")
                }
                .disabled(candles.isEmpty)
                .accessibilityIdentifier("chart.expand")
                Button { chatOpen = true } label: {
                    Label("Chat about \(market.symbol)", systemImage: "bubble.left")
                }
                .accessibilityIdentifier("chart.chat")
                // Lane chart (squad ios-act): with the switch on, Ask takes Share's place in the
                // bar and Share waits at the foot of the page. Since Chat (PR 8) the bar holds
                // four icons either way, which shortens a long market name.
                if !askInBar {
                    ShareLink(item: Site.chart(market.symbol)) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                }
                Button {
                    markets.toggleWatch(market.symbol)
                } label: {
                    let watched = markets.isWatched(market.symbol)
                    Label(watched ? "Stop watching" : "Watch", systemImage: watched ? "star.fill" : "star")
                }
                // Ask, where Markets and Wallet have it (the bar's far end), opened knowing the
                // market on screen. Switch on only; it types words, it never runs them.
                #if DEBUG
                if askInBar {
                    AskButton(context: .market(symbol: market.symbol, price: quote?.last), compact: true)
                }
                #endif
            }
        }
        .refreshable { await store?.reload(timeframe: timeframe) }
        .task(id: RunKey(timeframe: timeframe, active: scenePhase == .active)) {
            guard scenePhase == .active else { return }
            let store = self.store ?? ChartStore(symbol: market.symbol, quote: markets.quotes[market.symbol],
                                                 live: LiveFeed.forCharts)
            self.store = store
            await store.run(timeframe: timeframe)
        }
        .task {
            #if DEBUG
            await composer.calls.open(prefer: DebugLaunch.chartCalls)
            if let handle = DebugLaunch.chartCalls, !composer.calls.chosen.contains(handle) { await composer.calls.choose(handle) }
            #else
            await composer.calls.open()
            #endif
        }
        .onChange(of: timeframe) { composer.timeframeChanged() }
        .onChange(of: composer.calls.selection) {
            composer.sync()
            composer.reveal(composer.calls.selectedPlaced(candles: candles, timeframe: timeframe), candleCount: candles.count)
        }
        .onChange(of: composer.levels.press) { composer.sync() }
        .onChange(of: composer.levels.measure) { composer.sync() }
        .onChange(of: quote?.last) { _, last in if let last { composer.levels.live(last) } }
        // A market found by live search arrives named by its symbol (the quotes
        // route has no name); the candle route's label names it from now on.
        .onChange(of: store?.label) { _, label in
            guard let label, label != market.symbol, name == market.symbol else { return }
            markets.remember(Market(symbol: market.symbol, name: label))
        }
        #if DEBUG
        .task(id: debugKey) { await applyDebugLaunch() }
        // Lane chart (squad ios-act): the app's one read of the wallet, asked for here too, so
        // the chart knows what is held without a visit to the Wallet tab first. The store
        // rests 30 seconds between reads, so this never doubles one. It reads; nothing signs.
        .task(id: walletAddress) {
            guard Features.wallet, let walletStore, let walletAddress else { return }
            await walletStore.load(walletAddress)
        }
        // When the trade sheet closes, read again at once (lane wallet's request): a swap just
        // made should not leave "You hold" half a minute behind. This only watches the sheet's
        // flag; the trade block itself is untouched.
        .onChange(of: tradeOpen) { _, open in
            guard !open, Features.wallet, let walletStore, let walletAddress else { return }
            Task { await walletStore.load(walletAddress, fresh: true) }
        }
        // `-chartChat YES`: the chat sheet opens by itself, for screenshots.
        .task {
            guard DebugLaunch.chartChat else { return }
            try? await Task.sleep(for: .milliseconds(900))
            chatOpen = true
        }
        #endif
    }

    // MARK: Pieces

    private func titleLine(named: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(market.symbol)
                .font(.mono(.subheadline, weight: .semibold))
                .foregroundStyle(Palette.text)
            if named, name != market.symbol {
                Text(name)
                    .font(.ui(.subheadline))
                    .foregroundStyle(Palette.muted)
            }
        }
        .lineLimit(1)
    }

    /// The studies' values for the held candle (or the latest), one quiet line over the chart.
    private var legend: some View {
        // Volume and RSI print their own value in their pane; the line keeps to the price studies.
        StudyLegend(items: composer.studies.legend(candles: candles, index: held, timeframe: timeframe, unit: market.symbol)
            .filter { $0.id != .vol && $0.id != .rsi })
            .padding(.horizontal, 5)
            .padding(.vertical, 3)
            .background(Palette.background.opacity(0.82))
            .padding(.leading, 6)
            .padding(.top, 5)
            .padding(.trailing, 64)
            .allowsHitTesting(false)
            .animation(Motion.lock, value: composer.studies.on)
    }

    @ViewBuilder
    private var chart: some View {
        let phase = store?.phase ?? .loading
        ZStack {
            if let store, !store.candles.isEmpty {
                if expanded {
                    Color.clear
                } else {
                    ChartStage(composer: composer, store: store, timeframe: timeframe, quote: quote, pinsHidden: pinsHidden)
                        .id(timeframe)
                        // The studies' legend, where a chart's legend lives: the plot's top-left corner.
                        .overlay(alignment: .topLeading) { legend }
                }
            } else {
                switch phase {
                case .failed(let message):
                    ChartMessage(icon: "wifi.slash", title: "Chart did not load", detail: message)
                case .empty:
                    ChartMessage(
                        icon: "chart.xyaxis.line",
                        title: "No candles right now",
                        detail: "The feed for \(market.symbol) is not answering. Pull down to try again."
                    )
                default:
                    MosaicLoader()
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.leading, 4)
    }

    /// Everything the thumb changes, directly under the chart: the timeframe, the studies,
    /// and whose calls are pinned. Rows, never a toolbar or a menu.
    ///
    /// Lane chart (squad ios-act): at rest only the timeframes show. The chart is sized so
    /// that row ends at the safe area's edge, and `restGap` (the home indicator's strip)
    /// keeps the study chips from peeking into it, cut off. They are one short scroll away,
    /// whole, on every phone.
    private func controls(restGap: CGFloat) -> some View {
        // Lane polish: one panel, not three toolbars. The timeframes, then two chip rows that
        // share a left column (a glyph names each row), one chip shape and one picked state.
        VStack(alignment: .leading, spacing: 0) {
            SectionSwitch(title: "Timeframe", options: timeframes, selection: timeframeBinding, uppercase: false) { $0.label }
                .padding(.horizontal, 16)
                .padding(.bottom, 4)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { timeframeRowHeight = $0 }
            Color.clear.frame(height: restGap)
            // The studies scroll sideways; the price scale's chip stays put at the row's end.
            HStack(spacing: 0) {
                StudyChips(studies: composer.studies, timeframe: timeframe)
                Rectangle().fill(Palette.hairline).frame(width: 1, height: 32)
                ChartScaleToggle(setting: composer.scale)
                    .padding(.leading, 8)
                    .padding(.trailing, 16)
            }
            CallsFilterRow(store: composer.calls, pinsHidden: $pinsHidden)
        }
    }

    /// Under the fold: notes on the calls, the kept levels, the day's numbers, the trade.
    @ViewBuilder
    private var below: some View {
        VStack(alignment: .leading, spacing: 20) {
            if !candles.isEmpty, !pinsHidden,
               let note = composer.calls.note(candles: candles, timeframe: timeframe, visible: composer.viewport?.visibleIndices) {
                CallsNoteView(note: note)
            }
            if !composer.levels.levels.isEmpty {
                LevelsList(model: composer.levels, last: quote?.last)
            }
            if let quote { stats(quote) }
            actions
            // Lane chart (squad ios-act): Share, when Ask has its place in the bar. Debug only.
            #if DEBUG
            if askInBar {
                ShareLink(item: Site.chart(market.symbol)) {
                    Label("Share this chart", systemImage: "square.and.arrow.up")
                        .font(.ui(.subheadline, weight: .medium))
                        .foregroundStyle(Palette.violet)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("chart.share")
            }
            #endif
            Text("Prices can lag the market. Nothing here is investment advice.")
                .font(.ui(.footnote))
                .foregroundStyle(Palette.muted)
                .id("chart-bottom")
        }
    }

    @ViewBuilder
    private func stats(_ quote: Quote) -> some View {
        let rows: [(String, String)] = [
            quote.dayHigh.map { ("Day high", Format.price($0, symbol: market.symbol)) },
            quote.dayLow.map { ("Day low", Format.price($0, symbol: market.symbol)) },
            quote.prevClose.map { ("Previous close", Format.price($0, symbol: market.symbol)) },
            quote.feed.isEmpty ? nil : ("Price feed", quote.feed.capitalized),
            ("Updated", Format.clock(quote.asOfDate)),
        ].compactMap { $0 }

        VStack(spacing: 0) {
            // Lane chart (squad ios-act): what is yours, first among the numbers. Debug only.
            #if DEBUG
            if let holding {
                ChartHoldingRow(holding: holding) { open(holding) }
                Rectangle().fill(Palette.hairline).frame(height: 1)
            }
            #endif
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                HStack {
                    Text(row.0).font(.ui(.subheadline)).foregroundStyle(Palette.muted)
                    Spacer()
                    Text(row.1).font(.mono(.subheadline)).monospacedDigit().foregroundStyle(Palette.text)
                }
                .padding(.vertical, 10)
                if index < rows.count - 1 {
                    Rectangle().fill(Palette.hairline).frame(height: 1)
                }
            }
        }
    }

    /// True while the wallet switch is on: Ask takes Share's place in the bar. Always false in Release.
    private var askInBar: Bool {
        #if DEBUG
        return Features.wallet
        #else
        return false
        #endif
    }

    // MARK: What is yours (lane chart, squad ios-act). Debug only, switch on only.

    #if DEBUG
    /// The wallet on this iPhone, or (signed out of it) the account's own address, as the Wallet tab reads it.
    private var walletAddress: String? {
        guard Features.wallet else { return nil }
        return appWallet?.address ?? account?.address
    }

    /// What the wallet holds of this market, or nil (the row is then absent, not empty).
    private var holding: ChartHolding? {
        guard Features.wallet, let walletStore else { return nil }
        return ChartHolding.of(walletStore.holdings(of: market.symbol), symbol: market.symbol, price: quote?.last)
    }

    /// To the wallet: the holding's own page, or the tab when it is held on several chains.
    private func open(_ holding: ChartHolding) {
        Haptics.tap()
        if let id = holding.holdingId { router?.openWallet(.holding(id: id)) } else { router?.openWallet() }
    }
    #endif

    // MARK: Debug launch arguments, on the real screen

    #if DEBUG
    private var debugKey: Int { candles.isEmpty ? 0 : (timeframe.hashValue | 1) }

    /// `-levels`, `-pricePress`, `-levelsMove`, `-measure`, `-crossPrice`, `-chartCalls`,
    /// `-chartCall`: the same arguments the lanes' harnesses take, applied here once candles
    /// are in. (`-studies`, `-chartCrosshair`, `-chartZoom`, `-chartScrollTo` are read by the
    /// studies set and the engine themselves.)
    private func applyDebugLaunch() async {
        guard !candles.isEmpty else { return }
        let levels = composer.levels
        // Lane chart (squad ios-act): `-levels none` now means none. It used to leave whatever an
        // earlier launch had kept, so a test or a screenshot depended on the simulator's past.
        if UserDefaults.standard.string(forKey: "levels") == "none", !levels.levels.isEmpty {
            levels.store.removeAll(for: levels.symbol)
        }
        if !DebugLaunch.levels.isEmpty, levels.levels.map(\.price).sorted() != DebugLaunch.levels.sorted() {
            levels.store.removeAll(for: levels.symbol)
            for p in DebugLaunch.levels { levels.store.add(p, for: levels.symbol, at: Date().addingTimeInterval(-86_400 * 2)) }
        }
        // Let the engine fit and the pins land first.
        try? await Task.sleep(for: .milliseconds(900))
        guard !Task.isCancelled else { return }
        if let want = DebugLaunch.chartCall, composer.calls.selection == nil {
            for _ in 0..<20 where composer.calls.placed(candles: candles, timeframe: timeframe).isEmpty {
                try? await Task.sleep(for: .milliseconds(300))
            }
            let placed = composer.calls.placed(candles: candles, timeframe: timeframe)
            switch want {
            case "hit", "miss":
                let verdict: CallVerdict = want == "hit" ? .right : .wrong
                if let p = placed.last(where: { $0.call.verdict == verdict }) {
                    composer.calls.selection = .call(handle: p.handle, postId: p.call.postId)
                }
            case "stack":
                let width = composer.slotWidth(candleCount: candles.count, fallbackWidth: 390)
                if let s = CallPlacement.cluster(placed, slotWidth: width).last(where: \.isStack) { composer.calls.tap(s.mark) }
            default:
                if let p = placed.first(where: { $0.call.postId == want }) {
                    composer.calls.selection = .call(handle: p.handle, postId: p.call.postId)
                }
            }
        }
        if let p = DebugLaunch.pricePress {
            composer.pressPrice(p, index: max(candles.count - 8, 0), candles: candles, last: quote?.last)
            if DebugLaunch.levelsMove { levels.startMoving() }
        }
        if let (a, b) = DebugLaunch.measure {
            levels.measure = .init(from: a, to: b)
        }
        composer.sync()
        if UserDefaults.standard.bool(forKey: "chartExpand") { expanded = true }
        if let keep = DebugLaunch.levelsKeepAt {   // lane finish
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { _ = levels.store.add(keep, for: levels.symbol) }
        }
        if let cross = DebugLaunch.crossPrice {
            try? await Task.sleep(for: .seconds(1.2))
            levels.live(cross)
        }
    }
    #endif

    // BEGIN lane trade: the sheet's model, live or (DEBUG) the demo.
    #if DEBUG
    @ViewBuilder private var tradeSheet: some View {
        if let tradeModel {
            TradeSheet(model: tradeModel).task { await tradeModel.keepPriceFresh() }
        } else {
            ProgressView().task {
                #if DEBUG
                if let state = DebugLaunch.tradeDemo {
                    tradeModel = await TradeDemo.model(state)
                    return
                }
                #endif
                tradeModel = TradeModel(symbol: market.symbol, price: quote?.last)
            }
        }
    }
    #endif
    // END lane trade

    /// The hand-off to pantessa.com (lane parity), unchanged; lane trade only moved it here.
    private var handOff: some View {
            VStack(alignment: .leading, spacing: 8) {
                Link(destination: Site.chart(market.symbol)) {
                    Label("Trade \(market.symbol) on pantessa.com", systemImage: "safari")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(CutButtonStyle(.primary))
                .accessibilityHint("Opens pantessa.com in Safari")
                Text("Trades are built on the site and signed in your own wallet.")
                    .font(.ui(.footnote))
                    .foregroundStyle(Palette.muted)
            }
    }

    /// The trade hand-off (lane parity): the site builds the trade and the
    /// person's own wallet signs it, in the system browser (`Link` opens
    /// Safari; an in-app web view would have no wallet). The app builds and
    /// signs nothing.
    private var actions: some View {
        VStack(alignment: .leading, spacing: 20) {
            // BEGIN lane trade (squad app-transact): the in-app sheet, only with the wallet
            // switch on and only for markets the pinned allow-list covers. Otherwise, and
            // always in Release (`Features.wallet` is the constant false), the hand-off below.
            #if DEBUG
            if Features.wallet, TradeSupport.supports(market.symbol) {
                VStack(alignment: .leading, spacing: 8) {
                    Button { tradeOpen = true } label: {
                        Label("Trade \(market.symbol)", systemImage: "arrow.left.arrow.right")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(CutButtonStyle(.primary))
                    .accessibilityIdentifier("chart.trade")
                    Text("Signed in your own wallet on this iPhone. Spot swaps on Base.")
                        .font(.ui(.footnote))
                        .foregroundStyle(Palette.muted)
                }
            } else {
            // END lane trade
            handOff
            } // lane trade: end of the hand-off branch
            #else
            handOff
            #endif
            CalledOnChart(symbol: market.symbol)   // lane screen: kept; see screen.md
        }
    }
}

extension ChartComposer {
    /// Brings a selected call (and room for what came next) into view by asking the engine
    /// for a first index. Nothing moves when the call is already comfortably on screen.
    func reveal(_ placed: PlacedCall?, candleCount: Int) {
        guard let placed else { return }
        let count = viewport?.visibleCount ?? ChartViewport.defaultVisible
        let first = viewport?.firstIndex ?? Double(candleCount) - count
        let index = Double(placed.index)
        if index >= first + 1, index <= first + count - 4 { return }
        viewport = ChartViewport(firstIndex: index - count / 4, visibleCount: count, priceRange: 0...1,
                                 plot: viewport?.plot ?? .zero, scale: viewport?.scale ?? .linear, candleCount: candleCount)
    }
}
