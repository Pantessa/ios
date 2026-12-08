import Foundation

/// How many decimals a market's price shows: the venue's own price step.
///
/// Nate, 2026-12-08: "the decimals the same as Coinbase". Coinbase prints a market at its
/// product's `quote_increment`, not by the size of the number: UNI steps by 0.0001 and reads
/// "$3.9767", BTC steps by 0.01, DOGE by 0.00001. The table below is that step, as a count of
/// decimals, for every Coinbase market the site charts (website `lib/charts.ts` COINBASE_USD),
/// read off `api.exchange.coinbase.com/products/<SYM>-USD` on 2026-12-08. Opening a Coinbase
/// chart reads its step again (`refresh`), so a step Coinbase changes, or a market the site
/// adds, is followed without a new build.
///
/// A market Coinbase does not list (a perp, a stock, an index) is not here and keeps the
/// size rule in `Format.priceDecimals`.
enum PriceTicks {
    static let seed: [String: Int] = [
        "ETH": 2, "BTC": 2, "SOL": 2, "DOGE": 5, "XRP": 4, "ADA": 5, "AVAX": 3, "DOT": 4, "ATOM": 4, "NEAR": 4,
        "LINK": 3, "UNI": 4, "AAVE": 2, "LDO": 5, "CRV": 4, "COMP": 2, "MKR": 2, "SNX": 5, "MORPHO": 4,
        "ARB": 5, "OP": 5, "POL": 5, "SUI": 4, "APT": 4, "INJ": 3, "TIA": 4, "FIL": 4, "ONDO": 5, "ENA": 5,
        "PEPE": 8, "SHIB": 8, "WLD": 4, "JTO": 4, "JUP": 6, "AERO": 5, "EIGEN": 5,
        "VIRTUAL": 4, "DEGEN": 6, "ZRO": 4, "WELL": 6, "TOSHI": 8, "KAITO": 4, "CLANKER": 2, "SPX": 4,
        "STRK": 5, "PENDLE": 4, "PYTH": 5, "W": 6, "ZEC": 2, "SEI": 5,
    ]

    /// Wrapped forms the site charts as their underlying (website `COINBASE_ALIASES`).
    static let aliases: [String: String] = ["WETH": "ETH", "WBTC": "BTC", "CBBTC": "BTC", "MATIC": "POL"]

    /// The most decimals a step may ask for (Coinbase's finest today is 8).
    static let maxDecimals = 10

    private static let defaultsKey = "priceTicks.v1"
    private static let lock = NSLock()
    /// Steps read from Coinbase on this phone: they win over the seed.
    private static var learned: [String: Int] = {
        let saved = UserDefaults.standard.dictionary(forKey: defaultsKey) as? [String: Int] ?? [:]
        return saved.filter { (0...maxDecimals).contains($0.value) }
    }()
    private static var asked: Set<String> = []

    /// The decimals Coinbase prints this market at, or nil when it is not a Coinbase market.
    static func decimals(for symbol: String?) -> Int? {
        guard let symbol, !symbol.isEmpty else { return nil }
        let key = canonical(symbol)
        lock.lock()
        defer { lock.unlock() }
        return learned[key] ?? seed[key]
    }

    static func canonical(_ symbol: String) -> String {
        let upper = symbol.uppercased()
        return aliases[upper] ?? upper
    }

    /// "0.0001" → 4, "0.01" → 2, "1" → 0, "0.00000001" → 8. Nil for anything that is not a
    /// power of ten at or under one (Coinbase's steps all are).
    static func decimals(ofIncrement text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed == "1" { return 0 }
        guard trimmed.hasPrefix("0.") else { return nil }
        let digits = trimmed.dropFirst(2)
        guard !digits.isEmpty, digits.count <= maxDecimals, digits.last == "1",
              digits.dropLast().allSatisfy({ $0 == "0" })
        else { return nil }
        return digits.count
    }

    /// Takes a step read from the venue. Internal for the tests.
    static func learn(_ decimals: Int, for symbol: String) {
        guard (0...maxDecimals).contains(decimals) else { return }
        let key = canonical(symbol)
        lock.lock()
        learned[key] = decimals
        let copy = learned
        lock.unlock()
        UserDefaults.standard.set(copy, forKey: defaultsKey)
    }

    /// Forgets what this phone read (tests).
    static func reset() {
        lock.lock()
        learned = [:]
        asked = []
        lock.unlock()
        UserDefaults.standard.removeObject(forKey: defaultsKey)
    }

    /// Reads one Coinbase market's step, once a session. Public market data: no key, nothing
    /// about the person is sent. A miss changes nothing.
    static func refresh(symbol: String, session: URLSession = .shared) async {
        let key = canonical(symbol)
        let first = lock.withLock { asked.insert(key).inserted }
        guard first, let url = productURL(key) else { return }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let product = try? JSONDecoder().decode(Product.self, from: data),
              let decimals = decimals(ofIncrement: product.quote_increment)
        else { return }
        learn(decimals, for: key)
    }

    static func productURL(_ symbol: String) -> URL? {
        let key = canonical(symbol)
        guard !key.isEmpty, key.count <= 12, key.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
        return URL(string: "https://api.exchange.coinbase.com/products/\(key)-USD")
    }

    private struct Product: Decodable {
        let quote_increment: String
    }
}
