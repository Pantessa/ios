#if DEBUG
// Wallet tab: compiled into Debug builds only and shown only while `Features.wallet`
// is on, like the wallet's other screens. A Release build has no Wallet tab.
import Observation
import SwiftUI
import UIKit

// Wallet tab (2026-12-01): what the wallet holds, and the two things a person does
// with it: send and receive. At rest: the total, Send and Receive, the holdings.
// Small balances and the activity list are each one tap away.

// MARK: - The store

@MainActor @Observable
final class WalletStore {
    private(set) var view: WalletView?
    private(set) var main: [WalletHoldingRow] = []
    private(set) var small: [WalletHoldingRow] = []
    private(set) var loading = false
    private(set) var failed = false
    private(set) var updated: Date?

    /// A read newer than this is not repeated when the tab comes back on screen.
    static let restFor: TimeInterval = 30

    @ObservationIgnored private let reader: WalletViewReading
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var address: String?

    init(reader: WalletViewReading = APIClient.shared, now: @escaping () -> Date = Date.init) {
        self.reader = reader
        self.now = now
    }

    /// Reads the wallet. `fresh` skips both this store's rest and the site's cache.
    func load(_ address: String, fresh: Bool = false) async {
        if self.address?.lowercased() != address.lowercased() {
            // Another wallet: never show one wallet's money under another's address.
            self.address = address
            view = nil
            main = []
            small = []
            updated = nil
            failed = false
        } else if !fresh, let updated, now().timeIntervalSince(updated) < Self.restFor {
            return
        }
        loading = true
        defer { loading = false }
        do {
            let read = try await reader.walletView(address: address, fresh: fresh)
            // An answer for a different address (or for a wallet the tab has left) is dropped.
            guard read.address.lowercased() == address.lowercased(), self.address?.lowercased() == address.lowercased() else {
                if self.address?.lowercased() == address.lowercased() { failed = true }
                return
            }
            let rows = WalletHoldingRows.split(read)
            view = read
            main = rows.main
            small = rows.small
            updated = now()
            failed = false
        } catch is CancellationError {
            return
        } catch {
            failed = true
        }
    }

    /// Every holding of one token, across chains, richest first ("ETH" → Base and Ethereum).
    func holdings(of symbol: String) -> [WalletHoldingRow] {
        let wanted = symbol.uppercased()
        return (main + small).filter { $0.symbol.uppercased() == wanted }
    }

    /// After a send: read now, and once more when the site's own index has caught up.
    func loadAfterSend(_ address: String, sleep: (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) async {
        await load(address, fresh: true)
        guard (try? await sleep(.seconds(9))) != nil else { return }
        await load(address, fresh: true)
    }
}

// MARK: - The tab

struct WalletTabView: View {
    @Environment(Account.self) private var account
    @Environment(AppWallet.self) private var wallet: AppWallet?
    @Environment(\.scenePhase) private var scenePhase

    /// The app's one read of the wallet (made in `RootView` while the switch is on).
    @Environment(WalletStore.self) private var store
    @State private var send: SendPresentation?
    @State private var showReceive = WalletDebug.screen == "receive"
    @State private var showActivity = WalletDebug.screen == "activity"
    @State private var showSmall = false
    @State private var showLogIn = false
    @State private var showWalletLogIn = false
    @State private var copied = false

    private struct SendPresentation: Identifiable {
        let id = UUID()
        let model: SendModel
    }

    private struct LoadKey: Equatable {
        let address: String?
        let active: Bool
    }

    private var standing: WalletStanding {
        wallet.map { .of($0.state, mfaEnrolled: $0.mfaEnrolled) } ?? .logInToSign
    }

    /// The wallet on this iPhone, or (signed out of it) the account's own address, read-only.
    private var address: String? { wallet?.address ?? account.address }
    private var mismatch: String? { WalletMatch.mismatch(account: account.address, wallet: wallet?.address) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let address {
                        content(address)
                    } else if standing == .opening {
                        MosaicLoader(size: 44).frame(maxWidth: .infinity, minHeight: 200)
                    } else {
                        door
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(Palette.background)
            .screenTitle("Wallet")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { AccountButton() }
                ToolbarItem(placement: .topBarTrailing) { AskButton() }
            }
            .refreshable {
                if let address { await store.load(address, fresh: true) }
            }
            .navigationDestination(isPresented: $showReceive) {
                if let address { ReceiveView(address: address) }
            }
            .navigationDestination(isPresented: $showActivity) {
                WalletActivityScreen(store: store)
            }
            .sheet(item: $send) { presentation in
                SendSheet(model: presentation.model) {
                    if let address { Task { await store.loadAfterSend(address) } }
                }
                .tint(Palette.violet)
            }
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
            // The wallet came back: the log-in sheet has done its job.
            .onChange(of: wallet?.address) { _, ready in
                if ready != nil { showWalletLogIn = false }
            }
            // `-sendDemo <state>`: the send sheet from fixtures, nothing sent.
            .task {
                if let state = DebugLaunch.sendDemo { send = SendPresentation(model: await SendDemo.model(state)) }
            }
        }
        // On the stack, not the list: the read also runs while Receive or Activity is on top.
        .task(id: LoadKey(address: address, active: scenePhase == .active)) {
            guard scenePhase == .active, let address else { return }
            await store.load(address)
        }
    }

    // MARK: Signed out

    private var door: some View {
        VStack(alignment: .leading, spacing: 16) {
            TileStrip(count: 4, size: 12)
            Text("Your wallet")
                .font(.display(30))
                .foregroundStyle(Palette.text)
                .accessibilityAddTraits(.isHeader)
            Text(AccountFlow.walletPromise)
                .font(.ui(.body))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            Button { showLogIn = true } label: {
                Text("Create an account or log in").frame(maxWidth: .infinity)
            }
            .buttonStyle(CutButtonStyle(.primary))
            .accessibilityIdentifier("wallet-tab-log-in")
        }
        .padding(.top, 12)
    }

    // MARK: A wallet

    @ViewBuilder
    private func content(_ address: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(total)
                .font(.mono(.largeTitle))
                .monospacedDigit()
                .foregroundStyle(Palette.text)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .accessibilityLabel("Total \(total)")
                .accessibilityIdentifier("wallet-tab-total")
            HStack(spacing: 0) {
                Text(WalletAddress.short(address))
                    .font(.mono(.footnote))
                    .foregroundStyle(Palette.muted)
                    .accessibilityIdentifier("wallet-tab-address")
                Button {
                    UIPasteboard.general.string = address
                    Haptics.tap()
                    copied = true
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        copied = false
                    }
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(copied ? Palette.up : Palette.violet)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(copied ? "Copied" : "Copy wallet address")
                .accessibilityIdentifier("wallet-tab-copy")
            }
        }

        HStack(spacing: 10) {
            Button { tapSend() } label: {
                Text(sendTitle).frame(maxWidth: .infinity)
            }
            .buttonStyle(CutButtonStyle(.primary))
            .disabled(!sendEnabled)
            .accessibilityIdentifier("wallet-tab-send")
            Button { showReceive = true } label: {
                Text("Receive").frame(maxWidth: .infinity)
            }
            .buttonStyle(CutButtonStyle(.secondary))
            .accessibilityIdentifier("wallet-tab-receive")
        }

        if let note {
            Text(note)
                .font(.ui(.footnote))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("wallet-tab-note")
        }

        holdings

        if store.view != nil {
            VStack(spacing: 0) {
                Hairline()
                Button { showActivity = true } label: {
                    HStack {
                        Text("Activity").font(.ui(.body)).foregroundStyle(Palette.text)
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Palette.muted)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("wallet-tab-activity")
                Hairline()
            }
        }
    }

    private var total: String {
        guard let view = store.view else { return "$–" }
        return WalletBalanceText.usd(view.totalUsd)
    }

    @ViewBuilder
    private var holdings: some View {
        if let view = store.view {
            if store.failed {
                Text("Could not refresh. Pull down to try again.")
                    .font(.ui(.footnote)).foregroundStyle(Palette.muted)
            }
            if store.main.isEmpty && store.small.isEmpty {
                Text("Nothing here yet. Use Receive to add ETH or USDC on Base.")
                    .font(.ui(.body)).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("wallet-tab-empty")
            } else {
                VStack(spacing: 0) {
                    ForEach(store.main) { row in
                        HoldingRowView(row: row)
                        Hairline()
                    }
                    if showSmall {
                        ForEach(store.small) { row in
                            HoldingRowView(row: row)
                            Hairline()
                        }
                    }
                }
                if !store.small.isEmpty {
                    Button(showSmall ? "Hide small balances" : "Small balances (\(store.small.count))") {
                        showSmall.toggle()
                    }
                    .buttonStyle(CutButtonStyle(.quiet, flush: true))
                    .accessibilityIdentifier("wallet-tab-small")
                }
            }
            if !view.failedChains.isEmpty {
                Text("Not read just now: \(view.failedChains.prefix(8).map(WalletSymbol.chain).joined(separator: ", ")). Pull down to try again.")
                    .font(.ui(.footnote)).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else if store.failed {
            VStack(alignment: .leading, spacing: 10) {
                Text("Could not read your balances. Check your connection, then try again.")
                    .font(.ui(.body)).foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Try again") {
                    if let address { Task { await store.load(address, fresh: true) } }
                }
                .buttonStyle(CutButtonStyle(.quiet, flush: true))
            }
            .accessibilityIdentifier("wallet-tab-failed")
        } else {
            MosaicLoader(size: 32).frame(maxWidth: .infinity, minHeight: 120)
        }
    }

    // MARK: Send

    private var sendTitle: String {
        if case .logInToSign = standing { return "Log in to send" }
        return "Send"
    }

    private var sendEnabled: Bool {
        if mismatch != nil { return false }
        switch standing {
        case .readyToSign, .logInToSign: return true
        case .opening, .needsSecondStep: return false
        }
    }

    /// The one sentence under the buttons, only when Send is not simply available.
    private var note: String? {
        if let mismatch { return mismatch }
        switch standing {
        case .needsSecondStep: return WalletStanding.secondStepSentence
        case .logInToSign where account.isConnected: return "This iPhone can read this wallet. Log in to your wallet to send from it."
        default: return nil
        }
    }

    private func tapSend() {
        guard mismatch == nil else { return }
        switch standing {
        case .readyToSign:
            guard let wallet else { return }
            let prices = store.view.map(WalletHoldingRows.sendPrices) ?? [:]
            send = SendPresentation(model: SendModel(usd: prices, signer: { wallet.signer }))
        case .logInToSign:
            if account.isConnected { showWalletLogIn = true } else { showLogIn = true }
        case .opening, .needsSecondStep:
            break
        }
    }
}

private struct HoldingRowView: View {
    let row: WalletHoldingRow

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.symbol).font(.ui(.body, weight: .semibold)).foregroundStyle(Palette.text)
                HStack(spacing: 5) {
                    ChainLogo(chainId: row.chainId, size: 14)
                    Text(row.chain).font(.ui(.footnote)).foregroundStyle(Palette.muted)
                }
            }
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 2) {
                Text(row.amount).font(.mono(.body)).monospacedDigit().foregroundStyle(Palette.text)
                if let value = row.valueUsd {
                    Text(WalletBalanceText.usd(value)).font(.mono(.footnote)).monospacedDigit().foregroundStyle(Palette.muted)
                }
            }
        }
        .frame(minHeight: 56)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("wallet-row-\(row.symbol)-\(row.chainId)")
    }
}

// MARK: - Activity

struct WalletActivityScreen: View {
    /// The tab's own store, so the list follows the newest read.
    let store: WalletStore

    private var activity: [WalletActivity] { store.view?.activity ?? [] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if store.view == nil {
                    MosaicLoader(size: 32).frame(maxWidth: .infinity, minHeight: 120)
                } else if activity.isEmpty {
                    Text("Nothing yet.")
                        .font(.ui(.body)).foregroundStyle(Palette.muted)
                        .padding(.top, 12)
                        .accessibilityIdentifier("wallet-activity-empty")
                } else {
                    ForEach(activity) { item in
                        if let link = item.link {
                            Link(destination: link) { ActivityRowView(item: item, linked: true) }
                                .buttonStyle(.plain)
                        } else {
                            ActivityRowView(item: item, linked: false)
                        }
                        Hairline()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Palette.background)
        .navigationTitle("Activity")
        .navigationBarTitleDisplayMode(.inline)
    }
}

enum WalletActivityText {
    /// "Received 10 USDG", "Sent 5 USDC", "Moved 1 ETH". A token whose name does not read
    /// as a ticker is "a token": its own words are never shown.
    static func title(_ item: WalletActivity) -> String {
        let verb: String = switch item.direction {
        case "in": "Received"
        case "out": "Sent"
        default: "Moved"
        }
        let amount = item.amount.unicodeScalars.allSatisfy({ StrictASCII.isDigit($0) || $0 == "." || $0 == "," }) ? item.amount : ""
        guard let symbol = WalletSymbol.clean(item.asset) else { return "\(verb) a token" }
        return amount.isEmpty ? "\(verb) \(symbol)" : "\(verb) \(amount) \(symbol)"
    }

    /// "From 0x2fb9…e574 · Base · Nov 17"
    static func detail(_ item: WalletActivity) -> String {
        var parts: [String] = []
        if let other = item.counterpartyShown {
            parts.append(item.direction == "in" ? "From \(other)" : (item.direction == "out" ? "To \(other)" : other))
        }
        parts.append(WalletSymbol.chain(item.chain))
        if item.timestamp > 0 {
            let date = Date(timeIntervalSince1970: TimeInterval(item.timestamp))
            parts.append(date.formatted(Date.FormatStyle(locale: Locale(identifier: "en_US"), timeZone: .current).month(.abbreviated).day()))
        }
        return parts.joined(separator: " · ")
    }
}

private struct ActivityRowView: View {
    let item: WalletActivity
    let linked: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: item.direction == "in" ? "arrow.down.left" : (item.direction == "out" ? "arrow.up.right" : "arrow.left.arrow.right"))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Palette.muted)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(WalletActivityText.title(item)).font(.ui(.body)).foregroundStyle(Palette.text)
                Text(WalletActivityText.detail(item)).font(.mono(.caption)).foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 8)
            if linked {
                Image(systemName: "arrow.up.right").font(.footnote).foregroundStyle(Palette.muted)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 56)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Debug stand-ins (they talk to nothing)

extension WalletDebug {
    /// `-walletBalances sample|empty|error`: the tab's read without the network.
    @MainActor
    static func store() -> WalletStore {
        switch DebugLaunch.walletBalances {
        case "sample": return WalletStore(reader: SampleWalletView(mode: .sample))
        case "empty": return WalletStore(reader: SampleWalletView(mode: .empty))
        case "error": return WalletStore(reader: SampleWalletView(mode: .error))
        default: return WalletStore()
        }
    }
}

struct SampleWalletView: WalletViewReading {
    enum Mode { case sample, empty, error }
    let mode: Mode

    func walletView(address: String, fresh: Bool) async throws -> WalletView {
        switch mode {
        case .error: throw APIError.offline
        case .empty: return WalletView(address: address, totalUsd: 0, chains: [WalletViewChain(id: 8453, name: "Base", holdings: [])])
        case .sample: return Self.sample(address)
        }
    }

    /// Made-up numbers in the shape of the site's answer.
    static func sample(_ address: String) -> WalletView {
        let zero = "0x0000000000000000000000000000000000000000"
        return WalletView(
            address: address, totalUsd: 56.37,
            chains: [
                WalletViewChain(id: 8453, name: "Base", holdings: [
                    WalletHolding(symbol: "ETH", address: zero, balance: "0.004213", priceUsd: 1709.9, valueUsd: 7.2, native: true),
                    WalletHolding(symbol: "USDC", address: PinnedBase.usdc, balance: "12.5", priceUsd: 1, valueUsd: 12.5, native: nil),
                    WalletHolding(symbol: "UNI", address: "0xc3de830ea07524a0761646a6a4e4be0e114a3c83", balance: "0.000911954998260387", priceUsd: 4.95, valueUsd: 0, native: nil),
                ]),
                WalletViewChain(id: 1, name: "Ethereum", holdings: [
                    WalletHolding(symbol: "ETH", address: zero, balance: "0.02109036198732631", priceUsd: 1709.9, valueUsd: 36.06, native: true),
                ]),
                WalletViewChain(id: 4663, name: "Robinhood Chain", holdings: [
                    WalletHolding(symbol: "AAPL", address: "0xaf3d76f1834a1d425780943c99ea8a608f8a93f9", balance: "0.001783566522690647", priceUsd: 352.66, valueUsd: 0.61, native: nil),
                ]),
            ],
            activity: [
                WalletActivity(hash: "0x" + String(repeating: "1a", count: 32), chain: "Base", direction: "in", asset: "USDC", amount: "12.5",
                               counterparty: "0x2fb9…e574", timestamp: 1_795_121_628, explorerUrl: "https://basescan.org/tx/0x" + String(repeating: "1a", count: 32)),
                WalletActivity(hash: "0x" + String(repeating: "2b", count: 32), chain: "Base", direction: "out", asset: "ETH", amount: "0.001",
                               counterparty: "0xcaf6…5cb2", timestamp: 1_795_114_653, explorerUrl: "https://basescan.org/tx/0x" + String(repeating: "2b", count: 32)),
                WalletActivity(hash: "0x" + String(repeating: "3c", count: 32), chain: "Ethereum", direction: "in", asset: "claim at example.com", amount: "1000",
                               counterparty: "0x9d41…77aa", timestamp: 1_794_932_810, explorerUrl: nil),
            ])
    }
}
#endif
