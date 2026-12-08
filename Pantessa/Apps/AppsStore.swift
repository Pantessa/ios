#if DEBUG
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

    static let failedSentence = "Pantessa could not read your apps just now. Pull down to try again."

    @ObservationIgnored private let reader: any AppsReading
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var address: String?
    @ObservationIgnored private var reading: UUID?

    init(reader: any AppsReading = APIClient.shared, defaults: UserDefaults = .standard) {
        self.reader = reader
        self.defaults = defaults
        on = AppPicks.read(defaults)
    }

    var sections: [AppSection] {
        on.map { AppSection(app: $0, tiles: tiles[$0.id] ?? []) }
    }

    func section(_ id: String) -> AppSection? {
        AppCatalog.app(id).map { AppSection(app: $0, tiles: tiles[$0.id] ?? []) }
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
            }
            phase = .loaded
        } catch is CancellationError {
            return
        } catch {
            guard reading == id else { return }
            // Cards already on screen stay; a first read that fails says so.
            if tiles.isEmpty { phase = .failed(Self.failedSentence) }
        }
    }
}
#endif
