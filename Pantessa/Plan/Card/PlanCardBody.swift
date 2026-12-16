import SwiftUI

// Squad ios-plan, lane card. The card's contents, the same in a conversation and in the
// sheet. It draws exactly `PlanCardModel.stage` and, once there is a plan, the runner's
// `phase`. Every word on it is the phone's own or the person's: nothing from the site.

struct PlanCardBody: View {
    let model: PlanCardModel
    /// In the sheet the card offers "Close" where a card in a conversation simply stands.
    let inSheet: Bool
    let onDone: ((PlanReceipt) -> Void)?
    let close: (() -> Void)?

    @Environment(AppWallet.self) private var wallet: AppWallet?
    @Environment(Account.self) private var account: Account?
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var checksOpen = PlanCardBody.checksSeed
    @State private var showLogIn = false
    @State private var showWalletLogIn = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.sendsNothing, !inSheet { demoNote }
            if let refusal = model.refusal {
                words
                refused(refusal)
            } else {
                if PlanFace.showsWords(model.wish.words, line: model.line, wish: model.wish) { words }
                line
                money.padding(.top, 18)
                mosaic.padding(.top, 20)
                foot.padding(.top, 14)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task { await model.makeIfNeeded(wallet: wallet) }
        // A swap's price is kept fresh while the card waits (no swap: no task).
        .task(id: model.refreshAt) {
            guard let at = model.refreshAt else { return }
            let wait = at.timeIntervalSinceNow
            if wait > 0 { guard (try? await Task.sleep(for: .seconds(wait))) != nil else { return } }
            // Not awaited here: making the plan again changes this task's id, which would
            // cancel the very reads it is waiting on.
            Task { await model.refresh(wallet: wallet) }
        }
        .onAppear {
            model.appeared()
            // A run that ended while no card was on screen: its host is told now.
            if let receipt = model.receiptToTell() { onDone?(receipt) }
        }
        .onDisappear { model.disappeared() }
        .onChange(of: model.receipt) { _, receipt in
            guard receipt != nil else { return }
            Haptics.success()
            if let receipt = model.receiptToTell() { onDone?(receipt) }
        }
        .onChange(of: status) { _, status in
            if let status { AccessibilityNotification.Announcement(status).post() }
        }
        // The same door to log in as the prompt: the account flow for somebody new, the
        // wallet's own log-in for an account that is connected and has no wallet session.
        .accountFlow(isPresented: $showLogIn, reason: .manual)
        .sheet(isPresented: $showWalletLogIn) {
            NavigationStack {
                AccountFlow(reason: .wallet)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showWalletLogIn = false } }
                    }
            }
            .tint(Palette.violet)
        }
        .onChange(of: wallet?.address) { _, address in
            if address != nil { showWalletLogIn = false }
            // Logged in: the plan that was refused for want of a wallet is made at once.
            // And a plan still waiting for its hold is never left standing for a wallet
            // that is no longer the one logged in: it is made again for the wallet as it is.
            if model.isStale(for: address) { Task { await model.make(wallet: wallet) } }
        }
    }

    /// Debug only, `-planChecksOpen YES`: the checks open at launch, for a screenshot.
    /// Closed by default everywhere else.
    private static var checksSeed: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "planChecksOpen")
        #else
        false
        #endif
    }

    private var phase: PlanPhase? { model.runner?.phase }
    private var status: String? {
        guard let plan = model.plan, let phase else { return nil }
        return PlanFace.status(phase, plan: plan)
    }

    /// In a conversation the card wears the sheet's own band, at its top.
    private var demoNote: some View {
        PlanDemoBand().padding(.bottom, 12)
    }

    // MARK: The words and the line

    private var words: some View {
        Text(model.wish.words)
            .font(.ui(.subheadline))
            .foregroundStyle(Palette.muted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 6)
            .accessibilityLabel("You asked: \(model.wish.words)")
            .accessibilityIdentifier("plan.words")
    }

    /// The one display line. Muted until the plan is built and read back.
    private var line: some View {
        Text(model.line)
            .font(.display(28))
            .foregroundStyle(model.plan == nil ? Palette.muted : Palette.text)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("plan.line")
    }

    // MARK: What leaves and what arrives

    private var money: some View {
        let stacked = typeSize.isAccessibilitySize
        return VStack(alignment: .leading, spacing: stacked ? 10 : 6) {
            moneyRow("Leaves", model.plan.map { PlanFace.leavesLine($0) }, id: "plan.leaves", stacked: stacked)
            moneyRow("Arrives", model.plan.map { PlanFace.arrives($0).line }, id: "plan.arrives", stacked: stacked)
            if model.plan != nil, let rate = PlanFace.rate(model.rate) {
                row("Rate", stacked: stacked) {
                    (Text(rate).font(.mono(.subheadline)) + Text(" " + PlanFace.rateWords).font(.ui(.subheadline)))
                        .foregroundStyle(Palette.muted)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("plan.rate")
            }
            // Only on a plan paid for with ETH: the swap's fee, as the trade sheet shows it.
            if let fee = model.plan.flatMap(PlanFace.fee) {
                row("Fee", stacked: stacked) {
                    Text(fee).font(.ui(.subheadline)).foregroundStyle(Palette.muted)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("plan.fee")
            }
        }
    }

    private func moneyRow(_ label: String, _ value: String?, id: String, stacked: Bool) -> some View {
        row(label, stacked: stacked) {
            Text(value ?? "\u{2026}")
                .font(.mono(.body))
                .monospacedDigit()
                .foregroundStyle(value == nil ? Palette.muted : Palette.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
    }

    @ViewBuilder
    private func row<Value: View>(_ label: String, stacked: Bool, @ViewBuilder value: () -> Value) -> some View {
        if stacked {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).kitLabel()
                value()
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(label).kitLabel().frame(width: 76, alignment: .leading)
                value()
            }
        }
    }

    // MARK: The mosaic

    private var mosaic: some View {
        HStack(alignment: .bottom, spacing: 12) {
            if let plan = model.plan, let phase {
                PlanMosaic(pieces: PlanMosaic.pieces(plan, phase: phase))
                Spacer(minLength: 8)
                Text(PlanFace.count(steps: plan.steps.count, phase: phase))
                    .font(.mono(.footnote))
                    .foregroundStyle(Palette.muted)
                    .multilineTextAlignment(.trailing)
            } else {
                // Where the plan will be: the kit's loader, on the mosaic's own grid.
                MosaicLoader(size: PlanMosaic.side).padding(.top, PlanMosaic.lift)
                Spacer(minLength: 8)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.plan == nil ? "Making your plan" : "Steps")
        .accessibilityValue(model.plan.flatMap { plan in phase.map { PlanFace.spoken(plan, phase: $0) } } ?? "")
        .accessibilityIdentifier("plan.mosaic")
    }

    // MARK: Under the mosaic

    @ViewBuilder private var foot: some View {
        if let runner = model.runner {
            let plan = runner.plan
            switch runner.phase {
            case .ready:
                VStack(alignment: .leading, spacing: 10) {
                    PlanChecks(plan: plan, open: $checksOpen)
                    if model.signing {
                        statusLine("Confirm with Face ID")
                    } else {
                        HoldToSign {
                            // Busy from this instant, before any task runs.
                            guard model.claim() else { return }
                            Task { await model.run() }
                        }
                    }
                }
            case .confirming, .working:
                VStack(alignment: .leading, spacing: 10) {
                    PlanChecks(plan: plan, open: $checksOpen)
                    statusLine(status ?? "")
                }
            case .done(let receipt):
                done(receipt, plan: plan)
            case .failed(let failure):
                failed(failure, plan: plan)
            }
        } else {
            // Making: the seats of what is coming, at their own heights, so nothing jumps.
            VStack(alignment: .leading, spacing: 10) {
                Text("Making your plan")
                    .font(.ui(.subheadline))
                    .foregroundStyle(Palette.muted)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("plan.making")
                CutCorner(cut: 9)
                    .strokeBorder(Palette.hairline, lineWidth: 1)
                    .frame(height: HoldToSignNumbers.height)
                    .accessibilityHidden(true)
            }
        }
    }

    /// The one line that stands where the button was.
    private func statusLine(_ text: String) -> some View {
        HStack(spacing: 10) {
            Tile(PlanTileShape.inHand, size: 14)
            Text(text)
                .font(.ui(.body, weight: .semibold))
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: HoldToSignNumbers.height, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
        .accessibilityIdentifier("plan.status")
    }

    // MARK: Done

    private func done(_ receipt: PlanReceipt, plan: Plan) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Hairline()
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "checkmark")
                    .font(.body.weight(.bold))
                    .foregroundStyle(Palette.up)
                    .accessibilityHidden(true)
                Text("Done")
                    .font(.ui(.title3, weight: .semibold))
                    .foregroundStyle(Palette.text)
                Spacer(minLength: 8)
                Text(PlanFace.time(receipt.date))
                    .font(.mono(.subheadline))
                    .foregroundStyle(Palette.muted)
            }
            .frame(minHeight: HoldToSignNumbers.height)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("plan.done")
            hashes(PlanFace.hashRows(receipt.hashes, plan: plan, madeUp: model.sendsNothing))
            if inSheet, let close {
                Button(action: close) { Text("Close").frame(maxWidth: .infinity) }
                    .buttonStyle(CutButtonStyle(.secondary))
                    .padding(.top, 14)
                    .accessibilityIdentifier("plan.done.close")
            }
        }
    }

    /// One short hash per step that went through, each a way to Basescan.
    private func hashes(_ rows: [PlanFace.HashRow]) -> some View {
        ForEach(rows) { row in
            Hairline()
            if let link = row.link {
                Link(destination: link) { hashRow(row, linked: true) }
                    .accessibilityLabel("\(row.word), \(row.short)")
                    .accessibilityHint("Opens Basescan")
                    .accessibilityIdentifier("plan.hash.\(row.id)")
            } else {
                hashRow(row, linked: false)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("plan.hash.\(row.id)")
            }
        }
    }

    private func hashRow(_ row: PlanFace.HashRow, linked: Bool) -> some View {
        let word = Text(row.word)
            .font(.ui(.subheadline))
            .foregroundStyle(Palette.muted)
        let hash = HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(row.short)
                .font(.mono(.subheadline))
                .foregroundStyle(Palette.text)
                .lineLimit(1)
            if linked {
                Image(systemName: "arrow.up.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.violet)
            }
        }
        // At the largest sizes the word and the hash do not fit on one line: the hash goes
        // under its word, whole, and is never broken in two.
        return Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) { word; hash }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) { word; Spacer(minLength: 8); hash }
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    // MARK: Failed

    private func failed(_ failure: PlanFailure, plan: Plan) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Hairline()
            VStack(alignment: .leading, spacing: 6) {
                Text(failure.sentence)
                    .font(.ui(.body, weight: .semibold))
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("plan.failed")
                Text(failure.money)
                    .font(.ui(.body))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("plan.failed.money")
            }
            .padding(.vertical, 14)
            let rows = PlanFace.hashRows(failure, stopped: model.runner?.stoppedHash, plan: plan, madeUp: model.sendsNothing)
            hashes(rows)
            if failure.canRetry {
                Button {
                    // The plan is made again from the wish, for the chain as it is now.
                    Task { await model.make(wallet: wallet) }
                } label: {
                    Text("Try again").frame(maxWidth: .infinity)
                }
                .buttonStyle(CutButtonStyle(.primary))
                .padding(.top, rows.isEmpty ? 0 : 14)
                .accessibilityIdentifier("plan.retry")
            } else if inSheet, let close {
                Button(action: close) { Text("Close").frame(maxWidth: .infinity) }
                    .buttonStyle(CutButtonStyle(.secondary))
                    .padding(.top, rows.isEmpty ? 0 : 14)
                    .accessibilityIdentifier("plan.failed.close")
            }
        }
    }

    // MARK: Refused

    private func refused(_ refusal: PlanRefusal) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(refusal.sentence)
                .font(.ui(.body))
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("plan.refused")
            switch PlanFace.way(for: refusal) {
            case .logIn:
                Button {
                    if account?.isConnected == true { showWalletLogIn = true } else { showLogIn = true }
                } label: {
                    Text("Log in").frame(maxWidth: .infinity)
                }
                .buttonStyle(CutButtonStyle(.primary))
                .accessibilityIdentifier("plan.login")
            case .tryAgain:
                Button {
                    Task { await model.make(wallet: wallet) }
                } label: {
                    Text("Try again").frame(maxWidth: .infinity)
                }
                .buttonStyle(CutButtonStyle(.primary))
                .accessibilityIdentifier("plan.retry")
            case .close:
                if inSheet, let close {
                    Button(action: close) { Text("Close").frame(maxWidth: .infinity) }
                        .buttonStyle(CutButtonStyle(.secondary))
                        .accessibilityIdentifier("plan.refused.close")
                }
            }
        }
        .padding(.top, 6)
    }
}

// MARK: - The checks

/// At rest ONE line: how many checks passed, with the green tick. A tap opens the plain
/// lines under each step's title and the contract's short address. Closed by default.
struct PlanChecks: View {
    let plan: Plan
    @Binding var open: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                Haptics.tap()
                withAnimation(reduceMotion ? nil : Motion.lock) { open.toggle() }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "checkmark")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Palette.up)
                    Text(PlanFace.checksLine(plan))
                        .font(.ui(.subheadline))
                        .foregroundStyle(Palette.muted)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Image(systemName: open ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Palette.label)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(PlanFace.checksLine(plan))
            .accessibilityValue(open ? "Shown" : "Hidden")
            .accessibilityHint(open ? "Hides the checks" : "Shows each check")
            .accessibilityIdentifier("plan.checks")

            if open {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(plan.steps) { step in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(step.title)
                                .font(.ui(.subheadline, weight: .semibold))
                                .foregroundStyle(Palette.text)
                            ForEach(Array(step.reading.checks.enumerated()), id: \.offset) { _, check in
                                Text(check)
                                    .font(.ui(.footnote))
                                    .foregroundStyle(Palette.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Text(PlanFace.contractLine(step.reading))
                                .font(.mono(.caption))
                                .foregroundStyle(Palette.label)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 2)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.bottom, 8)
                .accessibilityIdentifier("plan.checks.detail")
            }
        }
    }
}
