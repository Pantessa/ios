import Foundation
import Testing
@testable import Pantessa

/// The quotes, candles, sparks and board fixtures are real responses saved from
/// www.pantessa.com on 2026-11-19. `creator-links.json` is hand-built from the
/// route's source (app/api/intent-links/route.ts), because that route needs a
/// signed-in creator.
private final class BundleMarker {}

private func fixture(_ name: String) throws -> Data {
    let bundle = Bundle(for: BundleMarker.self)
    let url = try #require(bundle.url(forResource: name, withExtension: "json"), "missing fixture \(name).json")
    return try Data(contentsOf: url)
}

private func decode<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
    try JSONDecoder().decode(type, from: try fixture(name))
}

@Suite struct QuoteDecoding {
    @Test func readsEveryFeed() throws {
        let response = try decode(QuotesResponse.self, "quotes")
        #expect(Set(response.quotes.keys) == ["BTC", "ETH", "AAPL", "HYPE"])

        let aapl = try #require(response.quotes["AAPL"])
        #expect(aapl.last == 348.35)
        #expect(aapl.chgPct < 0)
        #expect(aapl.session == "open")
        #expect(aapl.feed == "robinhood")

        let btc = try #require(response.quotes["BTC"])
        #expect(btc.session == "24/7")
        #expect(btc.asOfDate.timeIntervalSince1970 == 1_795_107_614.418)
    }

    @Test func toleratesMissingOptionalFields() throws {
        let json = Data(#"{"quotes":{"X":{"last":1.5}}}"#.utf8)
        let quote = try #require(try JSONDecoder().decode(QuotesResponse.self, from: json).quotes["X"])
        #expect(quote.last == 1.5)
        #expect(quote.chgPct == 0)
        #expect(quote.dayHigh == nil)
    }
}

@Suite struct CandleDecoding {
    @Test func cryptoHourly() throws {
        let response = try decode(CandlesResponse.self, "candles-btc-1h")
        #expect(response.symbol == "BTC")
        #expect(response.candles.count == 180)
        #expect(response.error == nil)

        let times = response.candles.map(\.t)
        #expect(times == times.sorted(), "candles arrive oldest first")
        #expect(times[1] - times[0] == 3600)

        for candle in response.candles {
            #expect(candle.h >= max(candle.o, candle.c))
            #expect(candle.l <= min(candle.o, candle.c))
        }
    }

    @Test func stockDaily() throws {
        let response = try decode(CandlesResponse.self, "candles-aapl-1d")
        #expect(response.source == "robinhood")
        #expect(response.candles.count == 180)
        #expect(response.candles.last?.c == 352.45)
    }

    @Test func feedDownStillDecodes() throws {
        let json = Data(#"{"symbol":"ZZZ","candles":[],"last":null,"changePct24h":null,"error":"feed unavailable"}"#.utf8)
        let response = try JSONDecoder().decode(CandlesResponse.self, from: json)
        #expect(response.candles.isEmpty)
        #expect(response.error == "feed unavailable")
    }
}

@Suite struct SparkAndBoardDecoding {
    @Test func sparks() throws {
        let response = try decode(SparksResponse.self, "sparks")
        #expect(response.sparks["BTC"]?.count == 8)
    }

    @Test func board() throws {
        let board = try decode(BoardResponse.self, "board").board
        let top = try #require(board.byMoved.first)
        #expect(top.slug == "8chpvmy5")
        #expect(top.movedUsd == 215)
        #expect(top.claims == 24)
        #expect(top.opens == 85)
        #expect(top.publicURL.absoluteString == "https://www.pantessa.com/i/8chpvmy5")
        #expect(board.byRecent.count == 10)
    }
}

@Suite struct CreatorLinksDecoding {
    @Test func linksAndEarnings() throws {
        let response = try decode(CreatorLinksResponse.self, "creator-links")
        #expect(response.links.count == 2)

        let first = response.links[0]
        #expect(first.funnel.open == 85)
        #expect(first.funnel.settled == 22)
        #expect(first.earnedUsd == 0.45)
        #expect(first.createdAt != nil, "ISO date with fractional seconds")
        #expect(first.expiresAt == nil)

        let second = response.links[1]
        #expect(second.createdAt != nil, "ISO date without fractional seconds")
        #expect(second.expiresAt != nil)
        #expect(second.maxSigns == 100)

        #expect(response.earnings.claimableUsd == 0.15)
        #expect(response.earnings.minClaimUsd == 10)
        #expect(response.earnings.weekly.map(\.weekStart) == ["2026-11-16", "2026-11-09"])
        #expect(response.earnings.weekly[0].date != nil)
    }

    @Test func totalFunnelAddsEveryLink() throws {
        let total = try decode(CreatorLinksResponse.self, "creator-links").totalFunnel
        #expect(total.open == 88)
        #expect(total.signed == 24)
        #expect(total.valueUsd == 215)
    }

    @Test func aBareLinkStillDecodes() throws {
        let json = Data(#"{"links":[{"slug":"abc12345"}],"earnings":{}}"#.utf8)
        let response = try JSONDecoder().decode(CreatorLinksResponse.self, from: json)
        #expect(response.links[0].funnel == LinkFunnel())
        #expect(response.earnings.weekly.isEmpty)
    }
}
