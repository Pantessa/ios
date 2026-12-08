import Foundation
import Observation

// The asset page's trade, slice 1. The phone's small client for the site's route table.
//
// WHAT LEAVES THE PHONE: two GETs to pantessa.com. The first carries the market's ticker,
// the size in dollars and the price the chart shows. The second, only when a wallet is
// connected, adds that wallet's PUBLIC address, as the Wallet tab's own read does.
// WHAT NEVER LEAVES: the account's `yfa_` token, a cookie, a signature, the person's words
// (there are none here: the size is digits).
//
// Nothing here builds, signs or opens anything. An answer is data to show.

/// What carries a read to the site. Injected, so a test never touches the network.
protocol IntentTransport: Sendable {
    func get(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// Why there is no route table. Each is a state the page draws.
enum IntentFailure: Error, Equatable, Sendable {
    case offline
    case slow
    case down
    /// The site has no venue map for this market (404).
    case noMarket
    case unreadable

    var title: String {
        switch self {
        case .offline: return "You are offline"
        case .slow: return "That took too long"
        case .down: return "Pantessa is not answering right now"
        case .noMarket: return "Pantessa has no way to trade this market yet"
        case .unreadable: return "The answer could not be read"
        }
    }

    var detail: String {
        switch self {
        case .offline: return "Nothing was lost. Try again when you are back."
        case .slow, .down: return "Nothing was lost. Try again in a moment."
        case .noMarket: return "It is here to chart. Nothing was sent."
        case .unreadable: return "This version of the app did not understand what came back. Try again."
        }
    }

    var canRetry: Bool { self != .noMarket }
}

struct IntentClient: Sendable {
    static let routesPath = "api/markets/routes"
    static let fundingPath = "api/markets/routes/funding"
    static let timeout: TimeInterval = 30
    /// An answer larger than this is not read.
    static let answerMax = 400_000

    let base: URL
    let transport: IntentTransport
    /// This launch runs on a stand-in wallet (a simulator, a test, a screenshot run), whose
    /// address is made up. A made-up address never goes to the live site (`TalkClient`'s rule).
    let madeUpWallet: Bool

    init(base: URL = Site.apiBase, transport: IntentTransport, madeUpWallet: Bool = TalkClient.onStandInWallet) {
        self.base = base
        self.transport = transport
        self.madeUpWallet = madeUpWallet
    }

    /// `…/api/markets/routes?symbol=BTC&amount=50&last=47662.08`. The price is the one the
    /// chart shows, so the site sizes its rows at the number the person is looking at.
    func routesURL(_ wish: IntentWish, last: Double?) -> URL {
        var items = [URLQueryItem(name: "symbol", value: wish.symbol), URLQueryItem(name: "amount", value: wish.digits)]
        if let last, last.isFinite, last > 0 { items.append(URLQueryItem(name: "last", value: String(last))) }
        return url(Self.routesPath, items)
    }

    /// `…/api/markets/routes/funding?symbol=&amount=&address=0x…`, or nil when there is no
    /// address fit to send: a buy only, a plain EVM address only (`TalkBody.address`), and
    /// never a stand-in wallet's made-up one over the real network.
    func fundingURL(_ wish: IntentWish, address: String?) -> URL? {
        guard wish.side == .buy, let address = TalkBody.address(address),
              TalkClient.sendsWallet(live: transport is IntentLive, madeUpWallet: madeUpWallet) else { return nil }
        return url(Self.fundingPath, [
            URLQueryItem(name: "symbol", value: wish.symbol), URLQueryItem(name: "amount", value: wish.digits),
            URLQueryItem(name: "address", value: address),
        ])
    }

    private func url(_ path: String, _ items: [URLQueryItem]) -> URL {
        var components = URLComponents(url: base.appending(path: path), resolvingAgainstBaseURL: false)!
        components.queryItems = items
        return components.url ?? base.appending(path: path)
    }

    /// A plain GET. No `Authorization`, no cookie: both routes are public.
    static func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.httpShouldHandleCookies = false
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    /// Every venue that can do this wish.
    func ways(_ wish: IntentWish, last: Double?) async throws -> IntentWays {
        let (data, response) = try await send(routesURL(wish, last: last))
        switch response.statusCode {
        case 200..<300: break
        case 404: throw IntentFailure.noMarket
        case 500...: throw IntentFailure.down
        default: throw IntentFailure.unreadable
        }
        guard data.count <= Self.answerMax, let ways = IntentWays.read(data, wish: wish) else { throw IntentFailure.unreadable }
        return ways
    }

    /// What this wallet can bring from another chain. A second, softer read: when it
    /// fails the page simply has no such rows, and says nothing untrue.
    func funding(_ wish: IntentWish, address: String?) async -> [IntentWay]? {
        guard let url = fundingURL(wish, address: address),
              let (data, response) = try? await send(url), (200..<300).contains(response.statusCode),
              data.count <= Self.answerMax else { return nil }
        return IntentWays.readFunding(data, wish: wish)
    }

    private func send(_ url: URL) async throws -> (Data, HTTPURLResponse) {
        do {
            return try await transport.get(Self.request(url))
        } catch is CancellationError {
            throw CancellationError()
        } catch let failure as IntentFailure {
            throw failure
        } catch let error as URLError {
            switch error.code {
            case .cancelled: throw CancellationError()
            case .timedOut: throw IntentFailure.slow
            default: throw IntentFailure.offline
            }
        } catch {
            throw IntentFailure.offline
        }
    }
}

/// The real transport: its own session with no cookie jar, no cache and no credential
/// store, which follows a redirect only inside the host it was sent to (`TalkLive`'s rules).
struct IntentLive: IntentTransport {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = IntentClient.timeout
        config.timeoutIntervalForResource = IntentClient.timeout + 15
        config.waitsForConnectivity = false
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        config.httpAdditionalHeaders = ["User-Agent": "Pantessa-iOS/\(version) (iPhone; native app)"]
        return URLSession(configuration: config, delegate: TalkLive.SameHost(), delegateQueue: nil)
    }()

    func get(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        // A test process never reaches the site, whatever it builds by mistake.
        guard !TalkLive.underTest else { throw IntentFailure.offline }
        let (data, response) = try await Self.session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw IntentFailure.unreadable }
        return (data, http)
    }
}

// MARK: - One look at how a wish gets done

@MainActor @Observable
final class IntentStore {
    enum Phase: Equatable {
        case idle
        case loading
        case ready
        case failed(IntentFailure)
    }

    private(set) var phase: Phase = .idle
    private(set) var wish: IntentWish?
    private(set) var ways = IntentWays()
    /// Money on another chain this wallet can bring over for a buy.
    private(set) var bring: [IntentWay] = []

    @ObservationIgnored private let client: IntentClient
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private var last: Double?
    @ObservationIgnored private var address: String?

    init(client: IntentClient) {
        self.client = client
    }

    /// Read how `wish` gets done. `last` is the chart's price; `address` the wallet's
    /// public address, when one is connected.
    func look(_ wish: IntentWish, last: Double?, address: String?) {
        self.wish = wish
        self.last = last
        self.address = address
        ways = IntentWays()
        bring = []
        run()
    }

    func retry() {
        guard case .failed(let failure) = phase, failure.canRetry, wish != nil else { return }
        run()
    }

    /// Back to the entry: stop waiting for an answer nobody will read.
    func leave() {
        running?.cancel()
        running = nil
        phase = .idle
        wish = nil
    }

    private func run() {
        guard let wish else { return }
        running?.cancel()
        phase = .loading
        running = Task { [client, last, address] in
            async let funding = client.funding(wish, address: address)
            let result: Result<IntentWays, IntentFailure>
            do {
                result = .success(try await client.ways(wish, last: last))
            } catch is CancellationError {
                return
            } catch let failure as IntentFailure {
                result = .failure(failure)
            } catch {
                result = .failure(.offline)
            }
            let brought = await funding
            guard !Task.isCancelled, self.wish == wish else { return }
            running = nil
            switch result {
            case .success(let ways):
                self.ways = ways
                bring = brought ?? []
                phase = .ready
            case .failure(let failure):
                phase = .failed(failure)
            }
        }
    }
}
