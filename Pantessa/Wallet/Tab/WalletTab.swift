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
    /// Sends this iPhone made that the site's activity read does not list yet, newest first.
    private(set) var sent: [WalletActivity] = []

    /// A read newer than this is not repeated when the tab comes back on screen.
    static let restFor: TimeInterval = 30

    @ObservationIgnored private let reader: WalletViewReading
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var address: String?
    /// The read in flight, so the tab and the keeper never ask the site twice at once.
    @ObservationIgnored private var reading: (address: String, id: UUID)?
    @ObservationIgnored private var source: (@MainActor () -> String?)?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init(reader: WalletViewReading = APIClient.shared, now: @escaping () -> Date = Date.init) {
        self.reader = reader
        self.now = now
    }

    /// Reads the wallet. `fresh` skips both this store's rest and the site's cache.
    func load(_ address: String, fresh: Bool = false) async {
        if self.address?.lowercased() != address.lowercased() {
            // Another wallet: never show one wallet's money under another's address.
            clear()
            self.address = address
        } else if !fresh {
            if let updated, now().timeIntervalSince(updated) < Self.restFor { return }
            // The same read is already on its way.
            if reading?.address.lowercased() == address.lowercased() { return }
        }
        let id = UUID()
        reading = (address, id)
        loading = true
        defer {
            if reading?.id == id {
                reading = nil
                loading = false
            }
        }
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
            sent = WalletSent.waiting(sent, read: read.activity, now: now())
        } catch is CancellationError {
            return
        } catch {
            if self.address?.lowercased() == address.lowercased() { failed = true }
        }
    }

    /// No wallet any more (signed out everywhere): nothing of the last one stays in memory.
    func clear() {
        address = nil
        reading = nil
        loading = false
        view = nil
        main = []
        small = []
        updated = nil
        failed = false
        sent = []
    }

    /// Every holding of one token, across chains, richest first ("ETH" → Base and Ethereum).
    func holdings(of symbol: String) -> [WalletHoldingRow] {
        let wanted = symbol.uppercased()
        return (main + small).filter { $0.symbol.uppercased() == wanted }
    }

    /// One holding by its row id, or nil when the wallet no longer has it.
    func holding(_ id: String) -> WalletHoldingRow? {
        (main + small).first { $0.id == id }
    }

    /// After a send: read now, and once more when the site's own index has caught up.
    func loadAfterSend(_ address: String, sleep: (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) async {
        await load(address, fresh: true)
        guard (try? await sleep(.seconds(9))) != nil else { return }
        await load(address, fresh: true)
    }

    // MARK: A send this iPhone just made

    /// The activity list: this iPhone's own sends the site has not listed yet, then the site's.
    var activity: [WalletActivity] { sent + (view?.activity ?? []) }

    /// A send from `wallet` confirmed on Base. The tab shows it at once; the row leaves when
    /// the site's activity read lists the same transaction. Kept in memory only.
    func noteSent(from wallet: String, hash: String, symbol: String, amount: String, to recipient: String) {
        guard address?.lowercased() == wallet.lowercased(),
              let item = WalletSent.item(hash: hash, symbol: symbol, amount: amount, to: recipient, at: now()) else { return }
        sent = WalletSent.waiting([item] + sent, read: view?.activity ?? [], now: now())
    }

    // MARK: Kept for the whole app

    /// The store follows `source` (the wallet's address, or nil) from now on: it reads when
    /// an address appears or changes and when the app comes back to the front, and forgets
    /// everything when the address goes. The Wallet tab need not be open: the chart reads
    /// `holdings(of:)` too. Reads keep to `restFor`, so this never polls.
    func keep(address source: @escaping @MainActor () -> String?, center: NotificationCenter = .default) {
        self.source = source
        observers.forEach(center.removeObserver)
        // `account.address` lives in UserDefaults, which Observation does not see.
        observers = [UIApplication.didBecomeActiveNotification, UserDefaults.didChangeNotification].map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let active = note.name == UIApplication.didBecomeActiveNotification
                MainActor.assumeIsolated { self?.follow(reread: active) }
            }
        }
        follow(reread: true)
    }

    private func follow(reread: Bool) {
        guard let source else { return }
        let found = withObservationTracking { source() } onChange: { [weak self] in
            Task { @MainActor in self?.follow(reread: false) }
        }
        guard let found else {
            if address != nil { clear() }
            return
        }
        // A settings write is not a reason to read again; a new address or the app coming back is.
        guard reread || found.lowercased() != address?.lowercased() else { return }
        Task { await load(found) }
    }
}

/// This iPhone's own sends, shown until the site lists them (pure).
enum WalletSent {
    /// A send the site never lists is dropped after this long.
    static let keepFor: TimeInterval = 3600
    static let most = 5

    /// The row for a send that confirmed, in the shape of the site's own activity. Nil unless
    /// the hash is a transaction hash, the token one the app sends and the recipient an address.
    static func item(hash: String, symbol: String, amount: String, to recipient: String, at: Date) -> WalletActivity? {
        guard let body = StrictASCII.hexBody(hash), body.utf8.count == 64, let token = PinnedBase.token(symbol),
              let whole = StrictASCII.address(recipient),
              !amount.isEmpty, amount.unicodeScalars.allSatisfy({ StrictASCII.isDigit($0) || $0 == "." }) else { return nil }
        return WalletActivity(hash: "0x" + body, chain: "Base", direction: "out", asset: token.symbol, amount: amount,
                              counterparty: whole, timestamp: Int(at.timeIntervalSince1970), explorerUrl: nil)
    }

    /// What is still waiting: not yet in the site's list (by hash, any case), not too old.
    static func waiting(_ sent: [WalletActivity], read: [WalletActivity], now: Date) -> [WalletActivity] {
        let listed = Set(read.map { $0.hash.lowercased() })
        var seen = Set<String>()
        return Array(sent.filter { item in
            let hash = item.hash.lowercased()
            return !listed.contains(hash) && now.timeIntervalSince1970 - TimeInterval(item.timestamp) < keepFor && seen.insert(hash).inserted
        }.prefix(most))
    }
}

// MARK: - The tab

struct WalletTabView: View {
    @Environment(Account.self) private var account
    @Environment(AppWallet.self) private var wallet: AppWallet?
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase

    /// The app's one read of the wallet (made in `RootView`).
    @Environment(WalletStore.self) private var store
    @State private var send: SendPresentation?
    /// The send sheet last opened, kept past its closing so a confirmed send is never missed.
    @State private var lastSend: SendPresentation?
    /// The presentation whose confirmed send was already noted.
    @State private var notedSend: UUID?
    @State private var trade: TradePresentation?
    @State private var showReceive = WalletDebug.screen == "receive"
    @State private var showActivity = WalletDebug.screen == "activity"
    /// Apps (2026-12-08): what this wallet holds in Aave, CoW Swap, Uniswap and the rest.
    /// It reads; nothing in it signs.
    @State private var showApps = false
    @State private var apps = AppsStore.shared
    /// Squad ios-plan: what the phone can do with a holding through an app. It reads.
    @State private var moves = MovesStore.shared
    /// The holding whose page is open.
    @State private var holding: WalletHoldingRow?
    /// A holding the router asked for before the first read landed.
    @State private var wanted: String?
    @State private var showSmall = false
    @State private var showLogIn = false
    @State private var showWalletLogIn = false
    @State private var copied = false

    private struct SendPresentation: Identifiable {
        let id = UUID()
        let model: SendModel
    }

    private struct TradePresentation: Identifiable {
        let id = UUID()
        let model: TradeModel
    }

    private struct LoadKey: Equatable {
        let address: String?
        let active: Bool
    }

    private var standing: WalletStanding {
        wallet.map { .of($0.state, mfaEnrolled: $0.mfaEnrolled) } ?? .logInToSign
    }

    /// The wallet on this iPhone, or (signed out of it) the account's own address, read-only.
    /// This is the address whose balances are READ. It is never shown as a place to send
    /// money to: that is `ownAddress`.
    private var address: String? { wallet?.address ?? account.address }
    /// The address this iPhone may call "your wallet": shown, copied and offered in Receive.
    /// Nil on a phone that was paired or signed in on the web and has no wallet session,
    /// where `account.address` is only what the site named (security M3, 2026-12-01).
    private var ownAddress: String? {
        WalletOwnAddress.of(wallet: wallet?.address, account: account.address, method: account.method)
    }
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
                ToolbarItem(placement: .topBarLeading) { MenuButton() }
                ToolbarItem(placement: .topBarTrailing) { AskButton() }
            }
            .refreshable {
                if let address { await store.load(address, fresh: true) }
            }
            .navigationDestination(isPresented: $showReceive) {
                // Never a QR for an address this iPhone cannot sign for.
                if let ownAddress { ReceiveView(address: ownAddress) } else { receiveNeedsWallet }
            }
            .navigationDestination(isPresented: $showActivity) {
                WalletActivityScreen(store: store, wallet: address, readReceipts: { moves.receipts(for: $0) })
            }
            .navigationDestination(isPresented: $showApps) {
                // Apps slice 2: Uniswap's page opens the same trade sheet the wallet's rows do,
                // through `start`, on "Buy ETH with USDC".
                if let address { AppsScreen(store: apps, address: address, swap: { start(.swap("USDC")) }) }
            }
            .navigationDestination(item: $holding) { row in
                WalletHoldingScreen(
                    row: store.holding(row.id) ?? row, sendTitle: sendTitle, canAct: sendEnabled, note: note,
                    send: { start(.send(row.symbol)) },
                    swap: { start(.swap(row.symbol)) },
                    chart: { router.openChart($0) },
                    moves: moves.moves(forHolding: row.id, in: store.view, address: address))
            }
        }
        .sheet(item: $send, onDismiss: {
            // The certain moment: the sheet has closed. Whatever it confirmed is noted now.
            if let lastSend { sent(lastSend) }
            lastSend = nil
        }) { presentation in
            SendSheet(model: presentation.model)
                .tint(Palette.violet)
        }
        // The early moment: the send confirmed while the sheet is still up, so the tab is
        // already right when it closes. Watched on the model the tab made, not through the
        // sheet's `onSent`: in the simulator (demo send, 2026-12-01) that callback did not
        // reach the tab, and this watch itself missed one run in three, which is why the
        // sheet's closing above is what the tab relies on. Cause not found; see the lane file.
        .onChange(of: send?.model.executor?.phase) { _, phase in
            if case .done = phase, let send { sent(send) }
        }
        .sheet(item: $trade, onDismiss: {
            // A swap may have moved both balances.
            if let address { Task { await store.load(address, fresh: true) } }
        }) { presentation in
            TradeSheet(model: presentation.model)
                .task { await presentation.model.keepPriceFresh() }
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
        #if DEBUG
        // `-sendDemo <state>`: the send sheet from fixtures, nothing sent.
        .task {
            if let state = DebugLaunch.sendDemo { present(await SendDemo.model(state)) }
        }
        // `-walletPlace <place>`: the router is asked exactly as another screen would ask it.
        .task {
            guard let place = DebugLaunch.walletPlace else { return }
            // Not in the app's first instant: the stand-in wallet says who it is first, as
            // a wallet has long done by the time a person can ask for anything.
            for _ in 0..<30 where wallet?.address == nil && DebugLaunch.walletPreview != "signedout" {
                try? await Task.sleep(for: .milliseconds(100))
            }
            router.openWallet(place)
        }
        #endif
        // On the stack, not the list: the read also runs while Receive or Activity is on top.
        .task(id: LoadKey(address: address, active: scenePhase == .active)) {
            guard scenePhase == .active, let address else { return }
            await store.load(address)
            #if DEBUG
            if DebugLaunch.walletSent { WalletDebug.noteSampleSend(store, from: address) }
            #endif
        }
        // Another screen asked for a place here (`AppRouter.openWallet`).
        .onChange(of: router.wallet, initial: true) { _, place in
            if let place { go(place) }
        }
        .onChange(of: standing) {
            if let place = router.wallet { go(place) }
        }
        .onChange(of: store.updated) { arrive() }
        // Squad ios-plan: this tab does NOT read what the wallet has in apps. Nothing on it
        // or on a holding's page needs that, and the read shows the wallet's address to both
        // Base nodes (security N10). The Apps screens read it when a person opens them.
        // The wallet no longer has the holding on screen (all of it was sent): back to the list.
        .onChange(of: store.main + store.small) { _, rows in
            if let open = holding, store.view != nil, !rows.contains(where: { $0.id == open.id }) { holding = nil }
        }
    }

    // MARK: Places (the router)

    /// Shows a place and clears the request. Nothing here signs or sends: `.send` opens the
    /// same form the Send button opens, behind the same log-in.
    private func go(_ place: WalletPlace) {
        // The wallet is still opening: the request waits until it has said who it is
        // (Receive must know whether there is an address this iPhone can sign for).
        if standing == .opening { return }
        router.wallet = nil
        // Signed out: the door is all there is.
        guard address != nil else { return }
        switch place {
        case .receive:
            leave()
            receive()
        case .activity:
            leave()
            showActivity = true
        case .apps:
            leave()
            showApps = true
        case .send(let symbol):
            leave()
            start(.send(symbol))
        case .holding(let id):
            leave()
            wanted = id
            arrive()
        }
    }

    /// Back to the tab's own list, so one page is open at a time.
    private func leave() {
        showReceive = false
        showActivity = false
        showApps = false
        holding = nil
        wanted = nil
    }

    /// Opens the holding the router asked for once the read has it. A holding the wallet
    /// does not have opens nothing.
    private func arrive() {
        guard let id = wanted, store.view != nil else { return }
        wanted = nil
        guard let row = store.holding(id) else { return }
        if store.small.contains(row) { showSmall = true }
        holding = row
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

    /// Read, and nothing in it.
    private var isEmpty: Bool { store.view != nil && store.main.isEmpty && store.small.isEmpty }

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
            // The address and its copy button only for a wallet this iPhone can sign for.
            if let ownAddress {
                HStack(spacing: 0) {
                    Text(WalletAddress.short(ownAddress))
                        .font(.mono(.footnote))
                        .foregroundStyle(Palette.muted)
                        .accessibilityIdentifier("wallet-tab-address")
                    Button {
                        UIPasteboard.general.string = ownAddress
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
        }

        if isEmpty {
            // Nothing to send yet: the one thing to do is Receive.
            empty
        } else {
            HStack(spacing: 10) {
                Button { start(.send(nil)) } label: {
                    Text(sendTitle).frame(maxWidth: .infinity)
                }
                .buttonStyle(CutButtonStyle(.primary))
                .disabled(!sendEnabled)
                .accessibilityIdentifier("wallet-tab-send")
                Button { receive() } label: {
                    Text("Receive").frame(maxWidth: .infinity)
                }
                .buttonStyle(CutButtonStyle(.secondary))
                .accessibilityIdentifier("wallet-tab-receive")
            }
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
                // Apps: one row. The marks of the apps that are on say what is behind it.
                Button { showApps = true } label: {
                    HStack(spacing: 8) {
                        Text("Apps").font(.ui(.body)).foregroundStyle(Palette.text)
                        Spacer()
                        ForEach(apps.on.prefix(4)) { app in
                            AppMark(app: app, size: 24)
                        }
                        Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Palette.muted)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Apps")
                .accessibilityIdentifier("wallet-tab-apps")
                Hairline()
                Button { showActivity = true } label: {
                    HStack(spacing: 8) {
                        Text("Activity").font(.ui(.body)).foregroundStyle(Palette.text)
                        Spacer()
                        // A send this iPhone just made, until the site's list has it.
                        if let latest = store.sent.first {
                            Text(WalletActivityText.title(latest))
                                .font(.ui(.footnote)).foregroundStyle(Palette.muted)
                                .lineLimit(1)
                                .accessibilityIdentifier("wallet-tab-sent")
                        }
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

    /// An empty wallet: how to fill it, and what the app can do with it once it is.
    private var empty: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(WalletEmptyText.title)
                .font(.display(26))
                .foregroundStyle(Palette.text)
                .accessibilityAddTraits(.isHeader)
            if ownAddress != nil {
                Text(WalletEmptyText.body)
                    .font(.ui(.body))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Button { receive() } label: {
                    Text("Receive").frame(maxWidth: .infinity)
                }
                .buttonStyle(CutButtonStyle(.primary))
                .accessibilityIdentifier("wallet-tab-receive")
            } else {
                // Not a wallet this iPhone can sign for: no "your address", no Receive.
                // The sentence under it (`note`) says why.
                Button { logIn() } label: {
                    Text(WalletOwnAddress.logInTitle).frame(maxWidth: .infinity)
                }
                .buttonStyle(CutButtonStyle(.primary))
                .accessibilityIdentifier("wallet-tab-wallet-log-in")
            }
        }
        .padding(.top, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("wallet-tab-empty")
    }

    // MARK: Receive

    /// Receive, for a wallet this iPhone can sign for. For any other address (a paired
    /// phone shows whatever wallet the site named) there is no QR: the person logs in first.
    private func receive() {
        if ownAddress != nil { showReceive = true } else { logIn() }
    }

    private func logIn() {
        if account.isConnected { showWalletLogIn = true } else { showLogIn = true }
    }

    /// What the Receive page shows if it is ever on screen without such a wallet.
    private var receiveNeedsWallet: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(WalletOwnAddress.receiveSentence)
                .font(.ui(.body))
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("receive-needs-wallet")
            Button { logIn() } label: {
                Text(WalletOwnAddress.logInTitle).frame(maxWidth: .infinity)
            }
            .buttonStyle(CutButtonStyle(.primary))
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.background)
        .navigationTitle("Receive")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var holdings: some View {
        if let view = store.view {
            if store.failed {
                Text("Could not refresh. Pull down to try again.")
                    .font(.ui(.footnote)).foregroundStyle(Palette.muted)
            }
            if !isEmpty {
                VStack(spacing: 0) {
                    ForEach(store.main) { row in
                        holdingButton(row)
                        Hairline()
                    }
                    if showSmall {
                        ForEach(store.small) { row in
                            holdingButton(row)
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

    /// A holding is a way in: its own page, with what can be done with it.
    private func holdingButton(_ row: WalletHoldingRow) -> some View {
        Button { holding = row } label: { HoldingRowView(row: row) }
            .buttonStyle(WalletRowButtonStyle())
            .accessibilityIdentifier("wallet-row-\(row.symbol)-\(row.chainId)")
            .accessibilityHint("Opens this holding")
    }

    // MARK: Send and swap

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
        case .logInToSign where account.isConnected:
            return ownAddress != nil ? WalletOwnAddress.sendSentence : WalletOwnAddress.readOnlySentence
        default: return nil
        }
    }

    private enum Act {
        /// The send form, on a token if one is named.
        case send(String?)
        /// The trade sheet, opened on selling this token for the other one of ETH and USDC
        /// (the sheet itself can then pick any pair the app swaps).
        case swap(String)
    }

    /// Opens a sheet that can lead to a signature. Every way in passes here: the wallet must
    /// match the account and be ready, or the person is asked to log in first. The sheets
    /// themselves are unchanged: review, then Face ID.
    private func start(_ act: Act) {
        guard mismatch == nil else { return }
        // A send in flight keeps its sheet: nothing replaces it (security note, 2026-12-01).
        guard send?.model.executor?.isBusy != true else { return }
        switch standing {
        case .readyToSign:
            guard let wallet else { return }
            switch act {
            case .send(let symbol):
                Task { present(await sendModel(symbol, wallet: wallet)) }
            case .swap(let symbol):
                Task { trade = TradePresentation(model: await tradeModel(selling: symbol, wallet: wallet)) }
            }
        case .logInToSign:
            logIn()
        case .opening, .needsSecondStep:
            break
        }
    }

    private func sendModel(_ symbol: String?, wallet: AppWallet) async -> SendModel {
        let model: SendModel
        #if DEBUG
        // `-sendDemo`: the form from fixtures, nothing sent (as Ask does).
        if DebugLaunch.sendDemo != nil {
            model = await SendDemo.model("entry")
        } else {
            let prices = store.view.map(WalletHoldingRows.sendPrices) ?? [:]
            model = SendModel(usd: prices, signer: { wallet.signer })
        }
        #else
        let prices = store.view.map(WalletHoldingRows.sendPrices) ?? [:]
        model = SendModel(usd: prices, signer: { wallet.signer })
        #endif
        if let symbol = symbol?.uppercased(), SendModel.symbols.contains(symbol) { model.symbol = symbol }
        return model
    }

    private func tradeModel(selling symbol: String, wallet: AppWallet) async -> TradeModel {
        // `-tradeDemo`: the sheet from fixtures, nothing sent. Otherwise exactly the model Ask makes.
        #if DEBUG
        let model = DebugLaunch.tradeDemo != nil
            ? await TradeDemo.model("entry")
            : TradeModel(symbol: "ETH", price: nil, canPickToken: true, signer: { wallet.signer })
        #else
        let model = TradeModel(symbol: "ETH", price: nil, canPickToken: true, signer: { wallet.signer })
        #endif
        model.side = symbol.uppercased() == "ETH" ? .sell : .buy
        return model
    }

    private func present(_ model: SendModel) {
        // A sheet being replaced is a sheet closing: note what it confirmed first.
        if let lastSend { sent(lastSend) }
        let presentation = SendPresentation(model: model)
        lastSend = presentation
        send = presentation
    }

    /// A send sheet's send confirmed: show it now, then read the balances again. Once per sheet.
    private func sent(_ presentation: SendPresentation) {
        guard let address, notedSend != presentation.id,
              case .done = presentation.model.executor?.phase else { return }
        notedSend = presentation.id
        store.noteSent(by: presentation.model, shown: address)
        Task { await store.loadAfterSend(address) }
    }
}

extension WalletStore {
    /// Notes the send a send sheet just confirmed. Only a send from the wallet this store
    /// shows is kept (the demo's signer is made up, so the demo counts as `shown`).
    func noteSent(by model: SendModel, shown address: String) {
        guard let executor = model.executor, case .done(let hash) = executor.phase else { return }
        let from = model.isDemo ? address : (model.signer?.address ?? "")
        noteSent(from: from, hash: hash, symbol: executor.reading.token.symbol,
                 amount: executor.reading.amountHuman, to: executor.reading.recipient)
    }
}

/// Which address this iPhone may present as "your wallet": show, copy, receive at (pure).
/// Security M3 (2026-12-01): `account.address` is whatever the site named for this phone's
/// token. After pairing with a code it can be anyone's wallet, and a `pantessa://pair` link
/// fills the code in. Reading its balances is harmless; a QR saying "send here" is not.
enum WalletOwnAddress {
    /// The wallet signed in on this iPhone; or, signed out of it, the account's address
    /// only when this phone's connection was made by that wallet's own signature here.
    static func of(wallet: String?, account: String?, method: ConnectMethod?) -> String? {
        if let wallet { return wallet }
        if method == .wallet, let account { return account }
        return nil
    }

    static let sendSentence = "This iPhone can read this wallet. Log in to your wallet to send from it."
    static let readOnlySentence = "This iPhone can read this wallet. Log in to your wallet to send or receive here."
    static let receiveSentence = "Log in to your wallet to receive here."
    static let logInTitle = "Log in to your wallet"
}

enum WalletEmptyText {
    static let title = "Nothing here yet."
    static let body = "Send ETH or USDC on Base to your address. The app can send and swap those two. Everything else moves on pantessa.com."
}

/// A list row that is a button: the whole row dims while pressed, nothing else is added.
struct WalletRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.55 : 1)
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
    }
}

// MARK: - Activity

struct WalletActivityScreen: View {
    /// The tab's own store, so the list follows the newest read.
    let store: WalletStore
    /// Squad ios-plan: this wallet's finished plans (`PlanLedger`), each a row. Read when
    /// the list comes on screen and again whenever a plan finishes.
    var wallet: String?
    var readReceipts: (String) -> [PlanReceipt] = { _ in [] }
    @State private var receipts: [PlanReceipt] = []

    /// The site's list, with this iPhone's own sends it has not caught up with on top, and
    /// the finished plans in their place. A plan's transaction is listed once, as the plan.
    private var activity: [MovesActivityRow] {
        MovesActivity.rows(receipts: receipts, activity: store.activity, wallet: wallet)
    }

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
                    ForEach(activity) { row in
                        switch row {
                        case .plan(let receipt):
                            PlanReceiptRow(receipt: receipt)
                        case .transfer(let item):
                            if let link = item.link {
                                Link(destination: link) { ActivityRowView(item: item, linked: true) }
                                    .buttonStyle(.plain)
                            } else {
                                ActivityRowView(item: item, linked: false)
                            }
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
        .onAppear { receipts = wallet.map(readReceipts) ?? [] }
        .onChange(of: wallet) { _, now in receipts = now.map(readReceipts) ?? [] }
        .onReceive(NotificationCenter.default.publisher(for: PlanLedger.didChange).receive(on: RunLoop.main)) { _ in
            receipts = wallet.map(readReceipts) ?? []
        }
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

// MARK: - The app's one read

extension WalletStore {
    /// The app's one wallet read, made by `RootView`. The store keeps itself read for the
    /// whole app. In a Debug build `-walletBalances` and `-walletPreview` can swap in a
    /// stand-in read or address (`WalletDebug.store()`).
    @MainActor
    static func forApp() -> WalletStore {
        #if DEBUG
        let store = WalletDebug.store()
        #else
        let store = WalletStore()
        store.keep(address: liveAddress)
        #endif
        // Squad ios-plan: the moves read what this store holds (a weak reference; it reads).
        MovesStore.shared.walletStore = store
        return store
    }

    /// Where the kept store finds the wallet's address, the same answer as the tab's own
    /// `wallet?.address ?? account.address`: the app's wallet, else the address this iPhone's
    /// connection was made for (`account.address` in UserDefaults, as `AppWallet` reads it).
    @MainActor
    static let liveAddress: @MainActor () -> String? = {
        AppWallet.shared.address ?? UserDefaults.standard.string(forKey: "account.address")
    }
}

// MARK: - Debug stand-ins (they talk to nothing)

#if DEBUG
extension WalletDebug {
    /// The app's one wallet read, made by `RootView`. `-walletBalances sample|empty|error`:
    /// the read without the network. The store keeps itself read for the whole app.
    @MainActor
    static func store() -> WalletStore {
        let store: WalletStore
        switch DebugLaunch.walletBalances {
        case "sample": store = WalletStore(reader: SampleWalletView(mode: .sample))
        case "empty": store = WalletStore(reader: SampleWalletView(mode: .empty))
        case "error": store = WalletStore(reader: SampleWalletView(mode: .error))
        default: store = WalletStore()
        }
        if let source = addressSource() { store.keep(address: source) }
        return store
    }

    /// Where the kept store finds the wallet's address, the same answer as the tab's own
    /// `wallet?.address ?? account.address`: the app's wallet, else the address this iPhone's
    /// connection was made for (`account.address` in UserDefaults, as `AppWallet` reads it).
    @MainActor
    static func addressSource() -> (@MainActor () -> String?)? {
        if let mode = DebugLaunch.walletPreview {
            let connected = DebugLaunch.demoLinks || DebugLaunch.onboardingConnected
            guard previewKeeps(standInRead: DebugLaunch.walletBalances != nil) else { return nil }
            let address = previewHasAddress(mode: mode, connected: connected) ? Account(demoHandle: "sample").address : nil
            return { address }
        }
        return WalletStore.liveAddress
    }

    /// The stand-in wallet (`-walletPreview`) is `RootView`'s own object and cannot be asked
    /// from here, so the stand-ins' one made-up address is used, and only with a stand-in
    /// read (`-walletBalances`): a preview run never reads the live site for a made-up
    /// address before the tab is opened.
    static func previewKeeps(standInRead: Bool) -> Bool { standInRead }

    /// The tab has an address when the stand-in wallet is signed in, or the demo account is connected.
    static func previewHasAddress(mode: String, connected: Bool) -> Bool { mode != "signedout" || connected }

    /// `-walletSent YES`: as if 5 USDC had just been sent from this wallet (nothing is).
    @MainActor
    static func noteSampleSend(_ store: WalletStore, from address: String) {
        guard store.sent.isEmpty else { return }
        store.noteSent(from: address, hash: "0x" + String(repeating: "4d", count: 32), symbol: "USDC", amount: "5",
                       to: "0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed")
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
        // `-movesDemo YES`: more USDC and some WETH on Base, and the transfer of a finished plan.
        let demo = MovesDemo.on
        let usdc = demo ? MovesDemo.usdc : "12.5"
        let usdcUsd = Double(usdc) ?? 12.5
        let weth: [WalletHolding] = demo
            ? [WalletHolding(symbol: "WETH", address: PinnedBase.weth, balance: MovesDemo.weth, priceUsd: 1709.9, valueUsd: 85.5, native: nil)] : []
        let planned: [WalletActivity] = demo
            ? [WalletActivity(hash: MovesDemo.hash, chain: "Base", direction: "out", asset: "USDC", amount: "50",
                              counterparty: "0xbbbb…ffcb", timestamp: MovesDemo.time, explorerUrl: nil)] : []
        return WalletView(
            address: address, totalUsd: demo ? 56.37 - 12.5 + usdcUsd + 85.5 : 56.37,
            chains: [
                WalletViewChain(id: 8453, name: "Base", holdings: [
                    WalletHolding(symbol: "ETH", address: zero, balance: "0.004213", priceUsd: 1709.9, valueUsd: 7.2, native: true),
                    WalletHolding(symbol: "USDC", address: PinnedBase.usdc, balance: usdc, priceUsd: 1, valueUsd: usdcUsd, native: nil),
                ] + weth + [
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
            ] + planned + [
                WalletActivity(hash: "0x" + String(repeating: "2b", count: 32), chain: "Base", direction: "out", asset: "ETH", amount: "0.001",
                               counterparty: "0xcaf6…5cb2", timestamp: 1_795_114_653, explorerUrl: "https://basescan.org/tx/0x" + String(repeating: "2b", count: 32)),
                WalletActivity(hash: "0x" + String(repeating: "3c", count: 32), chain: "Ethereum", direction: "in", asset: "claim at example.com", amount: "1000",
                               counterparty: "0x9d41…77aa", timestamp: 1_794_932_810, explorerUrl: nil),
            ])
    }
}
#endif
