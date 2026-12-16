import Foundation

// The shapes below mirror the JSON served by https://www.pantessa.com.
// Sources in the website repo: lib/watchlists.ts (Quote), lib/charts.ts (Candle),
// app/api/charts/candles/route.ts, app/api/intent-links/route.ts, lib/links-board.ts.
// Decoding is lenient on purpose: a field the site adds or drops must not blank a screen.

// MARK: - Quotes

struct Quote: Decodable, Equatable {
    let last: Double
    let chg: Double
    let chgPct: Double
    /// Milliseconds since 1970.
    let asOf: Double
    let feed: String
    /// "open", "closed" or "24/7".
    let session: String
    let chartable: Bool
    let prevClose: Double?
    let dayHigh: Double?
    let dayLow: Double?

    var asOfDate: Date { Date(timeIntervalSince1970: asOf / 1000) }

    private enum CodingKeys: String, CodingKey {
        case last, chg, chgPct, asOf, feed, session, chartable, prevClose, dayHigh, dayLow
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        last = try c.decode(Double.self, forKey: .last)
        chg = try c.decodeIfPresent(Double.self, forKey: .chg) ?? 0
        chgPct = try c.decodeIfPresent(Double.self, forKey: .chgPct) ?? 0
        asOf = try c.decodeIfPresent(Double.self, forKey: .asOf) ?? 0
        feed = try c.decodeIfPresent(String.self, forKey: .feed) ?? ""
        session = try c.decodeIfPresent(String.self, forKey: .session) ?? ""
        chartable = try c.decodeIfPresent(Bool.self, forKey: .chartable) ?? true
        prevClose = try c.decodeIfPresent(Double.self, forKey: .prevClose)
        dayHigh = try c.decodeIfPresent(Double.self, forKey: .dayHigh)
        dayLow = try c.decodeIfPresent(Double.self, forKey: .dayLow)
    }

    private init(last: Double, chg: Double, chgPct: Double, asOf: Double, feed: String, session: String,
                 chartable: Bool, prevClose: Double?, dayHigh: Double?, dayLow: Double?) {
        self.last = last; self.chg = chg; self.chgPct = chgPct; self.asOf = asOf; self.feed = feed
        self.session = session; self.chartable = chartable
        self.prevClose = prevClose; self.dayHigh = dayHigh; self.dayLow = dayLow
    }

    /// This quote with a newer last price (a live trade, `Chart/Live`). The day's change is
    /// measured from the same reference the site used (`last - chg`), so the price, the dollar
    /// change and the percent keep agreeing with each other.
    func with(last price: Double, at time: Date) -> Quote {
        guard price.isFinite, price > 0 else { return self }
        let reference = last - chg
        let change = reference > 0 ? price - reference : chg
        return Quote(last: price, chg: change, chgPct: reference > 0 ? change / reference * 100 : chgPct,
                     asOf: max(asOf, time.timeIntervalSince1970 * 1000), feed: feed, session: session, chartable: chartable,
                     prevClose: prevClose, dayHigh: dayHigh.map { max($0, price) }, dayLow: dayLow.map { min($0, price) })
    }
}

struct QuotesResponse: Decodable {
    let quotes: [String: Quote]
}

struct SparksResponse: Decodable {
    let sparks: [String: [Double]]
}

// MARK: - Candles

enum Timeframe: String, CaseIterable, Identifiable {
    case m1 = "1m"
    case m15 = "15m"
    case h1 = "1h"
    case h4 = "4h"
    case d1 = "1d"
    /// A week and a month are built on the phone from daily candles (`CandleFold`), as the
    /// website's chart builds them: the route serves nothing longer than a day.
    case w1 = "1w"
    case mo1 = "1mo"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .m1: return "1m"
        case .m15: return "15m"
        case .h1: return "1H"
        case .h4: return "4H"
        case .d1: return "1D"
        case .w1: return "1W"
        // Not "1M": it would sit in the same row as "1m", a minute.
        case .mo1: return "1Mo"
        }
    }

    /// The frame asked of the candles route: a week or a month is read as days and folded.
    var served: Timeframe { isCalendarFold ? .d1 : self }

    /// A week or a month: candles folded from daily ones, on UTC calendar boundaries.
    var isCalendarFold: Bool { self == .w1 || self == .mo1 }

    /// How often the chart re-reads its candles, in seconds.
    var refreshInterval: TimeInterval {
        switch self {
        case .m1: return 20
        case .m15: return 45
        default: return 60
        }
    }
}

struct Candle: Decodable, Equatable, Identifiable {
    /// Unix seconds at the candle's open.
    let t: Double
    let o: Double
    let h: Double
    let l: Double
    let c: Double
    let v: Double

    var id: Double { t }
    var date: Date { Date(timeIntervalSince1970: t) }
    var isUp: Bool { c >= o }

    private enum CodingKeys: String, CodingKey { case t, o, h, l, c, v }

    init(t: Double, o: Double, h: Double, l: Double, c: Double, v: Double) {
        self.t = t; self.o = o; self.h = h; self.l = l; self.c = c; self.v = v
    }

    init(from decoder: Decoder) throws {
        let k = try decoder.container(keyedBy: CodingKeys.self)
        t = try k.decode(Double.self, forKey: .t)
        o = try k.decode(Double.self, forKey: .o)
        h = try k.decode(Double.self, forKey: .h)
        l = try k.decode(Double.self, forKey: .l)
        c = try k.decode(Double.self, forKey: .c)
        v = try k.decodeIfPresent(Double.self, forKey: .v) ?? 0
    }
}

struct CandlesResponse: Decodable {
    let symbol: String
    let label: String?
    let source: String?
    let feed: String?
    let tf: String?
    let candles: [Candle]
    let last: Double?
    let changePct24h: Double?
    /// Set (with an empty `candles`) when the upstream feed is down. The route still returns 200.
    let error: String?
    // BEGIN lane history (squad ios-chart)
    /// With `?warmup=1`: the candles before the window (oldest first), from the same feed. Absent
    /// when the deep read missed or came from another feed.
    var warmup: [Candle]? = nil
    // END lane history
}

// BEGIN lane history (squad ios-chart)
/// `GET /api/charts/candles?symbol=&tf=&before=<unix s>`: one older page.
struct OlderCandlesResponse: Decodable {
    var source: String? = nil
    /// The feed that served the page. A page from another feed than the series' is refused.
    var feed: String? = nil
    /// Ascending; every candle opened strictly before `before`.
    var older: [Candle] = []
    /// The feed holds nothing older. Absent (with `error`) when the feed was down: retry later.
    var exhausted: Bool? = nil
    var error: String? = nil

    private enum CodingKeys: String, CodingKey { case source, feed, older, exhausted, error }

    init(source: String? = nil, feed: String? = nil, older: [Candle] = [], exhausted: Bool? = nil, error: String? = nil) {
        self.source = source; self.feed = feed; self.older = older; self.exhausted = exhausted; self.error = error
    }

    init(from decoder: Decoder) throws {
        let k = try decoder.container(keyedBy: CodingKeys.self)
        source = try k.decodeIfPresent(String.self, forKey: .source)
        feed = try k.decodeIfPresent(String.self, forKey: .feed)
        older = try k.decodeIfPresent([Candle].self, forKey: .older) ?? []
        exhausted = try k.decodeIfPresent(Bool.self, forKey: .exhausted)
        error = try k.decodeIfPresent(String.self, forKey: .error)
    }
}
// END lane history

// MARK: - Creator links

struct LinkFunnel: Decodable, Equatable {
    let open: Int
    let connect: Int
    let built: Int
    let signed: Int
    let settled: Int
    let valueUsd: Double

    private enum CodingKeys: String, CodingKey { case open, connect, built, signed, settled, valueUsd }

    init(open: Int = 0, connect: Int = 0, built: Int = 0, signed: Int = 0, settled: Int = 0, valueUsd: Double = 0) {
        self.open = open; self.connect = connect; self.built = built
        self.signed = signed; self.settled = settled; self.valueUsd = valueUsd
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        open = try c.decodeIfPresent(Int.self, forKey: .open) ?? 0
        connect = try c.decodeIfPresent(Int.self, forKey: .connect) ?? 0
        built = try c.decodeIfPresent(Int.self, forKey: .built) ?? 0
        signed = try c.decodeIfPresent(Int.self, forKey: .signed) ?? 0
        settled = try c.decodeIfPresent(Int.self, forKey: .settled) ?? 0
        valueUsd = try c.decodeIfPresent(Double.self, forKey: .valueUsd) ?? 0
    }

    /// The five steps a visitor takes on a link, in order.
    var steps: [(name: String, count: Int)] {
        [("Opened", open), ("Connected", connect), ("Built", built), ("Signed", signed), ("Settled", settled)]
    }
}

struct CreatorLink: Decodable, Equatable, Identifiable, Hashable {
    let slug: String
    let ask: String
    let createdAt: Date?
    let expiresAt: Date?
    let maxSigns: Int?
    let funnel: LinkFunnel
    let signedUsd: Double
    let signsCount: Int
    let feeBearingUsd: Double
    let earnedUsd: Double

    var id: String { slug }
    var publicURL: URL { Site.link(slug) }

    static func == (a: CreatorLink, b: CreatorLink) -> Bool {
        a.slug == b.slug && a.funnel == b.funnel && a.earnedUsd == b.earnedUsd && a.signedUsd == b.signedUsd
    }

    func hash(into hasher: inout Hasher) { hasher.combine(slug) }

    private enum CodingKeys: String, CodingKey {
        case slug, ask, createdAt, expiresAt, maxSigns, funnel, signedUsd, signsCount, feeBearingUsd, earnedUsd
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        slug = try c.decode(String.self, forKey: .slug)
        ask = try c.decodeIfPresent(String.self, forKey: .ask) ?? ""
        createdAt = (try c.decodeIfPresent(String.self, forKey: .createdAt)).flatMap(Format.parseDate)
        expiresAt = (try c.decodeIfPresent(String.self, forKey: .expiresAt)).flatMap(Format.parseDate)
        maxSigns = try c.decodeIfPresent(Int.self, forKey: .maxSigns)
        funnel = try c.decodeIfPresent(LinkFunnel.self, forKey: .funnel) ?? LinkFunnel()
        signedUsd = try c.decodeIfPresent(Double.self, forKey: .signedUsd) ?? 0
        signsCount = try c.decodeIfPresent(Int.self, forKey: .signsCount) ?? 0
        feeBearingUsd = try c.decodeIfPresent(Double.self, forKey: .feeBearingUsd) ?? 0
        earnedUsd = try c.decodeIfPresent(Double.self, forKey: .earnedUsd) ?? 0
    }
}

struct WeekEarning: Decodable, Equatable, Identifiable {
    /// `yyyy-MM-dd`, the Monday the ISO week starts on (UTC).
    let weekStart: String
    let earnedUsd: Double
    let signedUsd: Double
    let signs: Int

    var id: String { weekStart }
    var date: Date? { Format.parseDate(weekStart) }

    private enum CodingKeys: String, CodingKey { case weekStart, earnedUsd, signedUsd, signs }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        weekStart = try c.decode(String.self, forKey: .weekStart)
        earnedUsd = try c.decodeIfPresent(Double.self, forKey: .earnedUsd) ?? 0
        signedUsd = try c.decodeIfPresent(Double.self, forKey: .signedUsd) ?? 0
        signs = try c.decodeIfPresent(Int.self, forKey: .signs) ?? 0
    }
}

struct Earnings: Decodable, Equatable {
    let totalEarnedUsd: Double
    let totalSignedUsd: Double
    let claimedUsd: Double
    let paidOnchainUsd: Double
    let claimableUsd: Double
    let minClaimUsd: Double
    let referredWallets: Int
    let referredEarnedUsd: Double
    /// Newest week first.
    let weekly: [WeekEarning]

    private enum CodingKeys: String, CodingKey {
        case totalEarnedUsd, totalSignedUsd, claimedUsd, paidOnchainUsd, claimableUsd, minClaimUsd
        case referredWallets, referredEarnedUsd, weekly
    }

    /// Nothing earned yet.
    init() {
        totalEarnedUsd = 0
        totalSignedUsd = 0
        claimedUsd = 0
        paidOnchainUsd = 0
        claimableUsd = 0
        minClaimUsd = 10
        referredWallets = 0
        referredEarnedUsd = 0
        weekly = []
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        totalEarnedUsd = try c.decodeIfPresent(Double.self, forKey: .totalEarnedUsd) ?? 0
        totalSignedUsd = try c.decodeIfPresent(Double.self, forKey: .totalSignedUsd) ?? 0
        claimedUsd = try c.decodeIfPresent(Double.self, forKey: .claimedUsd) ?? 0
        paidOnchainUsd = try c.decodeIfPresent(Double.self, forKey: .paidOnchainUsd) ?? 0
        claimableUsd = try c.decodeIfPresent(Double.self, forKey: .claimableUsd) ?? 0
        minClaimUsd = try c.decodeIfPresent(Double.self, forKey: .minClaimUsd) ?? 10
        referredWallets = try c.decodeIfPresent(Int.self, forKey: .referredWallets) ?? 0
        referredEarnedUsd = try c.decodeIfPresent(Double.self, forKey: .referredEarnedUsd) ?? 0
        weekly = try c.decodeIfPresent([WeekEarning].self, forKey: .weekly) ?? []
    }
}

struct CreatorLinksResponse: Decodable, Equatable {
    let links: [CreatorLink]
    let earnings: Earnings

    private enum CodingKeys: String, CodingKey { case links, earnings }

    /// A wallet that has made no link yet gets `{ "links": [] }` and nothing
    /// else: that is every new person's first read, so it must decode.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        links = try c.decodeIfPresent([CreatorLink].self, forKey: .links) ?? []
        earnings = try c.decodeIfPresent(Earnings.self, forKey: .earnings) ?? Earnings()
    }

    /// Every link's funnel added together.
    var totalFunnel: LinkFunnel {
        links.reduce(LinkFunnel()) { sum, link in
            LinkFunnel(
                open: sum.open + link.funnel.open,
                connect: sum.connect + link.funnel.connect,
                built: sum.built + link.funnel.built,
                signed: sum.signed + link.funnel.signed,
                settled: sum.settled + link.funnel.settled,
                valueUsd: sum.valueUsd + link.funnel.valueUsd
            )
        }
    }
}

struct CreatorHandleResponse: Decodable {
    let handle: String?
}

// MARK: - The account's watchlists

/// One of the account's watchlists on pantessa.com (`GET /api/watchlists`).
/// The phone shows it; it is changed on the site.
struct AccountWatchlist: Codable, Equatable, Identifiable {
    let id: String
    let name: String
    let symbols: [String]
}

struct WatchlistsResponse: Decodable {
    let lists: [AccountWatchlist]
}

// MARK: - Connecting this iPhone

/// An id the server may send as text or as a number.
struct LooseID: Decodable, Equatable {
    let value: String

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let text = try? container.decode(String.self) {
            value = text
        } else {
            value = String(try container.decode(Int.self))
        }
    }
}

/// `POST /api/app/token`
struct AppTokenResponse: Decodable, Equatable {
    let token: String
    let address: String
    let deviceId: LooseID?
}

/// `GET /api/app/me`
struct AppMeResponse: Decodable, Equatable {
    struct Device: Decodable, Equatable {
        let id: LooseID?
        let name: String?
        let createdAt: String?
    }

    let address: String
    let handle: String?
    let device: Device?
}

struct OKResponse: Decodable {
    let ok: Bool?
}

// MARK: - Public board

struct BoardRow: Decodable, Equatable, Identifiable {
    let slug: String
    let ask: String
    let movedUsd: Double
    let claims: Int
    let opens: Int

    var id: String { slug }
    var publicURL: URL { Site.link(slug) }

    private enum CodingKeys: String, CodingKey { case slug, ask, movedUsd, claims, opens }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        slug = try c.decode(String.self, forKey: .slug)
        ask = try c.decodeIfPresent(String.self, forKey: .ask) ?? ""
        movedUsd = try c.decodeIfPresent(Double.self, forKey: .movedUsd) ?? 0
        claims = try c.decodeIfPresent(Int.self, forKey: .claims) ?? 0
        opens = try c.decodeIfPresent(Int.self, forKey: .opens) ?? 0
    }
}

struct BoardResponse: Decodable {
    struct Board: Decodable {
        let byMoved: [BoardRow]
        let byRecent: [BoardRow]

        private enum CodingKeys: String, CodingKey { case byMoved, byRecent }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            byMoved = try c.decodeIfPresent([BoardRow].self, forKey: .byMoved) ?? []
            byRecent = try c.decodeIfPresent([BoardRow].self, forKey: .byRecent) ?? []
        }
    }

    let board: Board
}

// MARK: - Lane parity (squad ios-tessera, 2026-11-30): "Called it" records
// Shapes from the site's lib/called-it/spec.ts (RecordResponse, CalledRecord)
// and lib/called-it/store.ts (PlottedRow). Only the fields the app shows.

/// `GET /api/x/handles?sym=`: the public list of scanned accounts on a market.
struct PlottedResponse: Decodable {
    let plotted: [PlottedRow]
}

struct PlottedRow: Decodable, Equatable, Identifiable, Hashable {
    let handle: String
    let symbol: String
    let name: String?
    let verified: Bool
    let calls: Int

    var id: String { "\(handle)/\(symbol)" }
}

struct CalledTally: Decodable, Equatable {
    let total: Int
    let right: Int
    let wrong: Int
    let flat: Int
    let open: Int
}

enum CallVerdict: String, Decodable {
    case right, wrong, flat, open

    /// The site's words for each verdict.
    var label: String {
        switch self {
        case .right: return "Called it"
        case .wrong: return "Missed"
        case .flat: return "No real move"
        case .open: return "Too early to say"
        }
    }
}

struct CalledCall: Decodable, Equatable, Identifiable {
    let postId: String
    let url: String?
    /// The post's own words, as X returned them. Shown as text, never rewritten.
    let text: String
    /// Milliseconds.
    let postedAt: Double
    let stance: String
    let verdict: CallVerdict
    /// A fraction: 0.12 is +12%.
    let judgedPct: Double
    /// `scan` or `added` (pasted by a viewer: shown, marked, never counted).
    let origin: String
    let target: Target?
    // BEGIN lane calls (squad ios-chart): the close the site judges from. Optional: older answers lack it.
    let priceAt: Double?
    // END lane calls

    struct Target: Decodable, Equatable {
        let stated: String
        let outcome: String
    }

    var id: String { postId }
    var date: Date { Date(timeIntervalSince1970: postedAt / 1000) }
    var postURL: URL? { url.flatMap(URL.init(string:)) }
    var wasAdded: Bool { origin == "added" }
}

struct CalledRecord: Decodable, Equatable {
    struct Profile: Decodable, Equatable {
        let handle: String
        let name: String
    }

    struct Words: Decodable, Equatable {
        let headline: String
        /// "Not verified. ..." or the verified line: shown exactly as given.
        let standing: String
        let method: String
        let coverage: String?
        let added: String?
    }

    struct Verified: Decodable, Equatable { let at: Double }

    let handle: String
    let symbol: String
    let profile: Profile
    let verified: Verified?
    /// Date ascending, as the site sends them.
    let calls: [CalledCall]
    let tally: CalledTally
    let scanned: Bool
    let words: Words

    /// Newest first, the order the screen shows.
    var newestFirst: [CalledCall] { calls.sorted { $0.postedAt > $1.postedAt } }
}

/// `GET /api/x/record?handle=&sym=`. Every answer, 200 or not, carries a `status`.
enum RecordResponse: Decodable, Equatable {
    case ready(CalledRecord)
    case unscanned(reason: String?)
    case scanning(progress: String)
    case refused(reason: String)

    private enum CodingKeys: String, CodingKey { case status, record, reason, progress }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .status) {
        case "ready": self = .ready(try c.decode(CalledRecord.self, forKey: .record))
        case "unscanned": self = .unscanned(reason: try c.decodeIfPresent(String.self, forKey: .reason))
        case "scanning": self = .scanning(progress: try c.decodeIfPresent(String.self, forKey: .progress) ?? "Reading posts")
        default: self = .refused(reason: try c.decodeIfPresent(String.self, forKey: .reason) ?? "The record did not load.")
        }
    }
}
// MARK: - End lane parity
