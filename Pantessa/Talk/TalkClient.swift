import Foundation

// Squad ios-seamless, lane talk. The phone's small client for the site's chat route,
// `POST /api/chat`. It asks a question and reads the answer. That is all it does.
//
// WHAT LEAVES THE PHONE, per turn (see `TalkBody`): the words, the last few turns of this
// conversation, the slugs of the apps that are on, a fresh turn id, the wallet's PUBLIC
// address when there is one, and the site's own `workingContext` from its last answer.
// WHAT NEVER LEAVES: the account's `yfa_` token, an access key, a cookie, a signature.
// The route does not read the token, so nothing here ever takes one as a parameter.
//
// Nothing here signs, builds or opens anything. An answer is data to show. The one thing
// read out of an answer beyond its words is a wish (`PlanWire`, through `TalkAnswer.read`),
// and only for the wallet address this very request carried.

/// What carries a turn to the site. Injected, so a test never touches the network.
protocol TalkTransport: Sendable {
    func post(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// One earlier line of the conversation, as the route's `sanitizeHistory` reads it.
struct TalkLine: Equatable, Sendable {
    enum Role: String, Sendable { case user, assistant }
    let role: Role
    let content: String
}

/// One turn, before it becomes JSON.
struct TalkAsk: Equatable, Sendable {
    /// The words, as sent.
    var message: String
    /// Earlier lines of this conversation, oldest first.
    var history: [TalkLine] = []
    /// The directory slugs of the apps that are on.
    var slugs: [String] = []
    /// A fresh id per turn (`[A-Za-z0-9-]{8,64}` on the site).
    var turnId: String = UUID().uuidString
    /// The wallet's public address, when one is connected.
    var walletAddress: String?
    /// The site's `workingContext` from its last answer, echoed back untouched.
    var workingContext: Data?
}

/// The JSON body of a turn. Pure, so every field is pinned in a test.
enum TalkBody {
    /// The route keeps the last six lines of history, 600 characters each
    /// (`HISTORY_TURNS`, `HISTORY_CHARS`). Sending more would be sending for nothing.
    static let historyLines = 6
    static let historyCharacters = 600
    /// The longest question the phone sends.
    static let messageMax = 1000
    /// A working context larger than this is not echoed back.
    static let contextMax = 16_384

    /// Only a plain EVM address is ever sent as `walletAddress`. A token, a key or any
    /// other string handed in by mistake is dropped here.
    static func address(_ raw: String?) -> String? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              raw.range(of: "^0x[0-9a-fA-F]{40}$", options: .regularExpression) != nil
        else { return nil }
        return raw
    }

    static func history(_ lines: [TalkLine]) -> [TalkLine] {
        lines
            .map { TalkLine(role: $0.role, content: String($0.content.trimmingCharacters(in: .whitespacesAndNewlines).prefix(historyCharacters))) }
            .filter { !$0.content.isEmpty }
            .suffix(historyLines)
            .map { $0 }
    }

    static func object(_ ask: TalkAsk) -> [String: Any] {
        var slugs: [String] = []
        for slug in ask.slugs where !slug.isEmpty && !slugs.contains(slug) { slugs.append(slug) }

        var body: [String: Any] = [
            "message": String(ask.message.prefix(messageMax)),
            "history": history(ask.history).map { ["role": $0.role.rawValue, "content": $0.content] },
            // The composer sends both. The route resolves `activeServers` by slug against
            // its own directory and takes nothing else from a row (`lib/active-servers.ts`),
            // so a row here is the slug and no more.
            "activeServerIds": slugs,
            "activeServers": slugs.map { ["slug": $0] },
            "turnId": ask.turnId,
        ]
        if let address = address(ask.walletAddress) { body["walletAddress"] = address }
        if let raw = ask.workingContext, raw.count <= contextMax,
           let context = try? JSONSerialization.jsonObject(with: raw) as? [String: Any] {
            body["workingContext"] = context
        }
        return body
    }

    static func data(_ ask: TalkAsk) -> Data {
        (try? JSONSerialization.data(withJSONObject: object(ask), options: [.sortedKeys])) ?? Data("{}".utf8)
    }
}

/// Why a turn has no answer. Each is a state the screen draws, not an error it prints.
enum TalkFailure: Error, Equatable, Sendable {
    /// No connection, or the connection dropped.
    case offline
    /// The site did not answer in time.
    case slow
    /// The site answered 5xx.
    case down
    /// The site refused the turn (4xx).
    case refused(Int)
    /// The site sent something this version cannot read.
    case unreadable

    var title: String {
        switch self {
        case .offline: return "You are offline"
        case .slow: return "That took too long"
        case .down: return "Pantessa is not answering right now"
        case .refused: return "Pantessa could not take that question"
        case .unreadable: return "The answer could not be read"
        }
    }

    var detail: String {
        switch self {
        case .offline: return "Your question is kept here. Try again when you are back."
        case .slow: return "Nothing was lost. Try again, or ask it a shorter way."
        case .down: return "Your question is kept here. Try again in a moment."
        case .refused: return "Ask it another way, or try again."
        case .unreadable: return "This version of the app did not understand what came back. Try again."
        }
    }

    var icon: String {
        switch self {
        case .offline: return "wifi.slash"
        case .slow: return "hourglass"
        default: return "exclamationmark.triangle"
        }
    }
}

struct TalkClient: Sendable {
    static let path = "api/chat"
    /// An answer larger than this is not read.
    static let answerMax = 2_000_000

    let base: URL
    let transport: TalkTransport
    /// This launch runs on a stand-in wallet (`Features.walletStandIn`: a simulator, a
    /// test, a screenshot run), whose address is made up.
    let madeUpWallet: Bool

    init(base: URL = Site.apiBase, transport: TalkTransport, madeUpWallet: Bool = TalkClient.onStandInWallet) {
        self.base = base
        self.transport = transport
        self.madeUpWallet = madeUpWallet
    }

    /// Is this launch on a stand-in wallet? Never in a Release build: there is none.
    static var onStandInWallet: Bool {
        #if DEBUG
        return Features.walletStandIn != nil
        #else
        return false
        #endif
    }

    /// Security L9 (squad ios-seamless): a made-up address never goes to the live site.
    /// A stand-in launch answers from a fixture unless `-talkLive YES` is passed
    /// (`TalkDemo.transport`); with it, the words go to the real chat and the stand-in
    /// wallet's address is left out here, at the last step before the request is made.
    /// A fixture (any transport but `TalkLive`) talks to nothing and keeps the address,
    /// so tests and screenshots still see the whole body.
    static func sendsWallet(live: Bool, madeUpWallet: Bool) -> Bool { !(live && madeUpWallet) }

    /// The turn as it leaves: the stand-in wallet's address taken out on the live site.
    func leaving(_ asked: TalkAsk) -> TalkAsk {
        var ask = asked
        if !Self.sendsWallet(live: transport is TalkLive, madeUpWallet: madeUpWallet) { ask.walletAddress = nil }
        return ask
    }

    /// The request for a turn. JSON in, JSON out. No `Authorization`, no cookie: the
    /// route is public and metered by address, and the phone's token is not for it.
    func request(for asked: TalkAsk) -> URLRequest {
        let ask = leaving(asked)
        var request = URLRequest(url: base.appending(path: Self.path))
        request.httpMethod = "POST"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.httpShouldHandleCookies = false
        request.timeoutInterval = TalkLive.timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = TalkBody.data(ask)
        return request
    }

    /// Ask one turn. `typed` is the last sentence the person typed in this conversation:
    /// with it, and with the wallet address THIS request carried, an answer the phone's
    /// recipes can do themselves is read into a wish (`PlanWire`). A turn that carried no
    /// address (no wallet, or a stand-in wallet on the live site) never yields one.
    /// `pressed`: this turn was a choice the person pressed; its sentence (the site's).
    func ask(_ ask: TalkAsk, typed: String? = nil, pressed: String? = nil) async throws -> TalkAnswer {
        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await transport.post(request(for: ask))
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as TalkFailure {
            throw error
        } catch let error as URLError {
            switch error.code {
            case .cancelled: throw CancellationError()
            case .timedOut: throw TalkFailure.slow
            default: throw TalkFailure.offline
            }
        } catch {
            throw TalkFailure.offline
        }
        switch response.statusCode {
        case 200..<300: break
        case 500...: throw TalkFailure.down
        default: throw TalkFailure.refused(response.statusCode)
        }
        let wallet = TalkBody.address(leaving(ask).walletAddress)
        guard data.count <= Self.answerMax, let answer = TalkAnswer.read(data, wallet: wallet, typed: typed, pressed: pressed) else { throw TalkFailure.unreadable }
        return answer
    }
}

/// The real transport: its own session with no cookie jar, no cache and no credential
/// store, which follows a redirect only inside the host it was sent to.
struct TalkLive: TalkTransport {
    /// A model's answer can take most of a minute.
    static let timeout: TimeInterval = 75

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout + 15
        config.waitsForConnectivity = false
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        config.httpAdditionalHeaders = ["User-Agent": "Pantessa-iOS/\(version) (iPhone; native app)"]
        return URLSession(configuration: config, delegate: SameHost(), delegateQueue: nil)
    }()

    /// A test process never reaches the site, whatever it builds by mistake.
    static var underTest: Bool {
        NSClassFromString("XCTestCase") != nil || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    func post(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        guard !Self.underTest else { throw TalkFailure.offline }
        let (data, response) = try await Self.session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw TalkFailure.unreadable }
        return (data, http)
    }

    /// A turn carries the wallet's address and the person's words: it is never followed
    /// to another host.
    final class SameHost: NSObject, URLSessionTaskDelegate {
        static func allows(from original: URL?, to next: URL?) -> Bool {
            guard let original, let next else { return false }
            return original.scheme == next.scheme && original.host == next.host && original.port == next.port
        }

        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(Self.allows(from: task.originalRequest?.url, to: request.url) ? request : nil)
        }
    }
}
