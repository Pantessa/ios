import Foundation
import Testing
@testable import Pantessa

// Asset chat (2026-12-07): the wire, the rules and the store. No network: a fake `ChatAPI`.

private func m(_ id: String, _ at: Double, author: String = "0xaa", body: String? = nil) -> ChatMessage {
    ChatMessage(id: id, author: author, authorLabel: author, body: body ?? id, at: at)
}

/// A room the test scripts: what the next read answers, what a post answers, what was asked.
private actor FakeChat: ChatAPI {
    var room: Result<[ChatMessage], APIError> = .success([])
    var post: Result<ChatMessage, APIError> = .failure(.http(500))
    var removal: APIError?
    private(set) var posted: [(symbol: String, body: String, token: String)] = []
    private(set) var removed: [String] = []
    private(set) var reads = 0

    func set(room: Result<[ChatMessage], APIError>) { self.room = room }
    func set(post: Result<ChatMessage, APIError>) { self.post = post }
    func set(removal: APIError?) { self.removal = removal }

    func chatRoom(symbol: String) async throws -> ChatRoomResponse {
        reads += 1
        return ChatRoomResponse(symbol: symbol, messages: try room.get())
    }

    func postChat(symbol: String, body: String, token: String) async throws -> ChatMessage {
        posted.append((symbol, body, token))
        return try post.get()
    }

    func removeChat(id: String, token: String) async throws {
        removed.append(id)
        if let removal { throw removal }
    }
}

/// A clock the test moves.
private final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var value = Date(timeIntervalSince1970: 1_800_000_000)
    var now: Date { lock.withLock { value } }
    func advance(_ seconds: TimeInterval) { lock.withLock { value += seconds } }
}

@Suite struct ChatWire {
    /// The shape `GET /api/symbol-chat` answers (app/api/symbol-chat/route.ts on the site).
    @Test func readsARoom() throws {
        let json = #"{"symbol":"ETH","admin":false,"messages":[{"id":"k3v9q2m8xa","author":"0x8f3a41c07d2be95a66f01c2d94e7b35a0c1d2e4f","authorLabel":"@mosaic","body":"gm ETH","at":1796650000123}]}"#
        let room = try JSONDecoder().decode(ChatRoomResponse.self, from: Data(json.utf8))
        #expect(room.symbol == "ETH")
        let first = try #require(room.messages.first)
        #expect(first.id == "k3v9q2m8xa")
        #expect(first.authorLabel == "@mosaic")
        #expect(first.body == "gm ETH")
        #expect(abs(first.date.timeIntervalSince1970 - 1_796_650_000.123) < 0.001)
    }

    @Test func readsAnEmptyRoomAndAPost() throws {
        let empty = try JSONDecoder().decode(ChatRoomResponse.self, from: Data(#"{"symbol":"BTC","messages":[],"admin":false}"#.utf8))
        #expect(empty.messages.isEmpty)
        let post = try JSONDecoder().decode(ChatPostResponse.self, from: Data(#"{"message":{"id":"abcdef1234","author":"0xaa","authorLabel":"0xaa","body":"hi","at":1}}"#.utf8))
        #expect(post.message.id == "abcdef1234")
    }
}

@Suite struct ChatRulesTests {
    @Test func aMessageIsOneTrimmedLine() {
        #expect(ChatRules.clean("  gm BTC  ") == "gm BTC")
        #expect(ChatRules.clean("first\n\n  second \r\nthird") == "first second third")
        #expect(ChatRules.clean("") == nil)
        #expect(ChatRules.clean("  \n \t ") == nil)
    }

    @Test func fiveHundredCharactersIsTheMost() {
        #expect(ChatRules.clean(String(repeating: "a", count: 500)) != nil)
        #expect(ChatRules.clean(String(repeating: "a", count: 501)) == nil)
    }

    @Test func aPollReplacesTheRoomOldestFirst() {
        let merged = ChatRules.merge(shown: [m("a", 1), m("b", 2)], fresh: [m("c", 3), m("b", 2)])
        #expect(merged.map(\.id) == ["b", "c"])   // "a" was taken down: it is not in the site's list
    }

    @Test func aMessageJustSentSurvivesAStaleList() {
        let merged = ChatRules.merge(shown: [m("a", 1), m("mine", 5)], fresh: [m("a", 1)], keeping: ["mine"])
        #expect(merged.map(\.id) == ["a", "mine"])
        // Once the list holds it, it is there once.
        let later = ChatRules.merge(shown: merged, fresh: [m("a", 1), m("mine", 5)], keeping: ["mine"])
        #expect(later.map(\.id) == ["a", "mine"])
    }

    @Test func sameInstantSortsById() {
        #expect(ChatRules.merge(shown: [], fresh: [m("b", 7), m("a", 7)]).map(\.id) == ["a", "b"])
    }

    @Test func onlyTheAuthorRemoves() {
        let message = m("a", 1, author: "0xabc")
        #expect(ChatRules.canRemove(message, viewer: "0xABC"))
        #expect(!ChatRules.canRemove(message, viewer: "0xdef"))
        #expect(!ChatRules.canRemove(message, viewer: nil))
        #expect(!ChatRules.canRemove(message, viewer: ""))
    }

    @Test func agesReadShort() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(ChatRules.age(now.addingTimeInterval(-20), now: now) == "now")
        #expect(ChatRules.age(now.addingTimeInterval(-240), now: now) == "4m")
        #expect(ChatRules.age(now.addingTimeInterval(-3 * 3600 - 5), now: now) == "3h")
        #expect(ChatRules.age(now.addingTimeInterval(-2 * 86_400), now: now) == "2d")
        #expect(ChatRules.age(now.addingTimeInterval(30), now: now) == "now")   // a phone clock that runs behind
    }
}

@MainActor
@Suite struct ChatStoreTests {
    @Test func aReadFillsTheRoom() async {
        let api = FakeChat()
        await api.set(room: .success([m("a", 1), m("b", 2)]))
        let store = ChatStore(symbol: "ETH", api: api)
        #expect(store.phase == .loading)
        await store.refresh()
        #expect(store.phase == .loaded)
        #expect(store.messages.map(\.id) == ["a", "b"])
    }

    @Test func anUnchartedMarketHasNoRoom() async {
        let api = FakeChat()
        await api.set(room: .failure(.http(404)))
        let store = ChatStore(symbol: "NOPE", api: api)
        await store.run()   // returns by itself: nothing to poll
        #expect(store.phase == .noRoom)
        #expect(await api.reads == 1)
    }

    @Test func aFailedFirstReadSaysSoAndALaterOneKeepsTheRoom() async {
        let api = FakeChat()
        await api.set(room: .failure(.offline))
        let store = ChatStore(symbol: "ETH", api: api)
        await store.refresh()
        #expect(store.phase == .failed("No connection. The chat loads when you are back online."))

        await api.set(room: .success([m("a", 1)]))
        await store.refresh()
        #expect(store.phase == .loaded)

        await api.set(room: .failure(.http(503)))
        await store.refresh()
        #expect(store.phase == .loaded)
        #expect(store.messages.map(\.id) == ["a"])
    }

    @Test func sendingCleansTheLineAndShowsItAtOnce() async {
        let api = FakeChat()
        await api.set(room: .success([m("a", 1)]))
        await api.set(post: .success(m("mine", 9, author: "0xme", body: "gm ETH")))
        let store = ChatStore(symbol: "ETH", api: api)
        await store.refresh()

        #expect(await store.send("  gm\nETH ", token: "yfa_t"))
        #expect(store.messages.map(\.id) == ["a", "mine"])
        #expect(store.problem == nil)
        let posted = await api.posted
        #expect(posted.count == 1)
        #expect(posted.first?.symbol == "ETH")
        #expect(posted.first?.body == "gm ETH")
        #expect(posted.first?.token == "yfa_t")
    }

    @Test func nothingIsSentWithoutATokenOrWords() async {
        let api = FakeChat()
        let store = ChatStore(symbol: "ETH", api: api)
        #expect(!(await store.send("gm", token: nil)))
        #expect(!(await store.send("   ", token: "yfa_t")))
        #expect(!(await store.send(String(repeating: "a", count: 501), token: "yfa_t")))
        #expect(store.problem == .tooLong)
        #expect(await api.posted.isEmpty)
    }

    @Test func aSentMessageOutlivesAStaleReadThenFollowsTheSite() async {
        let api = FakeChat()
        let clock = Clock()
        await api.set(room: .success([m("a", 1)]))
        await api.set(post: .success(m("mine", 9)))
        let store = ChatStore(symbol: "ETH", api: api, now: { clock.now })
        await store.refresh()
        await store.send("gm", token: "yfa_t")

        // A list read just before the send does not hold it yet: it stays.
        await store.refresh()
        #expect(store.messages.map(\.id) == ["a", "mine"])

        // Past the grace, the site's list is the truth: missing means taken down.
        clock.advance(ChatRules.ownGraceSeconds + 1)
        await store.refresh()
        #expect(store.messages.map(\.id) == ["a"])
    }

    @Test func refusalsBecomeOneSentenceEach() async {
        let api = FakeChat()
        let store = ChatStore(symbol: "ETH", api: api)
        for (error, problem) in [(APIError.rateLimited, ChatStore.Problem.rateLimited), (.unauthorized, .signedOut),
                                 (.offline, .offline), (.http(400), .tooLong), (.http(503), .server)] {
            await api.set(post: .failure(error))
            #expect(!(await store.send("gm", token: "yfa_t")))
            #expect(store.problem == problem)
            #expect(!(store.problem?.message.isEmpty ?? true))
        }
        store.clearProblem()
        #expect(store.problem == nil)
        #expect(!store.isSending)
    }

    @Test func removingTakesItOffTheScreenAndPutsItBackWhenRefused() async {
        let api = FakeChat()
        await api.set(room: .success([m("a", 1), m("b", 2)]))
        let store = ChatStore(symbol: "ETH", api: api)
        await store.refresh()

        await store.remove(m("b", 2), token: "yfa_t")
        #expect(store.messages.map(\.id) == ["a"])
        #expect(await api.removed == ["b"])

        await api.set(removal: .offline)
        await store.remove(m("a", 1), token: "yfa_t")
        #expect(store.messages.map(\.id) == ["a"])
        #expect(store.problem == .offline)

        // Already gone on the site is not a problem.
        store.clearProblem()
        await api.set(removal: .http(404))
        await store.remove(m("a", 1), token: "yfa_t")
        #expect(store.messages.isEmpty)
        #expect(store.problem == nil)

        // Without a token nothing is asked.
        await store.remove(m("zz", 3), token: nil)
        #expect(await api.removed == ["b", "a", "a"])
    }
}
