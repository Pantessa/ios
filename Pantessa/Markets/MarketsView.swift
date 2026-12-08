import SwiftUI

struct MarketsView: View {
    @Environment(MarketsStore.self) private var store
    @Environment(Account.self) private var account
    @Environment(\.scenePhase) private var scenePhase
    /// Squad ios-act: "open this market's chart" arrives here (`AppRouter.chart`).
    /// Optional: a harness that shows Markets by itself has no router.
    @Environment(AppRouter.self) private var router: AppRouter?

    @State private var tab: Tab = {
        #if DEBUG
        if let raw = DebugLaunch.section, let tab = Tab(rawValue: raw.capitalized) { return tab }
        #endif
        return .watchlist
    }()
    @State private var search: String = {
        #if DEBUG
        // `-search SKY` opens Markets with that search typed, for screenshots.
        if let text = UserDefaults.standard.string(forKey: "search") { return text }
        #endif
        return ""
    }()
    @State private var path: [Market] = {
        #if DEBUG
        if let symbol = DebugLaunch.chart {
            return [MarketCatalog.bundled.market(symbol) ?? Market(symbol: symbol, name: symbol)]
        }
        #endif
        return []
    }()
    @State private var live = LiveSearch()
    @State private var calledRoute: PlottedRow? = {
        #if DEBUG
        if let route = DebugLaunch.called { return route }
        #endif
        return nil
    }()

    enum Tab: String, CaseIterable, Identifiable {
        case watchlist = "Watchlist"
        case stocks = "Stocks"
        case crypto = "Crypto"
        case perps = "Perps"

        var id: String { rawValue }
    }

    private var isSearching: Bool {
        !search.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var markets: [Market] {
        if isSearching {
            // Bundled matches are instant; a market the site charts beyond them
            // joins once live search finds it.
            var results = store.catalog.search(search)
            if case .found(let market) = live.state, !results.contains(where: { $0.symbol == market.symbol }) {
                results.insert(store.market(for: market.symbol), at: 0)
            }
            return results
        }
        switch tab {
        case .watchlist: return store.watched
        case .stocks: return store.catalog.section(.equities)
        case .crypto: return store.catalog.section(.crypto)
        case .perps: return store.catalog.section(.perps)
        }
    }

    /// What the polling task is keyed on: it restarts when the visible list
    /// changes and stops while a chart is open or the app is in the background.
    private struct PollKey: Equatable {
        let symbols: [String]
        let active: Bool
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if !isSearching {
                    SectionSwitch(title: "Section", options: Tab.allCases, selection: $tab) { $0.rawValue }
                        .listRowSeparator(.hidden)
                        .listRowBackground(Palette.background)
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))

                    if tab == .watchlist, !store.accountLists.isEmpty {
                        listPicker
                            .listRowSeparator(.hidden)
                            .listRowBackground(Palette.background)
                    }

                    if tab == .watchlist, !markets.isEmpty, markets.contains(where: { store.quotes[$0.symbol] != nil }) {
                        WatchStrip(changes: markets.map { store.quotes[$0.symbol]?.chgPct })
                            .listRowSeparator(.hidden)
                            .listRowBackground(Palette.background)
                    }
                }

                if let error = store.error {
                    Label(error.message, systemImage: "wifi.slash")
                        .font(.ui(.footnote))
                        .foregroundStyle(Palette.muted)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Palette.background)
                }

                if markets.isEmpty {
                    emptyState
                        .listRowSeparator(.hidden)
                        .listRowBackground(Palette.background)
                } else {
                    rows
                    footer
                        .listRowSeparator(.hidden)
                        .listRowBackground(Palette.background)
                }
            }
            .debugScrollBottom()
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Palette.background)
            .screenTitle("Markets")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { AccountButton() }
                if tab == .watchlist, !isSearching, !showsAccountList, !store.watched.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) { EditButton() }
                }
                // Ask: the prompt, opposite the account button. Switch on only.
                #if DEBUG
                if Features.wallet {
                    ToolbarItem(placement: .topBarTrailing) { AskButton() }
                }
                #endif
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search stocks and crypto")
            .autocorrectionDisabled()
            .textInputAutocapitalization(.characters)
            .navigationDestination(for: Market.self) { ChartScreen(market: $0) }
            .navigationDestination(item: $calledRoute) { CalledRecordScreen(handle: $0.handle, symbol: $0.symbol) }
            .task(id: search) { await live.update(text: search, catalog: store.catalog) }
            .refreshable {
                await loadAccountLists()
                await store.refresh(markets.map(\.symbol))
            }
            .task(id: account.bearer) { await loadAccountLists() }
            .task(id: PollKey(symbols: markets.map(\.symbol), active: scenePhase == .active && path.isEmpty)) {
                guard scenePhase == .active, path.isEmpty else { return }
                let symbols = markets.map(\.symbol)
                async let sparks: Void = store.loadSparks(symbols)
                await store.poll(symbols)
                await sparks
            }
        }
        // The router asks for a market's chart (Ask's "show me BTC", a holding's "See the
        // chart"): Markets shows it and clears the request. On the stack, not the list, so
        // it is heard while a chart is already open.
        .onChange(of: router?.chart, initial: true) { _, symbol in
            guard let symbol else { return }
            router?.chart = nil
            // Security N2: never pull a chart out from under a sheet (a swap may be in
            // flight on it). The request is dropped, not kept for later.
            guard !Presented.anything else { return }
            openChart(symbol)
        }
        #if DEBUG
        // Not `.task(id:)`: that sleeps while another tab is picked, which is exactly
        // when this is needed.
        .onChange(of: router?.ask?.id, initial: true) { _, request in
            guard request != nil else { return }
            Task { await tidyAsk() }
        }
        #endif
    }

    /// That market's chart on top of Markets, replacing whatever page was open (a
    /// second chart is not stacked on the first). Already on it: nothing moves.
    private func openChart(_ symbol: String) {
        calledRoute = nil
        guard path.count != 1 || path.first?.symbol != symbol else { return }
        path = [store.market(for: symbol)]
    }

    #if DEBUG
    /// A request to open the Ask prompt is answered by the Ask icon on screen. Links and
    /// About have none, so a request made there is brought to Markets, whose icon answers
    /// it. One nobody answered in five seconds is forgotten, so a prompt never opens
    /// later, by surprise, with words from a link.
    private func tidyAsk() async {
        guard let router, let request = router.ask else { return }
        try? await Task.sleep(for: .milliseconds(600))
        guard router.ask?.id == request.id else { return }
        if router.tab == .links || router.tab == .about { router.tab = .markets }
        try? await Task.sleep(for: .seconds(4.4))
        guard router.ask?.id == request.id else { return }
        router.ask = nil
    }
    #endif

    @ViewBuilder
    private var rows: some View {
        let list = ForEach(markets) { market in
            // The row is the NavigationLink's tap target (native press, edit mode
            // and VoiceOver all unchanged); the link itself is invisible so the
            // system chevron does not draw. The row reads as tappable without it.
            MarketRow(market: market, quote: store.quotes[market.symbol], spark: store.sparks[market.symbol])
                .background {
                    NavigationLink(value: market) { EmptyView() }
                        .opacity(0)
                }
            .listRowBackground(Palette.background)
            .listRowSeparatorTint(Palette.hairline)
            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                // An account list is changed on the site, so its rows have no swipe.
                if !(showsAccountList && tab == .watchlist && !isSearching) {
                    let watched = store.isWatched(market.symbol)
                    Button {
                        store.toggleWatch(market.symbol)
                    } label: {
                        Label(watched ? "Remove" : "Watch", systemImage: watched ? "star.slash" : "star")
                    }
                    .tint(watched ? Palette.muted : Palette.violet)
                }
            }
        }

        if tab == .watchlist, !isSearching, !showsAccountList {
            list
                .onMove { store.moveWatched(from: $0, to: $1) }
                .onDelete { store.removeWatched(at: $0) }
        } else {
            list
        }
    }

    private var showsAccountList: Bool { store.activeAccountList != nil }

    /// Which watchlist is on screen: one of the account's, or the phone's own.
    private var listPicker: some View {
        Menu {
            ForEach(store.accountLists) { list in
                Button {
                    store.chooseList(list.id)
                } label: {
                    if list.id == store.activeAccountList?.id {
                        Label(list.name, systemImage: "checkmark")
                    } else {
                        Text(list.name)
                    }
                }
            }
            Divider()
            Button {
                store.chooseList(MarketsStore.phoneListID)
            } label: {
                if showsAccountList {
                    Text("On this iPhone")
                } else {
                    Label("On this iPhone", systemImage: "checkmark")
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(store.activeAccountList?.name ?? "On this iPhone")
                    .kitLabel()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Palette.violet)
                Spacer()
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Watchlist: \(store.activeAccountList?.name ?? "On this iPhone")")
        .accessibilityIdentifier("watchlist-picker")
    }

    /// Reads the account's lists when connected; forgets them when signed out.
    /// A 401 means this iPhone was removed on the site.
    private func loadAccountLists() async {
        let error = await store.loadAccountLists(key: account.bearer)
        if error == .unauthorized, account.isConnected {
            account.connectionEnded()
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let updated = store.lastUpdated {
                Text("Updated \(Format.clock(updated))")
            }
            if tab == .watchlist, !isSearching, showsAccountList {
                Text("From your Pantessa account. Change this list on pantessa.com.")
            }
            Text("Prices can lag the market. Nothing here is investment advice.")
        }
        .font(.ui(.footnote))
        .foregroundStyle(Palette.muted)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var emptyState: some View {
        if isSearching {
            switch live.state {
            case .looking(let symbol):
                VStack(spacing: 12) {
                    MosaicLoader()
                    Text("Asking pantessa.com about \(symbol)")
                        .font(.ui(.footnote))
                        .foregroundStyle(Palette.muted)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
                .accessibilityElement(children: .combine)
            case .unknown(let symbol):
                EmptyWatchlist(title: LiveSearch.unknownMessage(symbol), detail: "Check the spelling, or search by name.")
            case .failed(let message):
                EmptyWatchlist(title: "No results", detail: message)
            case .idle, .found:
                EmptyWatchlist(title: "No results for \u{201C}\(search)\u{201D}", detail: "Check the spelling, or try a ticker.")
            }
        } else if showsAccountList {
            EmptyWatchlist(
                title: "This list is empty",
                detail: "Add markets to it on pantessa.com and they will show here."
            )
        } else {
            EmptyWatchlist(
                title: "Nothing watched yet",
                detail: "Swipe a market to the left to watch it. It will stay here."
            ) {
                Button("Browse stocks") { tab = .stocks }
                    .buttonStyle(CutButtonStyle(.secondary))
            }
        }
    }
}

/// An empty list (the watchlist, or a search with no match): a small dim mosaic
/// waiting to be filled, plain words, at most one way on.
private struct EmptyWatchlist<Action: View>: View {
    let title: String
    let detail: String
    @ViewBuilder var action: Action

    var body: some View {
        VStack(spacing: 14) {
            MosaicView(columns: 6, rows: 2, palette: [Palette.tileDim, Palette.tileDimShade], seed: 3)
                .frame(width: 108)
                .padding(.bottom, 6)
            Text(title)
                .font(.ui(.title3, weight: .semibold))
                .foregroundStyle(Palette.text)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text(detail)
                .font(.ui(.subheadline))
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
            action
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .padding(.horizontal, 16)
    }
}

extension EmptyWatchlist where Action == EmptyView {
    init(title: String, detail: String) {
        self.init(title: title, detail: detail) { EmptyView() }
    }
}

struct MarketRow: View {
    let market: Market
    let quote: Quote?
    let spark: [Double]?

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(market.symbol)
                    .font(.mono(.body, weight: .semibold))
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                Text(market.name)
                    .font(.ui(.footnote))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(typeSize >= .xxLarge ? 2 : 1)
            }
            .layoutPriority(1)

            Spacer(minLength: 8)

            // At the largest sizes the numbers need the room more than the line does.
            if typeSize < .xxLarge, let spark, spark.count > 1 {
                Sparkline(values: spark, change: quote?.chgPct)
                    .frame(width: 52, height: 22)
                    .accessibilityHidden(true)
            }

            VStack(alignment: .trailing, spacing: 2) {
                Text(quote.map { Format.price($0.last, symbol: market.symbol) } ?? "–")
                    .font(.mono(.body))
                    .monospacedDigit()
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Delta(quote?.chgPct)
            }
            .frame(minWidth: 92, alignment: .trailing)
        }
        .padding(.vertical, 1)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("market-\(market.symbol)")
    }
}

/// Eight daily closes as a plain line with hard joins. Its colour is the SAME
/// sign as the day change shown beside it (the value `Delta` shows), muted when
/// there is none, so a row never holds a green line next to a red day.
struct Sparkline: View {
    let values: [Double]
    /// The day change the row's `Delta` shows, in percent.
    let change: Double?

    static func color(for change: Double?) -> Color {
        guard let change, change.isFinite else { return Palette.muted }
        return Palette.change(change)
    }

    private var color: Color { Self.color(for: change) }

    var body: some View {
        GeometryReader { geo in
            let low = values.min() ?? 0
            let high = values.max() ?? 1
            let span = high - low
            Path { path in
                for (index, value) in values.enumerated() {
                    let x = geo.size.width * CGFloat(index) / CGFloat(max(values.count - 1, 1))
                    let ratio = span > 0 ? (value - low) / span : 0.5
                    let y = geo.size.height * (1 - CGFloat(ratio))
                    if index == 0 {
                        path.move(to: CGPoint(x: x, y: y))
                    } else {
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                }
            }
            .stroke(color, style: StrokeStyle(lineWidth: 1.25, lineCap: .butt, lineJoin: .miter))
        }
    }
}
