import Foundation
import Observation

/// The three calls the chat makes. `APIClient` is the real one; tests hand in a fake.
protocol ChatAPI: Sendable {
    /// Public: the room's newest messages, oldest first. No token goes with it.
    func chatRoom(symbol: String) async throws -> ChatRoomResponse
    /// One message, as the account this iPhone is connected to.
    func postChat(symbol: String, body: String, token: String) async throws -> ChatMessage
    /// Takes down a message this account wrote.
    func removeChat(id: String, token: String) async throws
}

/// One market's room while it is on screen: reads it every two seconds, sends, removes.
@MainActor
@Observable
final class ChatStore {
    enum Phase: Equatable {
        case loading
        case loaded
        /// The site does not chart this market, so it has no room.
        case noRoom
        /// The first read failed. A later failure with messages on screen says nothing:
        /// the next read is two seconds away.
        case failed(String)
    }

    /// What went wrong with a send or a removal. One sentence each.
    enum Problem: Equatable {
        case rateLimited, tooLong, offline, server
        /// The site no longer knows this iPhone. The screen signs it out and says so.
        case signedOut

        var message: String {
            switch self {
            case .rateLimited: return "That is a lot of messages in an hour. The chat reopens for you within the hour."
            case .tooLong: return "A message is one line of up to \(ChatRules.bodyMax) characters."
            case .offline: return "No connection. Your message is still here; try again."
            case .server: return "The chat is not answering right now. Try again in a moment."
            case .signedOut: return "This iPhone is no longer connected to your Pantessa account."
            }
        }
    }

    let symbol: String
    private(set) var messages: [ChatMessage] = []
    private(set) var phase: Phase = .loading
    private(set) var isSending = false
    private(set) var problem: Problem?

    private let api: any ChatAPI
    private let now: @Sendable () -> Date
    /// Messages sent from here, and when: kept on screen until the site's list holds them.
    private var sentAt: [String: Date] = [:]
    private var isDemo = false

    init(symbol: String, api: any ChatAPI = APIClient.shared, now: @escaping @Sendable () -> Date = { Date() }) {
        self.symbol = symbol
        self.api = api
        self.now = now
    }

    #if DEBUG
    /// A room with fixed sample messages that talks to nothing, for screenshots (`-chatDemo`).
    init(symbol: String, demo: [ChatMessage]) {
        self.symbol = symbol
        api = APIClient.shared
        now = { Date() }
        messages = demo
        phase = .loaded
        isDemo = true
    }
    #endif

    /// Reads the room until the task is cancelled (the sheet closed, or the app left the screen).
    func run() async {
        guard !isDemo else { return }
        while !Task.isCancelled {
            await refresh()
            if phase == .noRoom { return }
            try? await Task.sleep(for: .seconds(ChatRules.pollSeconds))
        }
    }

    func refresh() async {
        guard !isDemo else { return }
        do {
            let room = try await api.chatRoom(symbol: symbol)
            let time = now()
            sentAt = sentAt.filter { time.timeIntervalSince($0.value) < ChatRules.ownGraceSeconds }
            messages = ChatRules.merge(shown: messages, fresh: room.messages, keeping: Set(sentAt.keys))
            phase = .loaded
        } catch is CancellationError {
            return
        } catch APIError.http(404) {
            phase = .noRoom
        } catch {
            // Keep what is on screen; only an empty room says the read failed.
            guard messages.isEmpty, phase != .loaded else { return }
            phase = .failed((error as? APIError) == .offline
                ? "No connection. The chat loads when you are back online."
                : "The chat is not answering right now.")
        }
    }

    /// Sends one message. True when it is in the room; the caller then clears the field.
    @discardableResult
    func send(_ raw: String, token: String?) async -> Bool {
        guard !isSending else { return false }
        guard let token, !isDemo else { return false }
        guard let body = ChatRules.clean(raw) else {
            problem = raw.count > ChatRules.bodyMax ? .tooLong : nil
            return false
        }
        isSending = true
        problem = nil
        defer { isSending = false }
        do {
            let message = try await api.postChat(symbol: symbol, body: body, token: token)
            sentAt[message.id] = now()
            messages = ChatRules.merge(shown: messages, fresh: messages + [message], keeping: Set(sentAt.keys))
            if phase != .noRoom { phase = .loaded }
            return true
        } catch is CancellationError {
            return false
        } catch let error as APIError {
            problem = Self.problem(for: error)
            return false
        } catch {
            problem = .offline
            return false
        }
    }

    /// Takes one of this account's messages down. It leaves the screen at once and comes
    /// back only if the site refused.
    func remove(_ message: ChatMessage, token: String?) async {
        guard let token, !isDemo else { return }
        let before = messages
        messages.removeAll { $0.id == message.id }
        sentAt[message.id] = nil
        do {
            try await api.removeChat(id: message.id, token: token)
        } catch is CancellationError {
            return
        } catch APIError.http(404) {
            return   // already gone
        } catch let error as APIError {
            messages = before
            problem = Self.problem(for: error)
        } catch {
            messages = before
            problem = .offline
        }
    }

    func clearProblem() { problem = nil }

    private static func problem(for error: APIError) -> Problem {
        switch error {
        case .unauthorized: return .signedOut
        case .rateLimited: return .rateLimited
        case .offline: return .offline
        case .http(400): return .tooLong
        default: return .server
        }
    }
}

// MARK: - The site's routes

extension APIClient: ChatAPI {}
