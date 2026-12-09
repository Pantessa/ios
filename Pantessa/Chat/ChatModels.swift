import Foundation

// The asset chat (2026-12-07): one open room per market, the same room the site shows at
// pantessa.com/t/<SYMBOL>?tab=chat. Anyone reads it. A connected account writes in it.
// This file is what the wire says and the rules both sides keep; `ChatStore` holds a room
// on screen and `ChatSheet` draws it.

/// One message, as `GET /api/symbol-chat` and `POST /api/app/chat` answer it.
struct ChatMessage: Decodable, Identifiable, Equatable, Sendable {
    let id: String
    /// The author's wallet address, lowercase.
    let author: String
    /// What the site calls the author: a short 0x or a claimed @handle. Never typed by them.
    let authorLabel: String
    let body: String
    /// Unix milliseconds.
    let at: Double

    var date: Date { Date(timeIntervalSince1970: at / 1000) }
}

struct ChatRoomResponse: Decodable, Equatable, Sendable {
    /// The room's own key: `weth` and `ETH` are one room.
    let symbol: String
    let messages: [ChatMessage]
}

struct ChatPostResponse: Decodable, Equatable, Sendable {
    let message: ChatMessage
}

enum ChatRules {
    /// The site refuses anything longer (lib/symbol-chat-shared CHAT_BODY_MAX).
    static let bodyMax = 500
    /// How often an open room asks the site for new messages.
    static let pollSeconds: Double = 2
    /// How long a message this iPhone just sent stays on screen while the site's list has
    /// not caught up with it. Past that, a message missing from the list was taken down.
    static let ownGraceSeconds: Double = 12

    /// What will be sent: one line, trimmed. Nil when there is nothing to say or it is too
    /// long. The site cleans it again; this only decides whether Send is live.
    static func clean(_ raw: String) -> String? {
        let line = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !line.isEmpty, line.count <= bodyMax else { return nil }
        return line
    }

    /// The room after a poll. The site's list is the truth (it holds the newest 100 and
    /// leaves out anything taken down), so it replaces what was shown. One exception: a
    /// message sent from here a moment ago, which a list read just before it may not hold yet.
    static func merge(shown: [ChatMessage], fresh: [ChatMessage], keeping recent: Set<String> = []) -> [ChatMessage] {
        var byId: [String: ChatMessage] = [:]
        for m in shown where recent.contains(m.id) { byId[m.id] = m }
        for m in fresh { byId[m.id] = m }
        return byId.values.sorted { $0.at != $1.at ? $0.at < $1.at : $0.id < $1.id }
    }

    /// Only the author takes a message down from the app.
    static func canRemove(_ message: ChatMessage, viewer: String?) -> Bool {
        guard let viewer, !viewer.isEmpty else { return false }
        return message.author.lowercased() == viewer.lowercased()
    }

    /// "now", "4m", "3h", then the day: enough to place a message, never a clock to read.
    static func age(_ date: Date, now: Date = Date()) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        if seconds < 60 { return "now" }
        if seconds < 3600 { return "\(Int(seconds / 60))m" }
        if seconds < 86_400 { return "\(Int(seconds / 3600))h" }
        if seconds < 86_400 * 7 { return "\(Int(seconds / 86_400))d" }
        return Format.day(date)
    }
}
