import Foundation
import Testing
@testable import Pantessa

@Suite struct Formatting {
    @Test(arguments: [
        (62_704.7, "$62,704.70"),
        (348.35, "$348.35"),
        (1.0, "$1.00"),
        (0.4321, "$0.4321"),
        (0.004567, "$0.004567"),
        (0.00000812, "$0.00000812"),
        (0.0, "$0.00"),
    ])
    func price(value: Double, expected: String) {
        #expect(Format.price(value) == expected)
    }

    @Test(arguments: [
        (2.2036, "+2.20%"),
        (-1.1632, "−1.16%"),
        (0.0, "0.00%"),
        (0.001, "0.00%"),
        (-0.001, "0.00%"),
    ])
    func percent(value: Double, expected: String) {
        #expect(Format.percent(value) == expected)
    }

    @Test(arguments: [
        (0.0, "$0"),
        (0.45, "$0.45"),
        (12.0, "$12"),
        (45.5, "$45.50"),
        (215.0, "$215"),
        (12_340.0, "$12.3K"),
        (2_500_000.0, "$2.50M"),
    ])
    func usd(value: Double, expected: String) {
        #expect(Format.usd(value) == expected)
    }

    @Test func signedPrice() {
        #expect(Format.signedPrice(15.07) == "+$15.07")
        #expect(Format.signedPrice(-4.1) == "−$4.10")
    }

    @Test func axisPriceDropsCentsOnBigNumbers() {
        #expect(Format.axisPrice(85_000) == "$85,000")
        #expect(Format.axisPrice(348.35) == "$348.35")
    }

    @Test func rate() {
        #expect(Format.rate(24, of: 85) == "28%")
        #expect(Format.rate(0, of: 0) == nil)
    }

    @Test func notANumberReadsAsADash() {
        #expect(Format.price(.nan) == "–")
        #expect(Format.percent(.infinity) == "–")
    }
}

@Suite struct AccessKeys {
    @Test func acceptsARealShapeAndTrimsIt() {
        let key = "yf_" + String(repeating: "a1", count: 32)
        #expect(AccessKey.normalized("  \(key)\n") == key)
        #expect(AccessKey.preview(key) == "yf_a1a1a1a1…")
    }

    @Test(arguments: ["", "yf_123", "sk_" + String(repeating: "a", count: 64), "yf_" + String(repeating: "z", count: 64)])
    func rejectsEverythingElse(candidate: String) {
        #expect(AccessKey.normalized(candidate) == nil)
    }
}

@Suite struct Catalog {
    let catalog = MarketCatalog.bundled

    @Test func bundledListLoads() {
        #expect(catalog.section(.equities).count > 100)
        #expect(catalog.section(.crypto).first?.symbol == "BTC")
        #expect(!catalog.section(.perps).isEmpty)
    }

    @Test func starterWatchlistIsAllListed() {
        for symbol in MarketCatalog.starterWatchlist {
            #expect(catalog.market(symbol) != nil, "\(symbol) is not in markets.json")
        }
    }

    @Test func kinds() {
        #expect(catalog.kind(of: "AAPL") == .equities)
        #expect(catalog.kind(of: "BTC") == .crypto)
        #expect(catalog.kind(of: "HYPE") == .perps)
    }

    @Test func searchPutsSymbolMatchesFirst() {
        #expect(catalog.search("aap").first?.symbol == "AAPL")
        #expect(catalog.search("bitcoin").first?.symbol == "BTC")
        #expect(catalog.search("   ").isEmpty)
    }

    @Test func noSymbolIsListedTwice() {
        let symbols = catalog.all.map(\.symbol)
        #expect(Set(symbols).count == symbols.count)
    }
}

@Suite struct Chunking {
    @Test func splitsAndKeepsOrder() {
        #expect(Array(1...5).chunked(into: 2) == [[1, 2], [3, 4], [5]])
        #expect([Int]().chunked(into: 3).isEmpty)
    }
}
