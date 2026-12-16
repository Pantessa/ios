import Foundation

/// Every address the app knows on pantessa.com, in one place.
enum Site {
    /// The apex domain redirects to www, so call www directly.
    static let base = URL(string: "https://www.pantessa.com")!

    /// Where the JSON routes and the sign-in page live. Always the site, except
    /// in a Debug build launched with `-apiBase` (see `DebugLaunch`).
    static let apiBase: URL = {
        #if DEBUG
        if let override = DebugLaunch.apiBase { return override }
        #endif
        return base
    }()

    /// The page a signed-in computer shows the pairing code on.
    static let pairPage = base.appending(path: "app/pair")
    static let pairPageLabel = "pantessa.com/app/pair"

    static func chart(_ symbol: String) -> URL { base.appending(path: "t/\(symbol)") }
    static func link(_ slug: String) -> URL { base.appending(path: "i/\(slug)") }

    /// Where an account's sign-in methods are managed (linking Apple, Google, email).
    static let signInMethods = URL(string: "https://www.pantessa.com/dashboard#sign-in-methods")!
    static let keys = base.appending(path: "dashboard/keys")
    static let linksStudio = URL(string: "https://www.pantessa.com/chat?tab=links")!
    static let linksDocs = base.appending(path: "docs/links")
    static let earningsDocs = base.appending(path: "docs/creator-earnings")
    static let privacy = base.appending(path: "docs/privacy")
    static let terms = base.appending(path: "docs/terms")
    static let rebrand = base.appending(path: "rebrand")
    static let x = URL(string: "https://x.com/askPantessa")!
    static let telegram = URL(string: "https://t.me/askpantessa")!
    static let email = URL(string: "mailto:hello@pantessa.com")!
}

enum APIError: Error, Equatable {
    /// 401: this iPhone was removed, or the key was revoked or paused.
    case unauthorized
    /// 400 `invalid_or_expired`: a sign-in or pair code that is wrong, used or too old.
    case invalidCode
    /// 429: too many tries.
    case rateLimited
    /// 400 `too_many_devices`: the account is at its limit of connected phones.
    case tooManyDevices
    case http(Int)
    case offline
    case badResponse

    /// One plain sentence a person can act on.
    var message: String {
        switch self {
        case .unauthorized: return "This iPhone is no longer connected to your Pantessa account."
        case .invalidCode: return "That code did not work. Codes last five minutes. Get a new one on your computer."
        case .rateLimited: return "Too many tries. Wait a few minutes, then try again."
        case .tooManyDevices: return "This account already has 10 phones. Remove one at pantessa.com/app/pair."
        case .http(let code) where code >= 500: return "Pantessa is not answering right now. Try again in a moment."
        case .http(let code): return "The request failed (\(code))."
        case .offline: return "No connection. Showing the last prices we have."
        case .badResponse: return "Pantessa sent something this version of the app cannot read."
        }
    }
}

/// A thin reader over the site's public JSON routes. It reads. The one thing it
/// writes with the account's token is a chat message (see "asset chat" below);
/// it never builds a link, changes a setting or moves money with it.
struct APIClient: Sendable {
    static let shared = APIClient()

    private let session: URLSession
    private let base: URL

    init(session: URLSession? = nil, base: URL = Site.apiBase) {
        self.base = base
        if let session {
            self.session = session
            return
        }
        // No cookie jar and no disk cache: the only credential is the device token
        // (or access key) in the Keychain, sent explicitly per request.
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 20
        config.waitsForConnectivity = false
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        config.httpAdditionalHeaders = [
            "User-Agent": "Pantessa-iOS/\(version) (iPhone; native app)",
            "Accept": "application/json",
        ]
        self.session = URLSession(configuration: config, delegate: RedirectGuard(), delegateQueue: nil)
    }

    // MARK: Markets

    /// Last price and 24h change for up to 250 symbols a call.
    func quotes(for symbols: [String]) async throws -> [String: Quote] {
        var all: [String: Quote] = [:]
        for chunk in symbols.chunked(into: 200) {
            let response: QuotesResponse = try await get("api/quotes", query: ["symbols": chunk.joined(separator: ",")])
            all.merge(response.quotes) { _, new in new }
        }
        return all
    }

    /// Eight daily closes per symbol, for the row sparkline. Up to 60 symbols a call.
    func sparks(for symbols: [String]) async throws -> [String: [Double]] {
        var all: [String: [Double]] = [:]
        for chunk in symbols.chunked(into: 60) {
            let response: SparksResponse = try await get("api/markets/viz/sparks", query: ["symbols": chunk.joined(separator: ",")])
            all.merge(response.sparks) { _, new in new }
        }
        return all
    }

    /// Up to 180 candles, oldest first.
    /// A week or a month is read as days and folded here (`CandleFold`).
    func candles(symbol: String, timeframe: Timeframe) async throws -> CandlesResponse {
        let r: CandlesResponse = try await get("api/charts/candles", query: ["symbol": symbol, "tf": timeframe.served.rawValue])
        return CandleFold.window(r, as: timeframe)
    }

    // BEGIN lane history (squad ios-chart)
    /// The window, and with `warmup` the 200 candles before it (`CandlesResponse.warmup`), so a
    /// 200-period average draws from the first visible candle. Ask once per symbol and frame;
    /// polls go without it.
    func candles(symbol: String, timeframe: Timeframe, warmup: Bool) async throws -> CandlesResponse {
        var query = ["symbol": symbol, "tf": timeframe.served.rawValue]
        if warmup { query["warmup"] = "1" }
        let r: CandlesResponse = try await get("api/charts/candles", query: query)
        return CandleFold.window(r, as: timeframe)
    }

    /// One OLDER page: up to 600 candles that opened strictly before `before` (unix seconds).
    func olderCandles(symbol: String, timeframe: Timeframe, before: Int) async throws -> OlderCandlesResponse {
        let r: OlderCandlesResponse = try await get("api/charts/candles", query: ["symbol": symbol, "tf": timeframe.served.rawValue, "before": String(before)])
        return CandleFold.older(r, as: timeframe)
    }
    // END lane history

    // MARK: Links

    /// The public board: no account needed.
    func board() async throws -> BoardResponse {
        try await get("api/links/board")
    }

    /// The signed-in creator's links, funnels and earnings.
    func creatorLinks(key: String) async throws -> CreatorLinksResponse {
        try await send("GET", "api/intent-links", bearer: key)
    }

    /// The creator's page name, if they claimed one.
    func creatorHandle(key: String) async throws -> String? {
        let response: CreatorHandleResponse = try await send("GET", "api/intent-links/handle", bearer: key)
        return response.handle
    }

    /// The account's watchlists, in the order the site keeps them.
    func watchlists(key: String) async throws -> [AccountWatchlist] {
        let response: WatchlistsResponse = try await send("GET", "api/watchlists", bearer: key)
        return response.lists
    }

    // MARK: Connecting this iPhone

    /// Swaps the code from the sign-in page for a read-only device token (PKCE).
    func deviceToken(code: String, verifier: String, deviceName: String) async throws -> AppTokenResponse {
        try await send("POST", "api/app/token", body: ["code": code, "verifier": verifier, "deviceName": deviceName])
    }

    /// Swaps the code a signed-in computer shows for a read-only device token.
    func deviceToken(pairCode: String, deviceName: String) async throws -> AppTokenResponse {
        try await send("POST", "api/app/token", body: ["pairCode": pairCode, "deviceName": deviceName])
    }

    /// Who this iPhone is connected as.
    func me(token: String) async throws -> AppMeResponse {
        try await send("GET", "api/app/me", bearer: token)
    }

    /// Sign out: the site forgets this iPhone's token.
    func revokeDevice(token: String) async throws {
        let _: OKResponse = try await send("DELETE", "api/app/me", bearer: token, timeout: 8)
    }

    // MARK: Transport

    private func get<T: Decodable>(_ path: String, query: [String: String] = [:]) async throws -> T {
        try await send("GET", path, query: query)
    }

    private func send<T: Decodable>(
        _ method: String,
        _ path: String,
        query: [String: String] = [:],
        bearer: String? = nil,
        body: [String: String]? = nil,
        timeout: TimeInterval? = nil
    ) async throws -> T {
        var components = URLComponents(url: base.appending(path: path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            components.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        if let timeout { request.timeoutInterval = timeout }
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if let body {
            request.httpBody = try? JSONEncoder().encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let bearer {
            request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw APIError.offline
        }

        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
        if let error = APIError(status: http.statusCode, body: data) { throw error }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw APIError.badResponse
        }
    }
}

// MARK: - Lane parity (squad ios-tessera, 2026-11-30): live symbol lookup and "Called it"

extension Site {
    /// The public record page for one account on one market.
    static func calledRecord(handle: String, symbol: String) -> URL {
        base.appending(path: "x/\(handle)/\(symbol)")
    }
}

extension APIClient {
    /// One symbol's quote, or nil when the site has no quote for it
    /// (`/api/quotes` lists it under `missing` instead).
    func quote(for symbol: String) async throws -> Quote? {
        try await quotes(for: [symbol])[symbol]
    }

    /// The accounts whose calls are plotted on this market. Public.
    func plotted(symbol: String) async throws -> [PlottedRow] {
        let response: PlottedResponse = try await get("api/x/handles", query: ["sym": symbol])
        return response.plotted
    }

    /// One account's record on one market. Public. The route answers a refusal
    /// (404 no chart, 503 did not load, 410 gone) with a body that names it, so
    /// those are read, not thrown.
    func calledRecord(handle: String, symbol: String) async throws -> RecordResponse {
        var components = URLComponents(url: base.appending(path: "api/x/record"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "handle", value: handle), URLQueryItem(name: "sym", value: symbol)]
        var request = URLRequest(url: components.url!)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw APIError.offline
        }
        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
        if let decoded = try? JSONDecoder().decode(RecordResponse.self, from: data) { return decoded }
        throw APIError(status: http.statusCode, body: data) ?? .badResponse
    }
}
// MARK: - End lane parity

// BEGIN lane trade (squad app-transact): wire C, POST /api/swap/build and /api/tx/refresh.
// Unsigned steps come back as JSON; nothing here signs or sends.
extension APIClient: SwapAPI {
    func build(sell: String, buy: String, amountHuman: String, from: String) async throws -> SwapBuildResponse {
        let data = try await postRaw("api/swap/build", [
            "sellToken": sell, "buyToken": buy, "amountHuman": amountHuman, "chainId": "8453", "from": from,
        ])
        return try SwapWire.build(data)
    }

    func refresh(_ recipe: SwapRefreshRecipe, from: String) async throws -> SwapRefreshResponse {
        var body = recipe.params
        body["kind"] = recipe.kind
        body["from"] = from
        return try SwapWire.refresh(try await postRaw("api/tx/refresh", body))
    }

    private func postRaw(_ path: String, _ body: [String: String]) async throws -> Data {
        var request = URLRequest(url: base.appending(path: path))
        request.httpMethod = "POST"
        request.timeoutInterval = 25
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.httpBody = try JSONEncoder().encode(body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw APIError.offline
        }
        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
        if let error = APIError(status: http.statusCode, body: data) { throw error }
        return data
    }
}
// END lane trade

extension APIError {
    /// The site answers errors as `{ "error": "<snake_code>" }`.
    init?(status: Int, body: Data) {
        switch status {
        case 200..<300: return nil
        case 401, 403: self = .unauthorized
        case 429: self = .rateLimited
        default:
            let code = (try? JSONDecoder().decode(ErrorBody.self, from: body))?.error
            if code == "invalid_or_expired" {
                self = .invalidCode
            } else if code == "rate_limited" {
                self = .rateLimited
            } else if code == "too_many_devices" {
                self = .tooManyDevices
            } else {
                self = .http(status)
            }
        }
    }

    private struct ErrorBody: Decodable { let error: String? }
}

/// A request that carries the token is never followed to another host: a
/// redirect elsewhere is refused, so the Authorization header cannot leak.
final class RedirectGuard: NSObject, URLSessionTaskDelegate {
    static func allows(from original: URLRequest?, to next: URLRequest) -> Bool {
        guard let original, original.value(forHTTPHeaderField: "Authorization") != nil else { return true }
        guard let from = original.url, let to = next.url else { return false }
        return from.scheme == to.scheme && from.host == to.host && from.port == to.port
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(Self.allows(from: task.originalRequest, to: request) ? request : nil)
    }
}

extension Array {
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0, !isEmpty else { return isEmpty ? [] : [self] }
        return stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}

// BEGIN lane wallet-core (squad app-transact): wire B, a phone token from a signed message.
// In this file so the routes share `send` (and its `RedirectGuard` session) with the others.
struct SIWENonceResponse: Decodable, Equatable {
    let nonce: String
    let expiresAt: String?
}

extension APIClient {
    /// The base the SIWE message's domain and uri are read from: the API base in use.
    var siweBase: URL { base }

    /// `POST /api/app/siwe/nonce` `{ address }` → `{ nonce, expiresAt }` (5 minutes, one use).
    func siweNonce(address: String) async throws -> SIWENonceResponse {
        try await send("POST", "api/app/siwe/nonce", body: ["address": address])
    }

    /// `POST /api/app/siwe/token` `{ message, signature, deviceName }` → `{ token, address, deviceId }`.
    func siweToken(message: String, signature: String, deviceName: String) async throws -> AppTokenResponse {
        try await send("POST", "api/app/siwe/token", body: ["message": message, "signature": signature, "deviceName": deviceName])
    }
}
// END lane wallet-core

// BEGIN asset chat (2026-12-07): one open room per market. Reading is public and carries no
// token. Posting and removing are the ONE thing this app writes on the site with its device
// token (`/api/app/chat`): words under the account's name, never a trade, a link or a setting.
// In this file so the routes share `send` (and its `RedirectGuard` session) with the others.
extension APIClient {
    func chatRoom(symbol: String) async throws -> ChatRoomResponse {
        try await send("GET", "api/symbol-chat", query: ["symbol": symbol], timeout: 10)
    }

    func postChat(symbol: String, body: String, token: String) async throws -> ChatMessage {
        let response: ChatPostResponse = try await send("POST", "api/app/chat", bearer: token, body: ["symbol": symbol, "body": body])
        return response.message
    }

    func removeChat(id: String, token: String) async throws {
        let _: OKResponse = try await send("DELETE", "api/app/chat", query: ["id": id], bearer: token)
    }
}
// END asset chat

// BEGIN wallet tab (2026-12-01): the wallet's balances and recent transfers, as the
// site's Wallet panel reads them. Public by address; no token goes with it.
extension APIClient: WalletViewReading {
    func walletView(address: String, fresh: Bool) async throws -> WalletView {
        var query = ["address": address]
        if fresh { query["fresh"] = "1" }
        return try await get("api/wallet", query: query)
    }
}
// END wallet tab

// BEGIN apps (2026-12-08): what a wallet holds in the apps it uses, as the site's own apps
// page reads it (`POST /api/splash`). Public by address; no token goes with it, and the
// route only reads. In this file so it shares the `RedirectGuard` session with the others.
extension APIClient: AppsReading {
    func appTiles(address: String, slugs: [String]) async throws -> [AppTile] {
        var request = URLRequest(url: base.appending(path: "api/splash"))
        request.httpMethod = "POST"
        request.timeoutInterval = 25
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.httpBody = try JSONEncoder().encode(AppTilesRequest(address: address, slugs: slugs))
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw APIError.offline
        }
        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
        if let error = APIError(status: http.statusCode, body: data) { throw error }
        guard let decoded = try? JSONDecoder().decode(AppTilesResponse.self, from: data) else { throw APIError.badResponse }
        return decoded.tiles
    }
}
// END apps
