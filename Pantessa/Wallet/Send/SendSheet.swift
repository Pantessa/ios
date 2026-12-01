#if DEBUG
// Wallet tab: compiled into Debug builds only, like the trade sheet. Reachable only
// when `Features.wallet` is on, from the Wallet tab's Send button.
import SwiftUI
import UIKit

// Wallet tab (2026-12-01): the send sheet. Two screens: the form, then the review
// that Face ID confirms. ETH and USDC on Base.

struct SendSheet: View {
    // No `onSent` callback (removed 2026-12-01, squad ios-act, lane fix). It was called from
    // `.onChange(of: model.executor?.phase)`, which SwiftUI may skip when the sheet goes
    // away in the same moment the phase changes, so a caller could miss a send. A caller
    // keeps the `SendModel` it made and reads `model.sentHash` in the sheet's `onDismiss`
    // (or watches it): that is the executor's own state and cannot be missed.
    @State var model: SendModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if model.isDemo { SendDemoBand() }
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        switch model.stage {
                        case .entry:
                            SendEntry(model: model)
                        case .review:
                            if let executor = model.executor {
                                SendReview(model: model, executor: executor, close: { dismiss() })
                            }
                        }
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
                    Button("Close") { dismiss() }
                        .disabled(model.executor?.isBusy == true)
                }
            }
        }
        // A send in flight is not abandoned by a swipe.
        .interactiveDismissDisabled(model.executor?.isBusy == true)
        .task { await model.loadBalances() }
    }

    private var title: String {
        guard model.stage == .review, let phase = model.executor?.phase else { return "Send" }
        switch phase {
        case .ready, .working: return "Review"
        case .done: return "Sent"
        case .failed: return "Something went wrong"
        }
    }
}

struct SendDemoBand: View {
    var body: some View {
        Text("Demo, nothing is sent")
            .font(.ui(.subheadline, weight: .semibold))
            .foregroundStyle(Palette.onFill)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(Palette.magenta)
            .accessibilityIdentifier("send.demoBand")
    }
}

// MARK: - The form

private struct SendEntry: View {
    @Bindable var model: SendModel
    @FocusState private var focus: Field?

    enum Field { case amount, recipient }

    var body: some View {
        SectionSwitch(title: "Token", options: SendModel.symbols, selection: $model.symbol) { $0 }
            .disabled(model.checking)

        VStack(alignment: .leading, spacing: 6) {
            Text("Amount").font(.ui(.subheadline)).foregroundStyle(Palette.muted)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                TextField("0", text: $model.amountText)
                    .font(.mono(.largeTitle))
                    .keyboardType(.decimalPad)
                    .focused($focus, equals: .amount)
                    .disabled(model.checking)
                    .accessibilityIdentifier("send.amount")
                Text(model.symbol).font(.mono(.title3)).foregroundStyle(Palette.muted)
            }
            Hairline()
            HStack {
                Text(model.aboutUsd ?? "In your wallet")
                    .font(.ui(.footnote)).foregroundStyle(Palette.muted)
                Spacer()
                Text(model.balanceText ?? (model.balanceFailed ? "not read" : "…"))
                    .font(.mono(.footnote)).foregroundStyle(Palette.text)
                    .accessibilityIdentifier("send.balance")
                if model.canMax {
                    Button("Max") { model.useMax() }
                        .buttonStyle(CutButtonStyle(.quiet))
                        .disabled(model.checking)
                        .accessibilityIdentifier("send.max")
                }
            }
            .frame(minHeight: 44)
        }

        VStack(alignment: .leading, spacing: 6) {
            Text("To").font(.ui(.subheadline)).foregroundStyle(Palette.muted)
            HStack(alignment: .top, spacing: 8) {
                TextField("0x…", text: $model.recipientText, axis: .vertical)
                    .font(.mono(.subheadline))
                    .lineLimit(1...3)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.asciiCapable)
                    .focused($focus, equals: .recipient)
                    .frame(minHeight: 44)
                    .disabled(model.checking)
                    .accessibilityIdentifier("send.recipient")
                Button("Paste") {
                    if let text = UIPasteboard.general.string { model.takeRecipient(text) }
                }
                .buttonStyle(CutButtonStyle(.quiet))
                .disabled(model.checking)
                .accessibilityIdentifier("send.paste")
            }
            Hairline()
            // Only after a pasted code that named no network (security.md L12).
            if let note = model.note {
                Text(note)
                    .font(.ui(.footnote)).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("send.note")
            }
        }

        if let problem = model.problem ?? model.walletMismatch {
            Text(problem)
                .font(.ui(.subheadline, weight: .medium))
                .foregroundStyle(Palette.magenta)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("send.problem")
        }

        Button {
            focus = nil
            Task { await model.review() }
        } label: {
            Text(model.checking ? "Checking…" : "Review").frame(maxWidth: .infinity)
        }
        .buttonStyle(CutButtonStyle(.primary))
        .disabled(!model.canReview)
        .accessibilityIdentifier("send.review")

        Text("The app sends ETH and USDC on Base.")
            .font(.ui(.footnote)).foregroundStyle(Palette.muted)
    }
}

// MARK: - Review, confirm, result

private struct SendReview: View {
    let model: SendModel
    let executor: SendExecutor
    let close: () -> Void

    var body: some View {
        switch executor.phase {
        case .ready:
            summary
            Text("A send cannot be undone. Check the address.")
                .font(.ui(.subheadline, weight: .semibold)).foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                // Busy from this instant, before the task runs: see `SendExecutor.claim`.
                if executor.claim() { Task { await executor.run() } }
            } label: {
                Label("Confirm with Face ID", systemImage: "faceid").frame(maxWidth: .infinity)
            }
            .buttonStyle(CutButtonStyle(.primary))
            .accessibilityIdentifier("send.confirm")
            Button("Change it") { model.backToEntry() }
                .buttonStyle(CutButtonStyle(.quiet))
                .accessibilityIdentifier("send.change")
        case .working(let work):
            summary
            HStack(spacing: 10) {
                MosaicLoader(size: 20)
                Text(workText(work)).font(.ui(.subheadline)).foregroundStyle(Palette.muted)
            }
            .frame(minHeight: 44)
            .accessibilityIdentifier("send.working")
        case .done(let hash):
            done(hash)
        case .failed(let failure):
            failed(failure)
        }
    }

    private var summary: some View {
        let reading = executor.reading
        return VStack(spacing: 0) {
            row("You send", reading.amountLine, id: "send.review.amount")
            Hairline()
            VStack(alignment: .leading, spacing: 6) {
                Text("To").font(.ui(.subheadline)).foregroundStyle(Palette.muted)
                Text(SendFormat.grouped(reading.recipient))
                    .font(.mono(.body)).foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .accessibilityLabel(reading.recipient)
                    .accessibilityIdentifier("send.review.recipient")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 10)
            Hairline()
            HStack(alignment: .center, spacing: 6) {
                Text("Network").font(.ui(.subheadline)).foregroundStyle(Palette.muted)
                Spacer(minLength: 12)
                ChainLogo(chainId: PinnedBase.chainId, size: 16)
                Text("Base").font(.mono(.body)).foregroundStyle(Palette.text)
            }
            .padding(.vertical, 10)
            .accessibilityElement(children: .combine)
            Hairline()
            row("Network fee", "Paid in ETH")
        }
    }

    private func row(_ label: String, _ value: String, id: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).font(.ui(.subheadline)).foregroundStyle(Palette.muted)
            Spacer(minLength: 12)
            Text(value).font(.mono(.body)).foregroundStyle(Palette.text).multilineTextAlignment(.trailing)
                .accessibilityIdentifier(id ?? "")
        }
        .padding(.vertical, 10)
    }

    private func workText(_ work: SendExecutor.Work) -> String {
        switch work {
        case .checking: return "Reading your balance"
        case .authorizing: return "Waiting for Face ID"
        case .sending: return "Sending from your wallet"
        case .waiting: return "Waiting for Base to confirm"
        }
    }

    private func done(_ hash: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Sent").font(.display(34)).foregroundStyle(Palette.text)
                .accessibilityAddTraits(.isHeader)
            Text("\(executor.reading.amountLine) to \(WalletAddress.short(executor.reading.recipient)).")
                .font(.ui(.body)).foregroundStyle(Palette.text)
            if let link = EvmRPC.basescan(tx: hash) {
                Link(destination: link) { Label("See it on basescan", systemImage: "arrow.up.right.square") }
                    .font(.ui(.subheadline))
            }
            Button { close() } label: { Text("Close").frame(maxWidth: .infinity) }
                .buttonStyle(CutButtonStyle(.secondary))
                .accessibilityIdentifier("send.close")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("send.done")
    }

    private func failed(_ failure: SendFailure) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(failure.what).font(.ui(.title3, weight: .semibold)).foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
            Text(failure.money).font(.ui(.body)).foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("send.money")
            if let detail = failure.detail {
                Text(detail).font(.ui(.footnote)).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let link = failure.hashLink {
                Link("See it on basescan", destination: link).font(.ui(.subheadline))
            }
            if let link = failure.walletLink {
                Link("See your wallet on basescan", destination: link).font(.ui(.subheadline))
            }
            if failure.canRetry {
                Button { executor.tryAgain() } label: { Text("Try again").frame(maxWidth: .infinity) }
                    .buttonStyle(CutButtonStyle(.primary))
            } else if !executor.handedToSigner {
                Button { model.backToEntry() } label: { Text("Change it").frame(maxWidth: .infinity) }
                    .buttonStyle(CutButtonStyle(.primary))
            }
            Button { close() } label: { Text("Close").frame(maxWidth: .infinity) }
                .buttonStyle(CutButtonStyle(.secondary))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("send.failed")
    }
}

enum SendFormat {
    /// An address in groups of four after the 0x, so two can be compared by eye.
    static func grouped(_ address: String) -> String {
        guard address.count == 42 else { return address }
        let body = Array(address.dropFirst(2))
        let groups = stride(from: 0, to: body.count, by: 4).map { String(body[$0..<min($0 + 4, body.count)]) }
        return "0x " + groups.joined(separator: " ")
    }
}
#endif
