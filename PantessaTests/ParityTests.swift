import Foundation
import Testing
@testable import Pantessa

// Lane parity (squad ios-tessera, 2026-11-30). Fixtures are real responses
// saved from www.pantessa.com on 2026-11-30:
//   quotes-sky-unknown.json   GET /api/quotes?symbols=SKY,XYZQ
//   x-record-dcinvestor-eth.json  GET /api/x/record?handle=dcinvestor&sym=ETH
//   x-handles-eth.json        GET /api/x/handles?sym=ETH

private final class ParityBundleMarker {}

private func parityFixture(_ name: String) throws -> Data {
    let url = try #require(Bundle(for: ParityBundleMarker.self).url(forResource: name, withExtension: "json"), "missing \(name).json")
    return try Data(contentsOf: url)
}

private func quote(chartable: Bool) -> Quote {
    let json = #"{"last":0.05,"chg":0,"chgPct":0,"asOf":0,"feed":"hyperliquid","session":"24/7","chartable":\#(chartable)}"#
    return try! JSONDecoder().decode(Quote.self, from: Data(json.utf8))
}

private let catalog = MarketCatalog(sections: [
    MarketSection(id: .crypto, title: "Crypto", rows: [
        Market(symbol: "BTC", name: "Bitcoin"), Market(symbol: "ETH", name: "Ethereum"),
    ]),
])

/// Counts calls; answers from a fixed table.
private final class StubLookup: @unchecked Sendable {
    private let lock = NSLock()
    private var _asked: [String] = []
    var asked: [String] { lock.withLock { _asked } }
    let answers: [String: Quote]
    var failure: APIError?
    init(_ answers: [String: Quote], failure: APIError? = nil) { self.answers = answers; self.failure = failure }
    func callAsFunction(_ symbol: String) async throws -> Quote? {
        lock.withLock { _asked.append(symbol) }
        if let failure { throw failure }
        return answers[symbol]
    }
}

@Suite struct ParityDecoding {
    @Test func quotesForAChartedAndAnUnknownSymbol() throws {
        let response = try JSONDecoder().decode(QuotesResponse.self, from: try parityFixture("quotes-sky-unknown"))
        let sky = try #require(response.quotes["SKY"])
        #expect(sky.chartable)
        #expect(sky.feed == "hyperliquid")
        #expect(response.quotes["XYZQ"] == nil)
    }

    @Test func aReadyRecord() throws {
        let response = try JSONDecoder().decode(RecordResponse.self, from: try parityFixture("x-record-dcinvestor-eth"))
        guard case .ready(let record) = response else { Issue.record("not ready"); return }
        #expect(record.handle == "dcinvestor")
        #expect(record.symbol == "ETH")
        #expect(record.scanned)
        #expect(record.verified == nil)
        #expect(record.words.standing.hasPrefix("Not verified"))
        let t = record.tally
        #expect(t.right + t.wrong + t.flat + t.open == t.total)
        #expect(!record.calls.isEmpty)
        let newest = record.newestFirst
        #expect(zip(newest, newest.dropFirst()).allSatisfy { $0.postedAt >= $1.postedAt })
        #expect(newest.first?.postURL?.host() == "x.com")
    }

    @Test func everyOtherStatus() throws {
        let unscanned = #"{"status":"unscanned","handle":"dcinvestor","symbol":"SKY","canScan":false,"reason":"Starting a new scan needs a sign-in."}"#
        #expect(try JSONDecoder().decode(RecordResponse.self, from: Data(unscanned.utf8)) == .unscanned(reason: "Starting a new scan needs a sign-in."))
        let scanning = #"{"status":"scanning","handle":"a","symbol":"ETH","scanId":"1","progress":"Reading @a's posts about ETH"}"#
        #expect(try JSONDecoder().decode(RecordResponse.self, from: Data(scanning.utf8)) == .scanning(progress: "Reading @a's posts about ETH"))
        let refused = #"{"status":"refused","reason":"XYZQ has no chart here, so there is nothing to pin a post to.","next":[{"label":"Markets","href":"/"}]}"#
        #expect(try JSONDecoder().decode(RecordResponse.self, from: Data(refused.utf8)) == .refused(reason: "XYZQ has no chart here, so there is nothing to pin a post to."))
    }

    @Test func plottedAccountsOnAMarket() throws {
        let rows = try JSONDecoder().decode(PlottedResponse.self, from: try parityFixture("x-handles-eth")).plotted
        #expect(rows.contains { $0.handle == "dcinvestor" && $0.symbol == "ETH" && $0.calls > 0 })
    }
}

@Suite @MainActor struct LiveSearchRule {
    @Test func whatLooksLikeATicker() {
        #expect(LiveSearch.looksLikeTicker("SKY"))
        #expect(LiveSearch.looksLikeTicker("1000PEPE"))
        #expect(!LiveSearch.looksLikeTicker("S"))
        #expect(!LiveSearch.looksLikeTicker("ABCDEFGHIJK"))
        #expect(!LiveSearch.looksLikeTicker("bit coin"))
        #expect(!LiveSearch.looksLikeTicker("SKY-USD"))
    }

    @Test func asksOnlyWhenTheBundledListHasNoExactSymbol() {
        #expect(LiveSearch.symbolToAsk("sky", catalog: catalog) == "SKY")
        #expect(LiveSearch.symbolToAsk("ETH", catalog: catalog) == nil)
        #expect(LiveSearch.symbolToAsk("Ethereum classic", catalog: catalog) == nil)
    }

    @Test func aChartedSymbolIsFound() async {
        let stub = StubLookup(["SKY": quote(chartable: true)])
        let live = LiveSearch(pause: .zero) { try await stub($0) }
        await live.update(text: "sky", catalog: catalog)
        #expect(live.state == .found(Market(symbol: "SKY", name: "SKY")))
        #expect(stub.asked == ["SKY"])
    }

    @Test func aBundledSymbolNeverAsksTheNetwork() async {
        let stub = StubLookup([:])
        let live = LiveSearch(pause: .zero) { try await stub($0) }
        await live.update(text: "BTC", catalog: catalog)
        await live.update(text: "eth", catalog: catalog)
        await live.update(text: "bit coin", catalog: catalog)
        await live.update(text: "", catalog: catalog)
        #expect(live.state == .idle)
        #expect(stub.asked.isEmpty)
    }

    @Test func anUnknownSymbolSaysSo() async {
        let stub = StubLookup(["NOPE": quote(chartable: false)])
        let live = LiveSearch(pause: .zero) { try await stub($0) }
        await live.update(text: "XYZQ", catalog: catalog)
        #expect(live.state == .unknown("XYZQ"))
        await live.update(text: "NOPE", catalog: catalog)
        #expect(live.state == .unknown("NOPE"))
        #expect(LiveSearch.unknownMessage("XYZQ") == "Pantessa does not chart XYZQ.")
    }

    @Test func aFailureIsNotCalledUnknown() async {
        let stub = StubLookup([:], failure: .offline)
        let live = LiveSearch(pause: .zero) { try await stub($0) }
        await live.update(text: "SKY", catalog: catalog)
        #expect(live.state == .failed(APIError.offline.message))
    }

    @Test func aCancelledPauseAsksNothing() async {
        let stub = StubLookup(["SKY": quote(chartable: true)])
        // An hour, so a slow CI runner cannot reach the end of the pause before the cancel.
        let live = LiveSearch(pause: .seconds(3600)) { try await stub($0) }
        let task = Task { await live.update(text: "SKY", catalog: catalog) }
        try? await Task.sleep(for: .milliseconds(50))
        task.cancel()
        await task.value
        #expect(stub.asked.isEmpty)
        #expect(live.state == .looking("SKY"))
    }
}

@Suite @MainActor struct FoundMarketsInTheWatchlist {
    @Test func aWatchedSymbolOutsideTheBundledListStays() {
        let name = "parity-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let store = MarketsStore(catalog: catalog, defaults: defaults)
        store.toggleWatch("SKY")
        #expect(store.watched.map(\.symbol).contains("SKY"))
        #expect(store.market(for: "SKY") == Market(symbol: "SKY", name: "SKY"))
        store.remember(Market(symbol: "SKY", name: "Sky"))
        let relaunched = MarketsStore(catalog: catalog, defaults: defaults)
        #expect(relaunched.watched.last == Market(symbol: "SKY", name: "Sky"))
    }
}
