import Foundation

// The live price on a chart (Nate, 2026-12-08: "when a user is looking at an asset page …
// a realtime price fluctuating").
//
// The site's quote route is read every 20 seconds and its own answer is up to 15 seconds old,
// so a price on a chart could be half a minute behind. While a chart is on screen the app
// now also listens to the venue's own public trade stream for that one market, the way the
// website's pages do from the browser (website `lib/depth-feed.ts`, `lib/tape-feed.ts`):
//
//   Coinbase     wss://ws-feed.exchange.coinbase.com   `ticker` for <SYM>-USD (every trade)
//   Hyperliquid  wss://api.hyperliquid.xyz/ws          `trades` for the coin
//
// Both are keyless market data. The app sends the market's name and nothing about the
// person: no token, no address, no identifier. Stocks and indexes have no public stream
// here and stay on the poll. The poll keeps running either way: it is the fallback when a
// socket will not open, and it carries the day's reference price.
//
// This file is the venues' wire shapes and the socket. `ChartStore` decides what a tick does.

/// One trade's price, at the venue's own time.
struct LiveTick: Equatable {
    let price: Double
    let time: Date
}

/// Where a market's trades stream from.
enum LiveVenue: Equatable {
    case coinbase(product: String)
    case hyperliquid(coin: String)

    /// The venue behind a quote, from the feed the site's quote names. Nil: no stream (a
    /// stock, an index, an unknown feed), the poll is all there is.
    static func of(feed: String?, symbol: String) -> LiveVenue? {
        let name = PriceTicks.canonical(symbol)
        guard !name.isEmpty, name.count <= 16, name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
        switch feed?.lowercased() {
        case "coinbase": return .coinbase(product: "\(name)-USD")
        case "hyperliquid": return .hyperliquid(coin: name)
        default: return nil
        }
    }

    /// The feed name the site gives candles and quotes from this venue.
    var feed: String {
        switch self {
        case .coinbase: return "coinbase"
        case .hyperliquid: return "hyperliquid"
        }
    }

    var url: URL {
        switch self {
        case .coinbase: return URL(string: "wss://ws-feed.exchange.coinbase.com")!
        case .hyperliquid: return URL(string: "wss://api.hyperliquid.xyz/ws")!
        }
    }

    /// What to send once the socket is open.
    var subscribe: [String] {
        switch self {
        case .coinbase(let product):
            // `heartbeat` is one small message a second: it tells a quiet market from a dead socket.
            return [Self.json(["type": "subscribe", "product_ids": [product], "channels": ["ticker", "heartbeat"]])]
        case .hyperliquid(let coin):
            return [Self.json(["method": "subscribe", "subscription": ["type": "trades", "coin": coin]])]
        }
    }

    /// A message to send on a timer so the venue keeps a quiet socket (Hyperliquid drops one
    /// after a minute; it answers each ping with a pong).
    var ping: (message: String, every: TimeInterval)? {
        switch self {
        case .coinbase: return nil
        case .hyperliquid: return (Self.json(["method": "ping"]), 20)
        }
    }

    /// No message of any kind for this long means the socket is dead: close it and reconnect.
    var quietLimit: TimeInterval {
        switch self {
        case .coinbase: return 15
        case .hyperliquid: return 50
        }
    }

    /// A first trade further than this from the polled price is another market answering to
    /// the same name (Hyperliquid spells some coins its own way: kPEPE, xyz:GOLD). Coinbase's
    /// product is spelled exactly, so nothing is refused there.
    var firstTickTolerance: Double? {
        switch self {
        case .coinbase: return nil
        case .hyperliquid: return 0.05
        }
    }

    private static func json(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }
}

/// What one message from a venue means.
enum LiveMessage: Equatable {
    /// Trades for the market asked for, oldest first.
    case ticks([LiveTick])
    /// The venue will not stream this market (it does not list it). Do not ask again.
    case refused(String)
    /// Anything else: an acknowledgement, a heartbeat, another market.
    case other
}

/// The venue said no to this market. The chart stays on the poll.
struct LiveRefused: Error, Equatable {
    let reason: String
}

/// Nothing arrived for `LiveVenue.quietLimit`.
struct LiveQuiet: Error {}

/// A market's trades as they happen. Injected into `ChartStore` so tests script it.
typealias LiveSource = @Sendable (LiveVenue) -> AsyncThrowingStream<LiveTick, Error>

enum LiveFeed {
    /// Reads one text message. Pure: the tests pin both venues' shapes.
    static func parse(_ text: String, venue: LiveVenue, now: Date = Date()) -> LiveMessage {
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return .other }
        switch venue {
        case .coinbase(let product):
            switch object["type"] as? String {
            case "ticker":
                guard object["product_id"] as? String == product, let price = number(object["price"]) else { return .other }
                return .ticks([LiveTick(price: price, time: (object["time"] as? String).flatMap(venueTime) ?? now)])
            case "error":
                let words = [object["message"], object["reason"]].compactMap { $0 as? String }.joined(separator: ": ")
                return .refused(words.isEmpty ? "error" : words)
            default:
                return .other
            }
        case .hyperliquid(let coin):
            switch object["channel"] as? String {
            case "trades":
                guard let rows = object["data"] as? [[String: Any]] else { return .other }
                let ticks: [LiveTick] = rows.compactMap { row in
                    guard row["coin"] as? String == coin, let price = number(row["px"]) else { return nil }
                    let ms = (row["time"] as? NSNumber)?.doubleValue
                    return LiveTick(price: price, time: ms.map { Date(timeIntervalSince1970: $0 / 1000) } ?? now)
                }
                return ticks.isEmpty ? .other : .ticks(ticks.sorted { $0.time < $1.time })
            case "error":
                return .refused(object["data"] as? String ?? "error")
            default:
                return .other
            }
        }
    }

    /// A venue's price field: a decimal string (both venues) or a number. Positive and finite, or nil.
    private static func number(_ value: Any?) -> Double? {
        let parsed: Double?
        if let text = value as? String { parsed = Double(text) } else { parsed = (value as? NSNumber)?.doubleValue }
        guard let parsed, parsed.isFinite, parsed > 0 else { return nil }
        return parsed
    }

    /// "2026-12-08T13:08:03.492079Z": Coinbase stamps trades to the microsecond, which the
    /// system's ISO parser does not take, so the fraction is read by hand.
    static func venueTime(_ text: String) -> Date? {
        guard text.hasSuffix("Z") else { return Format.parseDate(text) }
        let body = text.dropLast()
        let parts = body.split(separator: ".", maxSplits: 1)
        guard let whole = parts.first, let base = Format.parseDate(String(whole) + "Z") else { return nil }
        guard parts.count == 2, let fraction = Double("0." + parts[1]) else { return base }
        return base.addingTimeInterval(fraction)
    }

    /// The real stream: one socket for one market, open until the caller stops reading. Ends
    /// by throwing: `LiveRefused` when the venue does not list the market, anything else when
    /// the socket drops (the caller waits and opens another). Only the newest trade is kept
    /// for a reader that is busy, so a burst costs one screen update, not a hundred.
    static let source: LiveSource = { venue in
        // Opening a Coinbase chart also reads that market's price step again (once a session),
        // so the decimals follow Coinbase if it changes them.
        if case .coinbase(let product) = venue, let symbol = product.split(separator: "-").first {
            Task.detached(priority: .utility) { await PriceTicks.refresh(symbol: String(symbol)) }
        }
        return AsyncThrowingStream(LiveTick.self, bufferingPolicy: .bufferingNewest(1)) { continuation in
            let socket = URLSession.shared.webSocketTask(with: venue.url)
            socket.maximumMessageSize = 1 << 20
            let reader = Task {
                socket.resume()
                do {
                    for message in venue.subscribe { try await socket.send(.string(message)) }
                    try await withThrowingTaskGroup(of: Void.self) { group in
                        if let ping = venue.ping {
                            group.addTask {
                                while true {
                                    try await Task.sleep(for: .seconds(ping.every))
                                    try await socket.send(.string(ping.message))
                                }
                            }
                        }
                        group.addTask {
                            while true {
                                guard case .string(let text) = try await receive(socket, within: venue.quietLimit) else { continue }
                                switch parse(text, venue: venue) {
                                case .ticks(let ticks): if let last = ticks.last { continuation.yield(last) }
                                case .refused(let reason): throw LiveRefused(reason: reason)
                                case .other: break
                                }
                            }
                        }
                        defer { group.cancelAll() }
                        try await group.next()
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
                socket.cancel(with: .goingAway, reason: nil)
            }
            continuation.onTermination = { _ in
                reader.cancel()
                socket.cancel(with: .goingAway, reason: nil)
            }
        }
    }

    /// What a chart screen listens to: the real stream, unless a Debug build was launched with
    /// `-liveTicks NO` (screenshots that must not change between two runs).
    static var forCharts: LiveSource? {
        #if DEBUG
        if !DebugLaunch.liveTicks { return nil }
        #endif
        return source
    }

    /// The next message, or `LiveQuiet` after `seconds` of none. The socket is closed on the
    /// way out of a timeout, which is also what ends the pending read.
    private static func receive(_ socket: URLSessionWebSocketTask, within seconds: TimeInterval) async throws -> URLSessionWebSocketTask.Message {
        try await withThrowingTaskGroup(of: URLSessionWebSocketTask.Message.self) { group in
            group.addTask { try await socket.receive() }
            group.addTask {
                try await Task.sleep(for: .seconds(seconds))
                socket.cancel(with: .goingAway, reason: nil)
                throw LiveQuiet()
            }
            defer { group.cancelAll() }
            guard let message = try await group.next() else { throw LiveQuiet() }
            return message
        }
    }
}

/// A trade folded into the candle it belongs to.
enum LiveCandle {
    /// The series with `tick` in it, or nil when nothing changes. A trade inside the newest
    /// candle moves its close (and its high or low). A trade in the candle right after it
    /// opens that candle, so a new minute does not wait for the next poll; the poll then
    /// replaces it with the venue's own. Anything else (older than the newest candle, or past
    /// a gap) is left for the poll.
    static func fold(_ tick: LiveTick, into candles: [Candle], timeframe: Timeframe) -> [Candle]? {
        guard tick.price.isFinite, tick.price > 0, let last = candles.last else { return nil }
        let t = tick.time.timeIntervalSince1970
        // A month's length is its own (`end(ofCandleAt:)`); every other frame is fixed.
        let end = timeframe.end(ofCandleAt: last.t)
        if t < last.t { return nil }
        if t < end {
            guard last.c != tick.price else { return nil }
            var out = candles
            out[out.count - 1] = Candle(t: last.t, o: last.o, h: max(last.h, tick.price), l: min(last.l, tick.price),
                                        c: tick.price, v: last.v)
            return out
        }
        if t < timeframe.end(ofCandleAt: end) {
            return candles + [Candle(t: end, o: tick.price, h: tick.price, l: tick.price, c: tick.price, v: 0)]
        }
        return nil
    }
}
