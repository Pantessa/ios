import SwiftUI

// The asset page's trade, slice 1 (2026-12-08). The chart's "Trade BTC" button opens this
// sheet where it used to open pantessa.com in Safari.
//
// Two screens in one sheet:
//   1. What do you want: Buy or Sell, and a size in dollars.
//   2. How it gets done: what the wallet holds that fits, then every way the site can do
//      it (venue, chain, what comes back, the fee, what would be signed), each marked
//      with where the wallet stands for it.
//
// THE RULES OF THIS SHEET
// - It reads. Nothing in this file builds, signs or sends a transaction.
// - Slice 2 (2026-12-08): ONE way can be finished on this iPhone, Uniswap on Base, for a
//   market whose token the phone has compiled in (`IntentWay.inApp`: cbBTC for BTC). Its
//   button opens the trade sheet (`Trade/TradeSheet.swift`) over this one, with the side
//   and the dollars carried in and nothing else. That sheet builds, checks (`TradeGuard`)
//   and asks before anything is signed; this one still does none of it.
// - The last step of every other way is pantessa.com with one sentence typed in, under a
//   tap, where the person signs in their own wallet. Signing in the app comes venue by
//   venue, each with its own security review.
// - Nothing opens by itself, and nothing from the site is a link.
// - At rest the chart shows nothing new: this is behind the button under the fold.

struct IntentSheet: View {
    let symbol: String
    /// The price the chart shows, read again each time the chart draws.
    let price: Double?

    @Environment(WalletStore.self) private var walletStore: WalletStore?
    @Environment(AppWallet.self) private var appWallet: AppWallet?
    @Environment(Account.self) private var account: Account?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var store: IntentStore
    @State private var side: IntentWish.Side = .buy
    @State private var typed = ""
    @State private var open: IntentWay.ID?
    @State private var showAccount = false
    /// Slice 2: the trade sheet, over this one, for the way this iPhone signs itself.
    @State private var trade: IntentTrade.Presentation?
    @FocusState private var typing: Bool

    init(symbol: String, price: Double?) {
        self.symbol = symbol.uppercased()
        self.price = price
        _store = State(initialValue: IntentStore(client: IntentSheet.client()))
        #if DEBUG
        if DebugLaunch.intentSide == "sell" { _side = State(initialValue: .sell) }
        if let amount = DebugLaunch.intentAmount { _typed = State(initialValue: amount) }
        #endif
    }

    /// The site. In a Debug build launched with `-intentFixture`, or on a stand-in wallet,
    /// fixed answers that talk to nothing (`IntentDemo.transport`).
    static func client() -> IntentClient {
        #if DEBUG
        if let demo = IntentDemo.transport() { return IntentClient(transport: demo) }
        #endif
        return IntentClient(transport: IntentLive())
    }

    /// The wallet on this iPhone, or (signed out of it) the account's own address, as the
    /// chart and the Wallet tab read it.
    private var address: String? { appWallet?.address ?? account?.address }

    private var reading: Result<IntentWish, IntentWish.Problem> {
        IntentWish.read(symbol: symbol, side: side, typed: typed)
    }

    private var wish: IntentWish? { try? reading.get() }

    var body: some View {
        VStack(spacing: 0) {
            SheetHead(title: "Trade \(symbol)", closeId: "intent.close") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let asked = store.wish, store.phase != .idle {
                        IntentHow(wish: asked, store: store, rows: rows, hasWallet: address != nil, price: price,
                                  open: $open, change: change, logIn: { showAccount = true },
                                  go: { way in openURL(Site.ask(way.sentence)) },
                                  review: { way in review(way, wish: asked) })
                    } else {
                        entry
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Palette.background.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("intent-sheet")
        .accountFlow(isPresented: $showAccount, reason: .trade)
        .sheet(item: $trade) { presentation in
            TradeSheet(model: presentation.model).task { await presentation.model.keepPriceFresh() }
        }
        // The app's one read of the wallet, asked for here too (it rests 30 seconds
        // between reads, so this never doubles one). It reads; nothing signs.
        .task(id: address) {
            guard let walletStore, let address else { return }
            await walletStore.load(address)
        }
        .task {
            #if DEBUG
            // `-intentGo YES`: press "See how" once the sheet is up, for screenshots.
            if DebugLaunch.intentGo, store.phase == .idle {
                try? await Task.sleep(for: .milliseconds(500))
                seeHow()
                if let id = DebugLaunch.intentOpen {
                    for _ in 0..<40 where store.phase == .loading { try? await Task.sleep(for: .milliseconds(100)) }
                    open = id
                }
                return
            }
            #endif
            typing = true
        }
        .onDisappear { store.leave() }
    }

    /// Every holding the wallet read has, or nil before there is a read.
    private var rows: [WalletHoldingRow]? {
        guard address != nil, let walletStore, walletStore.view != nil else { return nil }
        return walletStore.main + walletStore.small
    }

    // MARK: 1. What do you want

    private var entry: some View {
        VStack(alignment: .leading, spacing: 20) {
            SectionSwitch(title: "Side", options: IntentWish.Side.allCases, selection: $side) { "\($0.rawValue) \(symbol)" }
                .accessibilityIdentifier("intent.side")

            VStack(alignment: .leading, spacing: 6) {
                Text(side == .buy ? "Spend, in dollars" : "Sell, in dollars")
                    .font(.ui(.subheadline)).foregroundStyle(Palette.muted)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("$").font(.mono(.largeTitle)).foregroundStyle(Palette.muted)
                    TextField("0", text: $typed)
                        .font(.mono(.largeTitle))
                        .foregroundStyle(Palette.text)
                        .tint(Palette.violet)
                        .keyboardType(.decimalPad)
                        .focused($typing)
                        .accessibilityLabel(side == .buy ? "Dollars to spend" : "Dollars to sell")
                        .accessibilityIdentifier("intent.amount")
                }
                Rectangle().fill(Palette.hairline).frame(height: 1)
                if case .failure(let problem) = reading, let sentence = problem.sentence {
                    Text(sentence)
                        .font(.ui(.footnote)).foregroundStyle(Palette.down)
                        .accessibilityIdentifier("intent.problem")
                }
            }

            if side == .sell, let held { heldRow(held) }

            Button(action: seeHow) { Text("See how").frame(maxWidth: .infinity) }
                .buttonStyle(CutButtonStyle(.primary))
                .disabled(wish == nil)
                .accessibilityIdentifier("intent.go")

            Text("Pantessa shows every way to do it and what each costs. Nothing is signed here.")
                .font(.ui(.footnote)).foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// What the wallet holds of this market, by the chart's own rule (`ChartHolding`), and
    /// what it is worth at the chart's price.
    private var held: (text: String, dollars: String)? {
        guard let walletStore, let price else { return nil }
        // Slice 2: a market held under a wrapped form (cbBTC for BTC) is named as the
        // wallet names it, by the same rule as the rows on the next screen (`IntentFunds`).
        if IntentChain.forms(symbol).count > 1 {
            let funds = IntentFunds.of(walletStore.main + walletStore.small,
                                       wish: IntentWish(symbol: symbol, side: .sell, digits: "1"), price: price)
            guard let first = funds.lines.first, funds.more == 0 else { return nil }
            let worth = funds.lines.reduce(0) { $0 + $1.valueUsd }
            guard let digits = IntentWish.digits(forDollars: worth) else { return nil }
            return (funds.lines.count == 1 ? "\(first.amount) \(first.symbol)" : "\(WalletBalanceText.usd(worth)) of \(symbol)", digits)
        }
        guard let holding = ChartHolding.of(walletStore.holdings(of: symbol), symbol: symbol, price: price) else { return nil }
        let worth = walletStore.holdings(of: symbol).compactMap(\.valueUsd).reduce(0, +)
        guard let digits = IntentWish.digits(forDollars: worth) else { return nil }
        return (holding.text, digits)
    }

    /// "You hold 0.025303 ETH" and one quiet button that types what it is worth.
    private func heldRow(_ held: (text: String, dollars: String)) -> some View {
        HStack(spacing: 8) {
            Text("You hold").font(.ui(.subheadline)).foregroundStyle(Palette.muted)
            Spacer(minLength: 8)
            Text(held.text).font(.mono(.subheadline)).monospacedDigit().foregroundStyle(Palette.text)
                .lineLimit(1).minimumScaleFactor(0.7)
            Button("All") {
                Haptics.tap()
                typed = held.dollars
            }
            .buttonStyle(CutButtonStyle(.quiet))
            .accessibilityLabel("Sell all of it, about $\(held.dollars)")
            .accessibilityIdentifier("intent.all")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("intent.held")
    }

    private func seeHow() {
        guard let wish else { return }
        typing = false
        open = nil
        Haptics.tap()
        store.look(wish, last: price, address: address)
    }

    private func change() {
        store.leave()
        open = nil
        typing = true
    }

    /// Slice 2: the way this iPhone signs itself opens the trade sheet on the wish.
    private func review(_ way: IntentWay, wish: IntentWish) {
        // The row only offers the button. WHAT is traded is the phone's own token for the
        // market on screen (`PinnedBase.chartToken`), read again here.
        guard way.inApp != nil, wish.symbol == symbol else { return }
        Haptics.tap()
        Task {
            guard let model = await IntentTrade.model(wish: wish, price: price, wallet: appWallet) else { return }
            trade = IntentTrade.Presentation(model: model)
        }
    }
}

/// Slice 2: the words under "Review in the app", the phone's own.
enum IntentWayRowText {
    static func note(token: String, side: IntentWish.Side) -> String {
        let name = PinnedBase.label(token)
        let wrapped = name == "cbBTC" ? " (Coinbase’s wrapped bitcoin)" : ""
        let what = side == .buy ? "You pay USDC on Base and get \(name)\(wrapped)." : "You sell \(name)\(wrapped) on Base and get USDC."
        return "\(what) This iPhone builds the swap, checks it and shows it to you. Nothing is signed until you confirm."
    }
}

/// Slice 2: from a wish to the trade sheet. The sheet gets a token of the phone's own
/// list, a side and the digits the person typed. Nothing the site sent goes in.
enum IntentTrade {
    struct Presentation: Identifiable {
        let id = UUID()
        let model: TradeModel
    }

    /// The trade sheet's model for one wish, or nil for a market the phone has no token
    /// for. The token is the phone's own for that market (`PinnedBase.chartToken`), and
    /// `price` is the chart's own for the same market, which is the token's market
    /// (`PinnedBase.market(of:)`): the model keeps no other.
    @MainActor
    static func model(wish: IntentWish, price: Double?, wallet: AppWallet?) async -> TradeModel? {
        guard let token = PinnedBase.chartToken(wish.symbol), let pinned = PinnedBase.tradeToken(token),
              PinnedBase.market(of: pinned) == wish.symbol else { return nil }
        #if DEBUG
        // A fixture run, or any launch on a stand-in wallet (every test and screenshot): the
        // sheet from fixtures. A made-up wallet's address never reaches the live site, and
        // nothing is sent.
        if DebugLaunch.intentFixture != nil || Features.walletStandIn != nil {
            return carry(wish, into: await TradeDemo.market(token: token, side: wish.side))
        }
        #endif
        let model = wallet.map { wallet in TradeModel(symbol: token, price: price, signer: { wallet.signer }) }
            ?? TradeModel(symbol: token, price: price)
        return carry(wish, into: model)
    }

    /// The side and the dollars, as typed. The pair is the model's own (the token for USDC).
    @MainActor @discardableResult
    static func carry(_ wish: IntentWish, into model: TradeModel) -> TradeModel {
        model.side = wish.side == .buy ? .buy : .sell
        model.usdText = wish.digits
        return model
    }
}

// MARK: - 2. How it gets done

private struct IntentHow: View {
    let wish: IntentWish
    let store: IntentStore
    /// The wallet's holdings, or nil before the wallet has been read.
    let rows: [WalletHoldingRow]?
    let hasWallet: Bool
    let price: Double?
    @Binding var open: IntentWay.ID?
    let change: () -> Void
    let logIn: () -> Void
    let go: (IntentWay) -> Void
    let review: (IntentWay) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            asked
            switch store.phase {
            case .idle, .loading:
                waiting
            case .failed(let failure):
                failed(failure)
            case .ready:
                wallet
                ways
            }
        }
    }

    /// The wish, in the one sentence it makes, and the way back to change it.
    private var asked: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(verbatim: wish.sentence)
                .font(.ui(.title3, weight: .semibold))
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("intent.wish")
            Spacer(minLength: 8)
            Button("Change", action: change)
                .buttonStyle(CutButtonStyle(.quiet))
                .accessibilityIdentifier("intent.change")
        }
    }

    private var waiting: some View {
        HStack(spacing: 12) {
            MosaicLoader(size: 28)
            Text("Finding the ways to do it")
                .font(.ui(.subheadline)).foregroundStyle(Palette.muted)
        }
        .frame(minHeight: 28, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("intent.loading")
    }

    private func failed(_ failure: IntentFailure) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(failure.title).font(.ui(.body, weight: .semibold)).foregroundStyle(Palette.text)
                Text(failure.detail).font(.ui(.subheadline)).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("intent.failed")
            if failure.canRetry {
                Button("Try again") { store.retry() }
                    .buttonStyle(CutButtonStyle(.secondary))
                    .accessibilityIdentifier("intent.retry")
            }
        }
    }

    // MARK: The wallet

    @ViewBuilder private var wallet: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(IntentFunds.title(for: wish.side)).kitLabel()
            if !hasWallet {
                Text("Log in and this shows what in your wallet can \(wish.side == .buy ? "pay for it" : "be sold").")
                    .font(.ui(.subheadline)).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Log in", action: logIn)
                    .buttonStyle(CutButtonStyle(.secondary))
                    .accessibilityIdentifier("intent.login")
            } else if let rows {
                let funds = IntentFunds.of(rows, wish: wish, price: price)
                VStack(spacing: 0) {
                    ForEach(Array(funds.lines.enumerated()), id: \.element.id) { index, line in
                        if index > 0 { Hairline() }
                        fundsRow(line)
                    }
                }
                if funds.more > 0 {
                    Text("and \(funds.more) more").font(.ui(.footnote)).foregroundStyle(Palette.muted)
                }
                if let sentence = funds.sentence(for: wish) {
                    Text(sentence)
                        .font(.ui(.subheadline)).foregroundStyle(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("intent.funds.sentence")
                }
            } else {
                Text("Reading your wallet")
                    .font(.ui(.subheadline)).foregroundStyle(Palette.muted)
                    .accessibilityIdentifier("intent.funds.reading")
            }
        }
    }

    private func fundsRow(_ line: IntentFunds.Line) -> some View {
        HStack(spacing: 10) {
            ChainLogo(chainId: line.chainId, size: 18)
            Text(line.name).font(.ui(.subheadline)).foregroundStyle(Palette.text).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 8)
            Text(line.amount).font(.mono(.subheadline)).monospacedDigit().foregroundStyle(Palette.muted)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(WalletBalanceText.usd(line.valueUsd)).font(.mono(.subheadline)).monospacedDigit()
                .foregroundStyle(line.covers ? Palette.text : Palette.muted)
                .lineLimit(1)
        }
        .frame(minHeight: 40)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(line.amount) \(line.name), \(WalletBalanceText.usd(line.valueUsd))\(line.covers ? ", covers it" : "")")
        .accessibilityIdentifier("intent.funds.row")
    }

    // MARK: The ways

    private var placed: [IntentWay] {
        store.ways.placed(with: hasWallet ? rows : nil, bring: store.bring, wish: wish, price: price)
    }

    @ViewBuilder private var ways: some View {
        let placed = placed
        VStack(alignment: .leading, spacing: 8) {
            Text("Ways to do it").kitLabel()
            if placed.isEmpty {
                Text("Pantessa has no way to \(wish.side == .buy ? "buy" : "sell") \(wish.symbol) at the market right now.")
                    .font(.ui(.subheadline)).foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("intent.ways.none")
            } else {
                VStack(spacing: 8) {
                    ForEach(placed) { way in
                        IntentWayRow(way: way, wish: wish, isOpen: open == way.id,
                                     toggle: { withAnimation(Motion.reduce ? nil : .easeOut(duration: 0.18)) { open = open == way.id ? nil : way.id } },
                                     go: { go(way) }, review: { review(way) })
                    }
                }
            }
            ForEach(store.ways.notes, id: \.self) { note in
                Text(verbatim: note)
                    .font(.ui(.footnote)).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("intent.note")
            }
            if !placed.isEmpty {
                Text(store.ways.unquoted
                     ? "Some venues did not answer, so their rows have no estimate. The price is quoted again before anything is signed."
                     : "Estimates from pantessa.com. The price is quoted again before anything is signed.")
                    .font(.ui(.footnote)).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
                    .accessibilityIdentifier("intent.estimate")
            }
        }
    }
}

/// One way: a venue on a chain, what comes back, and where the wallet stands. Pressed, it
/// opens to the fee, the least received, what would be signed, and the way on.
private struct IntentWayRow: View {
    let way: IntentWay
    let wish: IntentWish
    let isOpen: Bool
    let toggle: () -> Void
    let go: () -> Void
    let review: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) { head }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken)
                .accessibilityHint(isOpen ? "Closes the details" : "Shows the fee and what you would sign")
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("intent.way.\(way.id)")
            if isOpen { details }
        }
        .background(Palette.surface, in: CutCorner(cut: 9))
        .overlay(CutCorner(cut: 9).strokeBorder(isOpen ? Palette.line : Palette.hairline, lineWidth: 1))
    }

    private var head: some View {
        HStack(alignment: .center, spacing: 12) {
            mark
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(way.title).font(.ui(.body, weight: .semibold)).foregroundStyle(Palette.text)
                        .lineLimit(1).minimumScaleFactor(0.85).layoutPriority(1)
                    if let tag = way.tag {
                        Text(tag).font(.mono(.caption)).foregroundStyle(Palette.muted).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if way.best {
                        Text("BEST").font(.mono(.caption2)).tracking(1).foregroundStyle(Palette.violet)
                    }
                }
                if let out = way.kind == .bring ? way.price : way.out {
                    Text(verbatim: out).font(.mono(.footnote)).monospacedDigit().foregroundStyle(Palette.text)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                if let standing = way.standingText(need: wish.dollars) {
                    Text(standing)
                        .font(.ui(.footnote))
                        .foregroundStyle(way.isCovered ? Palette.text : Palette.muted)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                .font(.caption.weight(.semibold)).foregroundStyle(Palette.muted)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }

    /// The venue's mark with the chain's mark at its corner; a venue with no mark of its
    /// own shows the chain's.
    @ViewBuilder private var mark: some View {
        if let app = way.venue.app {
            AppMark(app: app, size: 32)
                .overlay(alignment: .bottomTrailing) {
                    if ChainArt.asset(way.chainId) != nil, way.kind != .stock {
                        ChainLogo(chainId: way.chainId, size: 14)
                            .padding(1.5)
                            .background(Palette.surface, in: Circle())
                            .offset(x: 4, y: 4)
                    }
                }
        } else {
            ChainLogo(chainId: way.chainId, size: 24).frame(width: 32, height: 32)
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 12) {
            Hairline()
            VStack(spacing: 0) {
                if way.kind == .bring, let held = way.price { fact("In your wallet there", held) }
                if way.kind != .bring, let price = way.price { fact("Price", price, note: way.priceNote) }
                if let out = way.out { fact("You get about", out) }
                if let least = way.least { fact("At least", least) }
                fact("Pantessa's fee", way.feeText)
                if let gas = way.gas { fact("Network fee", gas) }
                if let signs = way.signs { fact("You would sign", signs) }
            }
            if let token = way.inApp {
                // Slice 2: this iPhone builds, checks and signs this one itself.
                VStack(alignment: .leading, spacing: 8) {
                    Button(action: review) { Text("Review in the app").frame(maxWidth: .infinity) }
                        .buttonStyle(CutButtonStyle(.primary))
                        .accessibilityIdentifier("intent.review")
                    Text(IntentWayRowText.note(token: token, side: wish.side))
                        .font(.ui(.footnote)).foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("intent.review.note")
                    Button(action: go) {
                        Label("Or continue on pantessa.com", systemImage: "arrow.up.right").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(CutButtonStyle(.quiet))
                    .accessibilityIdentifier("intent.continue")
                    // The button shows the words it carries, whoever wrote them.
                    Text("Opens with \u{201C}\(way.sentence)\u{201D} typed in. You sign there, in your own wallet.")
                        .font(.ui(.footnote)).foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("intent.continue.sentence")
                }
            } else {
            VStack(alignment: .leading, spacing: 8) {
                Button(action: go) {
                    Label("Continue on pantessa.com", systemImage: "arrow.up.right").frame(maxWidth: .infinity)
                }
                .buttonStyle(CutButtonStyle(.primary))
                .accessibilityIdentifier("intent.continue")
                // The button shows the words it carries, whoever wrote them.
                Text("Opens with \u{201C}\(way.sentence)\u{201D} typed in. You sign there, in your own wallet. This iPhone does not sign this one yet.")
                    .font(.ui(.footnote)).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("intent.continue.sentence")
            }
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("intent.way.details")
    }

    private func fact(_ label: String, _ value: String, note: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label).font(.ui(.footnote)).foregroundStyle(Palette.muted)
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(verbatim: value).font(.mono(.footnote)).monospacedDigit().foregroundStyle(Palette.text)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
                if let note {
                    Text(verbatim: note).font(.ui(.caption)).foregroundStyle(Palette.muted)
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: 220, alignment: .trailing)
        }
        .padding(.vertical, 7)
        .accessibilityElement(children: .combine)
    }

    private var spoken: String {
        var parts = [way.title]
        if let tag = way.tag { parts.append(tag) }
        if let out = way.kind == .bring ? way.price : way.out { parts.append(out) }
        if way.best { parts.append("best of the swaps") }
        if let standing = way.standingText(need: wish.dollars) { parts.append(standing) }
        return parts.joined(separator: ", ")
    }
}
