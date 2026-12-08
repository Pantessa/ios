import Foundation
import Observation

/// One app as the Apps screen shows it: the app, and the site's cards for this wallet.
struct AppSection: Equatable, Identifiable, Sendable {
    let app: WalletApp
    var tiles: [AppTile]
    var id: String { app.id }

    /// The one figure for the app's line on the list: the first card's headline.
    var figure: String? { tiles.lazy.compactMap(\.headline).first }

    /// The app answered with nothing but "nothing here yet" cards, or with none.
    var isQuiet: Bool { tiles.allSatisfy { $0.rows.isEmpty && $0.headline == nil } }

    /// Every sentence the site wrote for this wallet in this app, in the cards' order, each
    /// once. They passed `AppAskRule` when the cards were read.
    var asks: [AppAsk] {
        var seen = Set<String>()
        return tiles.flatMap(\.asks).filter { seen.insert($0.prompt).inserted }
    }
}

/// The apps that are on, and what the wallet holds in each. It reads; nothing here signs.
@MainActor
@Observable
final class AppsStore {
    enum Phase: Equatable {
        case idle
        case loading
        case loaded
        /// The read failed and there is nothing on screen from an earlier one.
        case failed(String)
    }

    private(set) var on: [WalletApp]
    private(set) var phase: Phase = .idle
    /// The cards by app id, for the wallet in `address`.
    private(set) var tiles: [String: [AppTile]] = [:]
    /// Apps whose last read failed and that have no cards on screen.
    private(set) var failed: Set<String> = []
    /// The wallet the cards are for. A screen showing another wallet shows none of them.
    private(set) var address: String?

    static let failedSentence = "Pantessa could not read your apps just now. Pull down to try again."

    @ObservationIgnored private let reader: any AppsReading
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var reading: UUID?

    @ObservationIgnored private var watch: PicksWatch?

    /// The app's one list of apps. The Wallet tab's screens, the prompt and the bar show
    /// and change this one, so an app switched on in one place is on in the others.
    static let shared: AppsStore = {
        #if DEBUG
        return AppsDebug.made()
        #else
        return AppsStore()
        #endif
    }()

    init(reader: any AppsReading = APIClient.shared, defaults: UserDefaults = .standard) {
        self.reader = reader
        self.defaults = defaults
        on = AppPicks.read(defaults)
        // A store made beside the shared one (a screen that was not handed it) still shows
        // the same list: it follows the saved picks whenever another store writes them.
        watch = PicksWatch(defaults) { [weak self] in self?.follow() }
    }

    /// The saved list changed under this store: show that list. Cards already read stay;
    /// a screen reads the apps that are new to it (`load`).
    func follow() {
        let saved = AppPicks.read(defaults)
        if saved != on { on = saved }
    }

    /// Is this the wallet the cards were read for?
    func holds(_ address: String) -> Bool { self.address?.lowercased() == address.lowercased() }

    /// The apps that are on, with this wallet's cards. Another wallet's cards are never shown.
    func sections(for address: String) -> [AppSection] {
        on.map { section($0, for: address) }
    }

    func section(_ app: WalletApp, for address: String) -> AppSection {
        AppSection(app: app, tiles: holds(address) ? tiles[app.id] ?? [] : [])
    }

    /// Still waiting for this app's first cards.
    func isReading(_ app: WalletApp, for address: String) -> Bool {
        guard isOn(app) else { return false }
        if !holds(address) { return true }
        return tiles[app.id] == nil && !failed.contains(app.id)
    }

    func isOn(_ app: WalletApp) -> Bool { on.contains(app) }

    /// Switches an app on or off, remembers it, and reads the app just switched on.
    func toggle(_ app: WalletApp) async {
        on = AppPicks.toggled(app.id, in: on)
        AppPicks.write(on, to: defaults)
        if isOn(app), tiles[app.id] == nil, let address { await load(address) }
    }

    /// Reads the cards for every app that is on. `fresh` reads again even when all are read.
    func load(_ address: String, fresh: Bool = false) async {
        if self.address?.lowercased() != address.lowercased() {
            // Another wallet: never show one wallet's positions under another's address.
            tiles = [:]
            failed = []
            phase = .idle
            self.address = address
        }
        let wanted = fresh ? on : on.filter { tiles[$0.id] == nil }
        guard !wanted.isEmpty else {
            if phase == .idle || on.isEmpty { phase = .loaded }
            return
        }
        let id = UUID()
        reading = id
        if tiles.isEmpty { phase = .loading }
        do {
            let read = try await reader.appTiles(address: address, slugs: wanted.flatMap(\.slugs))
            guard reading == id, self.address?.lowercased() == address.lowercased() else { return }
            for app in wanted {
                // Only cards for a slug that was asked for: an answer cannot add an app.
                tiles[app.id] = read.filter { app.owns(slug: $0.slug) }
                failed.remove(app.id)
            }
            phase = .loaded
        } catch is CancellationError {
            // The screen that asked went away. Nothing is on its way now, so the next
            // screen's read starts clean instead of waiting on this one for ever.
            if reading == id {
                reading = nil
                if phase == .loading { phase = .idle }
            }
        } catch {
            guard reading == id, self.address?.lowercased() == address.lowercased() else { return }
            // Cards already on screen stay; an app with none says its read failed.
            for app in wanted where tiles[app.id] == nil { failed.insert(app.id) }
            phase = tiles.isEmpty ? .failed(Self.failedSentence) : .loaded
        }
    }
}

/// Tells a store when its saved picks were written. It stops when the store goes.
private final class PicksWatch {
    private let token: NSObjectProtocol

    init(_ defaults: UserDefaults, _ changed: @escaping @MainActor @Sendable () -> Void) {
        token = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: defaults, queue: .main) { _ in
            MainActor.assumeIsolated { changed() }
        }
    }

    deinit { NotificationCenter.default.removeObserver(token) }
}
