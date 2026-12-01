import Foundation
import Observation

/// The creator's links and earnings when connected, and the public board for everyone.
@MainActor
@Observable
final class LinksStore {
    private(set) var mine: CreatorLinksResponse?
    private(set) var board: BoardResponse.Board?
    private(set) var error: APIError?
    private(set) var lastUpdated: Date?
    private(set) var isLoading = false
    private var isDemo = false

    private let api: APIClient

    init(api: APIClient = .shared) {
        self.api = api
    }

    #if DEBUG
    /// Fixed sample data that never refreshes, for screenshots. See `DebugLaunch`.
    init(demo: CreatorLinksResponse) {
        api = .shared
        mine = demo
        isDemo = true
        lastUpdated = Date()
    }
    #endif

    func adopt(_ response: CreatorLinksResponse) {
        mine = response
        lastUpdated = Date()
        error = nil
    }

    func clearMine() {
        mine = nil
        error = nil
    }

    func refresh(key: String?) async {
        guard !isDemo else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            if let key {
                mine = try await api.creatorLinks(key: key)
            } else {
                board = try await api.board().board
            }
            lastUpdated = Date()
            error = nil
        } catch is CancellationError {
            return
        } catch let apiError as APIError {
            error = apiError
        } catch {
            self.error = .offline
        }
    }

    /// Re-reads every 60 seconds until cancelled.
    func poll(key: String?) async {
        while !Task.isCancelled {
            await refresh(key: key)
            try? await Task.sleep(for: .seconds(60))
        }
    }
}
