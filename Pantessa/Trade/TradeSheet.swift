import SwiftUI

// Lane trade (squad app-transact, 2026-11-30): the trade sheet. Reachable from the
// chart of a market the allow-list covers, from the Wallet tab and from Ask.

struct TradeSheet: View {
    @State var model: TradeModel
    @Environment(\.dismiss) private var dismiss
    @State private var showAccount = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if model.isDemo { DemoBand() }
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        content
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                }
            }
            .background(Palette.background)
            .toolbarBackground(Palette.background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    // security.md M1: while a step is in flight (the count, Face ID, the
                    // send, the receipt, a re-quote) Close is off, as on the send sheet.
                    // A swap that is on its way is never left behind a closed sheet.
                    Button("Close") {
                        guard model.executor?.isBusy != true else { return }
                        model.executor?.cancel()
                        dismiss()
                    }
                    .disabled(model.executor?.isBusy == true)
                    .accessibilityIdentifier("trade.close")
                }
            }
        }
        // A swap in flight is not abandoned by a swipe.
        .interactiveDismissDisabled(model.executor?.isBusy == true)
        .accountFlow(isPresented: $showAccount, reason: .trade)
        .task(id: "\(model.side.rawValue) \(model.spend.symbol)") { await model.loadBalance() }
    }

    private var title: String {
        switch model.stage {
        case .entry, .quoting: return "\(model.side.rawValue) \(PinnedBase.label(model.symbol))"
        case .review: return "Review"
        case .blocked: return "Not yet"
        case .signing: return "Confirm"
        case .problem: return "Something went wrong"
        }
    }

    @ViewBuilder private var content: some View {
        switch model.stage {
        case .entry, .quoting:
            AmountEntry(model: model, needsWallet: { showAccount = true })
        case .review:
            TradeReview(model: model)
        case .blocked(let blocked):
            BlockedView(blocked: blocked, address: model.signer?.address, back: model.backToEntry)
        case .signing:
            if let executor = model.executor { SigningView(model: model, executor: executor, close: { dismiss() }) }
        case .problem(let sentence):
            VStack(alignment: .leading, spacing: 16) {
                // The guard's sentence ends "Close this and try again."; here the button does that.
                Text(model.needsFreshPrice
                     ? "The app has no fresh ETH price of its own to check this trade against. Nothing was sent."
                     : sentence)
                    .font(.ui(.body)).foregroundStyle(Palette.text)
                // fix2: no fresh reference price is fixed in one tap (the price, then the quote again).
                if model.needsFreshPrice {
                    Button { Task { await model.getFreshPriceAndReview() } } label: {
                        Text("Get a fresh price").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(CutButtonStyle(.primary))
                    .accessibilityIdentifier("trade.fresh-price")
                }
                Button("Back") { model.backToEntry() }.buttonStyle(CutButtonStyle(.secondary))
            }
        }
    }
}

// MARK: - Demo band

private struct DemoBand: View {
    var body: some View {
        Text("Demo, nothing is sent")
            .font(.ui(.subheadline, weight: .semibold))
            .foregroundStyle(Palette.onFill)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(Palette.magenta)
            .accessibilityIdentifier("trade.demoBand")
    }
}

// MARK: - Amount

private struct AmountEntry: View {
    @Bindable var model: TradeModel
    let needsWallet: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            // The kit's switch (as on Markets and the chart), not the system's segmented control.
            SectionSwitch(title: "Side", options: TradeModel.Side.allCases, selection: $model.side) { "\($0.rawValue) \(PinnedBase.label(model.symbol))" }
                // While a price is being fetched nothing about the trade can be changed.
                .disabled(model.stage == .quoting)

            // Apps slice 2: the pair. One quiet line each; a chart's sheet has no "Token" line.
            VStack(spacing: 0) {
                if model.canPickToken {
                    PairLine(title: "Token", chosen: model.symbol, choices: model.tokenChoices, id: "trade.token") { model.choose(token: $0) }
                    Rectangle().fill(Palette.hairline).frame(height: 1)
                }
                PairLine(title: model.side == .buy ? "Pay with" : "Receive", chosen: model.counter,
                         choices: model.counterChoices, id: "trade.counter") { model.choose(counter: $0) }
            }
            .disabled(model.stage == .quoting)

            VStack(alignment: .leading, spacing: 6) {
                Text(amountTitle)
                    .font(.ui(.subheadline)).foregroundStyle(Palette.muted)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("$").font(.mono(.largeTitle)).foregroundStyle(Palette.muted)
                    TextField("0", text: $model.usdText)
                        .font(.mono(.largeTitle))
                        .keyboardType(.decimalPad)
                        .focused($focused)
                        .disabled(model.stage == .quoting)
                        .accessibilityIdentifier("trade.amount")
                }
                Rectangle().fill(Palette.hairline).frame(height: 1)
                if model.spendIsCoin, let coin = model.amountHuman {
                    Text((model.exactSell != nil ? "Exactly " : "About ") + "\(coin) \(PinnedBase.label(model.spend.symbol))")
                        .font(.mono(.footnote)).foregroundStyle(Palette.muted)
                        .accessibilityIdentifier("trade.eth-amount")
                }
            }

            if model.walletReady {
                HStack {
                    Text("In your wallet").font(.ui(.subheadline)).foregroundStyle(Palette.muted)
                    Spacer()
                    Text(model.balance ?? "…").font(.mono(.subheadline)).foregroundStyle(Palette.text)
                    if model.canMax {
                        Button("Max") { model.useMax() }.buttonStyle(CutButtonStyle(.quiet))
                    }
                }
                if model.spend.isNative {
                    Text("No Max for ETH: some has to stay in your wallet to pay the network fee.")
                        .font(.ui(.footnote)).foregroundStyle(Palette.muted)
                }
            }

            if let line = model.validation {
                Text(line).font(.ui(.footnote)).foregroundStyle(Palette.down)
            }

            if model.walletReady {
                Button {
                    focused = false
                    Task { await model.review() }
                } label: {
                    Group {
                        if model.stage == .quoting { Text("Getting a price…") } else { Text("Review") }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(CutButtonStyle(.primary))
                .disabled(!model.canReview || model.stage == .quoting)
            } else if let mismatch = model.walletMismatch {
                Text(mismatch)
                    .font(.ui(.body)).foregroundStyle(Palette.text)
                    .accessibilityIdentifier("trade.wallet-mismatch")
            } else {
                Text("A trade is signed in your own wallet. Log in first, then you come straight back here.")
                    .font(.ui(.subheadline)).foregroundStyle(Palette.muted)
                Button { needsWallet() } label: { Text("Log in to trade").frame(maxWidth: .infinity) }
                    .buttonStyle(CutButtonStyle(.primary))
            }
            Text("Spot swaps on Base through Uniswap. Pantessa never holds your money.")
                .font(.ui(.footnote)).foregroundStyle(Palette.muted)
            // A market token is not the coin itself: say what it is before anything is reviewed.
            if let note = TradeReview.tokenNote(model.symbol) {
                Text(note)
                    .font(.ui(.footnote)).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("trade.token-note")
            }
        }
    }

    /// Dollars of a dollar token are that token; a coin is sized in dollars.
    private var amountTitle: String {
        let verb = model.side == .buy ? "Spend" : "Sell"
        return model.spendIsCoin ? "\(verb), in dollars" : "\(verb), in \(PinnedBase.label(model.spend.symbol))"
    }
}

/// One side of the pair: its name, and a menu of the tokens it may be.
private struct PairLine: View {
    let title: String
    let chosen: String
    let choices: [String]
    let id: String
    let pick: (String) -> Void

    var body: some View {
        HStack {
            Text(title).font(.ui(.subheadline)).foregroundStyle(Palette.muted)
            Spacer()
            Menu {
                ForEach(choices, id: \.self) { symbol in
                    Button { pick(symbol) } label: {
                        if symbol == chosen { Label(PinnedBase.label(symbol), systemImage: "checkmark") } else { Text(PinnedBase.label(symbol)) }
                    }
                    .accessibilityIdentifier("\(id).\(symbol)")
                }
            } label: {
                HStack(spacing: 6) {
                    Text(PinnedBase.label(chosen)).font(.mono(.body)).foregroundStyle(Palette.text)
                    Image(systemName: "chevron.up.chevron.down").font(.caption2).foregroundStyle(Palette.muted)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier(id)
            .accessibilityLabel("\(title): \(PinnedBase.label(chosen))")
        }
    }
}

// MARK: - Review

struct TradeReview: View {
    let model: TradeModel

    var body: some View {
        if let build = model.build {
            VStack(alignment: .leading, spacing: 20) {
                summary(build)
                steps
                guardrails(build)
                Text("Nothing leaves your wallet until you confirm each step.")
                    .font(.ui(.subheadline, weight: .semibold)).foregroundStyle(Palette.text)
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    countdown
                }
                Button { model.startSigning() } label: {
                    Text(build.steps.count > 1 ? "Continue to step 1 of \(build.steps.count)" : "Continue")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(CutButtonStyle(.primary))
                .accessibilityIdentifier("trade.continue")
                Button("Change the amount") { model.backToEntry() }.buttonStyle(CutButtonStyle(.quiet))
            }
        }
    }

    private func summary(_ build: SwapBuild) -> some View {
        let minimum = model.readings.last { $0.kind == .swap }?.minimumAtoms
        let buy = PinnedBase.tradeToken(build.quote.buyMin.symbol)
        // fix-ios #4: the app's own decoded figure, with how far it sits under "You get about".
        let below = minimum.flatMap { m in buy.flatMap { TradeGuard.percentBelow(minimum: m, expectedHuman: build.quote.buyExpected.amount, decimals: $0.decimals) } }
        // The site cuts "You get about" to six places. Of a small amount of cbBTC (eight
        // places) that can read under the exact minimum: then no "% less" is claimed.
        let belowText = below.flatMap { $0 >= 0 ? " (" + String(format: "%.1f", NSDecimalNumber(decimal: $0).doubleValue) + "% less)" : nil } ?? ""
        let atLeast = (minimum.flatMap { m in buy.map { Atoms.human(m, decimals: $0.decimals, places: PinnedBase.places($0)) + " " + PinnedBase.label($0.symbol) } } ?? "—") + belowText
        let pct = String(format: "%.1f%%", Double(build.fee.bps) / 100)
        var rows: [(String, String)] = [
            ("You pay", "\(build.quote.sell.amount) \(PinnedBase.label(build.quote.sell.symbol))"),
            ("You get about", "\(build.quote.buyExpected.amount) \(PinnedBase.label(build.quote.buyExpected.symbol))"),
            ("At least", atLeast),
            ("Fee", "\(pct), paid to Pantessa"),
            ("Network", "Base"),
        ]
        if let creator = build.fee.creator { rows.insert(("Creator's share", creator), at: 4) }
        return VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                HStack(alignment: .firstTextBaseline) {
                    Text(row.0).font(.ui(.subheadline)).foregroundStyle(Palette.muted)
                    Spacer(minLength: 12)
                    Text(row.1).font(.mono(.body)).foregroundStyle(Palette.text).multilineTextAlignment(.trailing)
                }
                .padding(.vertical, 10)
                if index < rows.count - 1 { Rectangle().fill(Palette.hairline).frame(height: 1) }
            }
            Text(Self.priceChecked(sell: build.quote.sell.symbol, buy: build.quote.buyExpected.symbol))
                .font(.ui(.body)).foregroundStyle(Palette.text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 10)
                .accessibilityIdentifier("trade.price-checked")
        }
    }

    /// What a chart's own market token is, in one line. Nil for the swap list's tokens.
    static func tokenNote(_ symbol: String) -> String? {
        guard let token = PinnedBase.tradeToken(symbol), PinnedBase.isMarketToken(token),
              let market = PinnedBase.market(of: token) else { return nil }
        return market == "BTC"
            ? "cbBTC is Coinbase’s wrapped bitcoin on Base, not bitcoin on the Bitcoin network. The app counts one cbBTC as one bitcoin when it checks the price."
            : "\(PinnedBase.label(token.symbol)) is the token for \(market) on Base."
    }

    /// What the guard checked the price against, said for this pair. With ETH in the pair
    /// it is the app's own ETH price; the dollar tokens are counted as a dollar each. With
    /// cbBTC it is the app's own BTC price, one cbBTC counted as one bitcoin.
    static func priceChecked(sell: String, buy: String) -> String {
        let tokens = [sell, buy].compactMap(PinnedBase.tradeToken)
        let dollars = tokens.filter(PinnedBase.isDollar).map { PinnedBase.label($0.symbol) }
        let against: String
        if let market = tokens.first(where: PinnedBase.isMarketToken), let name = PinnedBase.market(of: market) {
            against = "This app checked the price against its own \(name) price, counting one \(PinnedBase.label(market.symbol)) as one \(name == "BTC" ? "bitcoin" : name): it is within 2%."
        } else if dollars.count == 2 {
            against = "This app counted \(dollars[0]) and \(dollars[1]) as one dollar each and checked the price: it is within 2%."
        } else if dollars == ["USDC"] || dollars.isEmpty {
            against = "This app checked the price against its own ETH price: it is within 2%."
        } else {
            against = "This app checked the price against its own ETH price, counting \(dollars[0]) as one dollar: it is within 2%."
        }
        return against + " \u{201C}At least\u{201D} is read from the transaction itself, and it is no more than 1% under \u{201C}You get about\u{201D}."
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("What you will sign").font(.ui(.headline, weight: .semibold)).foregroundStyle(Palette.text)
            ForEach(Array(model.readings.enumerated()), id: \.offset) { index, reading in
                HStack(alignment: .top, spacing: 12) {
                    Text("\(index + 1)").font(.mono(.subheadline)).foregroundStyle(Palette.violet)
                        .padding(4).frame(minWidth: 24, minHeight: 24).overlay(CutCorner(cut: 5).stroke(Palette.violet, lineWidth: 1))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(reading.line).font(.ui(.body)).foregroundStyle(Palette.text)
                        Text("Read from the transaction by this app")
                            .font(.ui(.caption)).foregroundStyle(Palette.up)
                        ForEach(reading.notVerified, id: \.self) { line in
                            Text("Not checked by the app: \(line)")
                                .font(.ui(.caption)).foregroundStyle(Palette.muted)
                        }
                    }
                }
            }
        }
    }

    private func guardrails(_ build: SwapBuild) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if !build.guardrails.isEmpty {
                Text("Pantessa's own checks").font(.ui(.subheadline, weight: .semibold)).foregroundStyle(Palette.muted)
                ForEach(build.guardrails, id: \.id) { g in
                    Text(g.note).font(.ui(.caption)).foregroundStyle(g.ok == false ? Palette.magenta : Palette.muted)
                }
            }
        }
    }

    @ViewBuilder private var countdown: some View {
        if let left = model.secondsLeft(at: model.clock) {
            Text(left > 0 ? "Price good for \(left / 60):\(String(format: "%02d", left % 60))" : "Price ran out. Getting a new one…")
                .font(.mono(.footnote)).foregroundStyle(Palette.muted)
                .task(id: left <= 0) { if left <= 0 { await model.review() } }
        }
    }
}

// MARK: - Signing

private struct SigningView: View {
    let model: TradeModel
    let executor: SwapExecutor
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            progress
            switch executor.phase {
            case .ready(let index):
                stepLine(index)
                Button {
                    // Busy from this instant, before any task runs: Close pressed in the
                    // same moment finds the button off.
                    guard executor.claim() else { return }
                    Task { await executor.run() }
                } label: {
                    Label(executor.build.steps.count > 1 ? "Confirm step \(index + 1) with Face ID" : "Confirm with Face ID",
                          systemImage: "faceid").frame(maxWidth: .infinity)
                }
                .buttonStyle(CutButtonStyle(.primary))
                .accessibilityIdentifier("trade.confirm")
                Text("Nothing leaves your wallet until you confirm each step.")
                    .font(.ui(.footnote)).foregroundStyle(Palette.muted)
            case .working(let index, let work):
                stepLine(index)
                HStack(spacing: 10) {
                    ProgressView()
                    Text(workText(work, kind: executor.build.steps[index].kind)).font(.ui(.subheadline)).foregroundStyle(Palette.muted)
                }
            case .reconfirm(let reading):
                Text("The price moved while the approval confirmed.").font(.ui(.headline, weight: .semibold))
                Text("Before: at least \(minText(executor.intent.shownMinimum)). Now: at least \(minText(reading.minimumAtoms)).")
                    .font(.mono(.subheadline)).foregroundStyle(Palette.text)
                Text(reading.line).font(.ui(.body))
                Text("The swap is not sent unless you accept the new minimum. The approval moved no money.")
                    .font(.ui(.footnote)).foregroundStyle(Palette.muted)
                Button { executor.acceptNewMinimum() } label: { Text("Accept the new minimum").frame(maxWidth: .infinity) }
                    .buttonStyle(CutButtonStyle(.primary))
                Button("Stop here") { executor.cancel() }.buttonStyle(CutButtonStyle(.quiet))
            case .expired:
                Text("This price ran out, so the swap was not sent. Your money is still in your wallet.").font(.ui(.body))
                Button { Task { await model.review() } } label: { Text("Get a new price").frame(maxWidth: .infinity) }
                    .buttonStyle(CutButtonStyle(.primary))
            case .done(let hashes):
                done(hashes)
            case .failed(let failure):
                failed(failure)
            }
        }
    }

    private var progress: some View {
        let count = executor.build.steps.count
        let locked = executor.hashes.count
        return HStack(spacing: 8) {
            ForEach(0..<count, id: \.self) { i in
                Tile(i < locked ? Palette.tileSweep[(i * 2 + 2) % Palette.tileSweep.count] : Palette.tileDim, size: 28)
                    .animation(Motion.lock, value: locked)
            }
            Spacer()
            Text("\(locked) of \(count) done").font(.mono(.footnote)).foregroundStyle(Palette.muted)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(locked) of \(count) steps done")
    }

    private func stepLine(_ index: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Step \(index + 1)").font(.mono(.footnote)).foregroundStyle(Palette.violet)
            if executor.readings.indices.contains(index) {
                Text(executor.readings[index].line).font(.ui(.title3, weight: .semibold)).foregroundStyle(Palette.text)
            }
        }
    }

    private func workText(_ work: SwapExecutor.Work, kind: SwapStep.Kind) -> String {
        let what = kind == .approve ? "approval" : "swap"
        switch work {
        case .checking: return "Checking your wallet on Base"
        case .authorizing: return "Waiting for Face ID"
        case .sending: return "Sending the \(what) from your wallet"
        case .waiting: return "Waiting for Base to confirm the \(what)"
        case .refreshing: return "Getting a fresh price for the swap"
        }
    }

    private func done(_ hashes: [String]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Done").font(.display(34)).foregroundStyle(Palette.text)
            if let b = model.build {
                Text("You paid \(b.quote.sell.amount) \(PinnedBase.label(b.quote.sell.symbol)) and received at least \(minimumText(b)) in your wallet.")
                    .font(.ui(.body)).foregroundStyle(Palette.text)
            }
            ForEach(Array(hashes.enumerated()), id: \.offset) { index, hash in
                let kind = executor.build.steps.indices.contains(index) ? executor.build.steps[index].kind : .swap
                if let link = EvmRPC.basescan(tx: hash) {
                    Link(destination: link) {
                        Label("See the \(kind == .approve ? "approval" : "swap") on basescan", systemImage: "arrow.up.right.square")
                    }
                    .font(.ui(.subheadline))
                }
            }
            Button { close() } label: { Text("Close").frame(maxWidth: .infinity) }.buttonStyle(CutButtonStyle(.secondary))
        }
    }

    private func minText(_ atoms: Decimal?) -> String {
        guard let atoms, let t = model.build.flatMap({ PinnedBase.tradeToken($0.quote.buyMin.symbol) }) else { return "—" }
        return Atoms.human(atoms, decimals: t.decimals, places: t.decimals == 18 ? 9 : PinnedBase.places(t)) + " " + PinnedBase.label(t.symbol)
    }

    private func minimumText(_ b: SwapBuild) -> String {
        guard let m = executor.readings.last(where: { $0.kind == .swap })?.minimumAtoms,
              let t = PinnedBase.tradeToken(b.quote.buyMin.symbol) else { return b.quote.buyMin.amount + " " + b.quote.buyMin.symbol }
        return Atoms.human(m, decimals: t.decimals, places: PinnedBase.places(t)) + " " + PinnedBase.label(t.symbol)
    }

    private func failed(_ failure: TradeFailure) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(failure.what).font(.ui(.title3, weight: .semibold)).foregroundStyle(Palette.text)
            Text(failure.money).font(.ui(.body)).foregroundStyle(Palette.text)
            if let link = failure.hashLink {
                Link("See it on basescan", destination: link).font(.ui(.subheadline))
            }
            // fix2: no hash (the app cannot tell whether a send went out): the wallet's own activity.
            if let link = failure.walletLink {
                Link("See your wallet on basescan", destination: link).font(.ui(.subheadline))
            }
            if failure.canRetryRefresh {
                Button { Task { await executor.refreshSwap() } } label: { Text("Try again").frame(maxWidth: .infinity) }
                    .buttonStyle(CutButtonStyle(.primary))
            }
            Button { close() } label: { Text("Close").frame(maxWidth: .infinity) }.buttonStyle(CutButtonStyle(.secondary))
        }
        .accessibilityIdentifier("trade.failed")
    }
}

// MARK: - Blocked

private struct BlockedView: View {
    let blocked: SwapBlocked
    let address: String?
    let back: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(blocked.isFunds ? "Not enough in your wallet yet" : "Pantessa stopped this trade")
                .font(.ui(.title3, weight: .semibold)).foregroundStyle(Palette.text)
            ForEach(blocked.reasons, id: \.self) { reason in
                Text(Self.plain(reason)).font(.ui(.body)).foregroundStyle(Palette.text)
            }
            if blocked.isFunds, let address {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Your wallet address on Base").font(.ui(.subheadline)).foregroundStyle(Palette.muted)
                    Text(address).font(.mono(.footnote)).foregroundStyle(Palette.text).textSelection(.enabled)
                    Button { UIPasteboard.general.string = address } label: { Label("Copy the address", systemImage: "doc.on.doc") }
                        .buttonStyle(CutButtonStyle(.secondary))
                }
            }
            Text("Nothing was sent.").font(.ui(.subheadline)).foregroundStyle(Palette.muted)
            Button("Back", action: back).buttonStyle(CutButtonStyle(.quiet))
        }
        .accessibilityIdentifier("trade.blocked")
    }

    /// The server's sentences start with an emoji; the app speaks plainly.
    static func plain(_ s: String) -> String {
        String(s.drop { !$0.isLetter && !$0.isNumber }).trimmingCharacters(in: .whitespaces)
    }
}
