import Foundation
import Observation

// Lane calls (squad ios-chart, 2026-11-30): whose public calls are pinned on this chart.
//
// Polite by design. Per chart open: ONE read of `/api/x/handles?sym=`, then the records of
// the default set only: the accounts with the most labelled posts on this market, at most
// `defaultRecords` (3). That is enough to put a tally on each chip a person is likely to
// press, and it caps a chart open at four requests. Any other account's record is read only
// when its chip is pressed. Everything is cached per symbol for the session, so switching
// timeframe or coming back to the chart asks nothing again.
//
// The default set is chosen by how many posts were labelled (volume), never by how often
// the account was right: nothing here ranks accounts by success.

@MainActor
@Observable
final class ChartCallsStore {
    enum Accounts: Equatable {
        case loading
        /// Possibly empty: nobody's calls are plotted on this market.
        case loaded([PlottedRow])
        /// The list did not load. The chart shows no error: it simply has no pins.
        case unavailable
    }

    enum Record: Equatable {
        case loading
        case ready(CalledRecord)
        case unscanned
        case scanning(String)
        case refused(String)
        /// Offline or a bad answer. Shown like a refusal, in plain words, off the chart.
        case unavailable
    }

    /// What the selection points at.
    enum Selection: Equatable {
        case call(handle: String, postId: String)
        case stack([String])
    }

    static let defaultRecords = 3

    typealias PlottedFetch = @Sendable (String) async throws -> [PlottedRow]
    typealias RecordFetch = @Sendable (String, String) async throws -> RecordResponse

    let symbol: String
    private(set) var accounts: Accounts = .loading
    private(set) var records: [String: Record] = [:]
    /// The accounts whose calls are pinned. One by default.
    private(set) var chosen: [String] = []
    /// "All": every account with a ready record. Off by default: two records on one market
    /// already put 100 pins on a year of candles.
    private(set) var showAll = false
    var selection: Selection?

    private let fetchPlotted: PlottedFetch
    private let fetchRecord: RecordFetch
    private var opened = false

    /// The session cache, per symbol.
    private static var cache: [String: ChartCallsStore] = [:]

    /// The store for a symbol, shared for the session.
    static func shared(for symbol: String) -> ChartCallsStore {
        let key = symbol.uppercased()
        if let store = cache[key] { return store }
        let store = ChartCallsStore(symbol: key)
        cache[key] = store
        return store
    }

    init(symbol: String,
         fetchPlotted: @escaping PlottedFetch = { try await APIClient.shared.plotted(symbol: $0) },
         fetchRecord: @escaping RecordFetch = { try await APIClient.shared.calledRecord(handle: $0, symbol: $1) }) {
        self.symbol = symbol.uppercased()
        self.fetchPlotted = fetchPlotted
        self.fetchRecord = fetchRecord
    }

    // MARK: Loading

    /// Call when the chart opens. Reads the accounts once per session, then the default set.
    /// `prefer`: an account to pin first (a deep link, `-chartCalls`).
    func open(prefer: String? = nil) async {
        if !opened {
            opened = true
            do {
                let rows = try await fetchPlotted(symbol)
                accounts = .loaded(rows)
            } catch {
                opened = false
                accounts = .unavailable
                return
            }
        }
        guard case .loaded(let rows) = accounts, !rows.isEmpty else { return }
        let wanted = prefer?.lowercased()
        if chosen.isEmpty {
            if let wanted, rows.contains(where: { $0.handle.lowercased() == wanted }) {
                chosen = [rows.first { $0.handle.lowercased() == wanted }!.handle]
            } else {
                chosen = [Self.defaultSet(rows).first!.handle]
            }
        }
        var toLoad = Self.defaultSet(rows).map(\.handle)
        for handle in chosen where !toLoad.contains(handle) { toLoad.insert(handle, at: 0) }
        await withTaskGroup(of: Void.self) { group in
            for handle in toLoad { group.addTask { await self.loadRecord(handle) } }
        }
    }

    /// The accounts whose records load with the chart: most labelled posts first, at most 3.
    static func defaultSet(_ rows: [PlottedRow]) -> [PlottedRow] {
        Array(rows.sorted { ($0.calls, $1.handle) > ($1.calls, $0.handle) }.prefix(defaultRecords))
    }

    /// Reads one record unless it is cached (or already loading). A scanning record is read
    /// again only when asked again (a chip press), never on a timer.
    func loadRecord(_ handle: String, force: Bool = false) async {
        switch records[handle] {
        case .ready, .loading, .unscanned, .refused: if !force { return }
        default: break
        }
        records[handle] = .loading
        do {
            switch try await fetchRecord(handle, symbol) {
            case .ready(let record): records[handle] = .ready(record)
            case .unscanned: records[handle] = .unscanned
            case .scanning(let progress): records[handle] = .scanning(progress)
            case .refused(let reason): records[handle] = .refused(reason)
            }
        } catch {
            records[handle] = .unavailable
        }
    }

    // MARK: Choosing

    /// Pins this account's calls alone.
    func choose(_ handle: String) async {
        showAll = false
        chosen = [handle]
        selection = nil
        await loadRecord(handle)
    }

    func setAll(_ on: Bool) {
        showAll = on
        selection = nil
    }

    /// The chips, in a fixed order that says nothing about who was right: by handle.
    var chips: [PlottedRow] {
        guard case .loaded(let rows) = accounts else { return [] }
        return rows.sorted { $0.handle.lowercased() < $1.handle.lowercased() }
    }

    func isPinned(_ handle: String) -> Bool { showAll ? isReady(handle) : chosen.contains(handle) }

    func isReady(_ handle: String) -> Bool {
        if case .ready = records[handle] { return true }
        return false
    }

    func record(_ handle: String) -> CalledRecord? {
        if case .ready(let r) = records[handle] { return r }
        return nil
    }

    /// The handles whose calls are pinned now.
    var pinnedHandles: [String] {
        showAll ? chips.map(\.handle).filter(isReady) : chosen
    }

    // MARK: On the candles

    func placed(candles: [Candle], timeframe: Timeframe) -> [PlacedCall] {
        let sets = pinnedHandles.compactMap { h in record(h).map { (handle: h, calls: $0.calls) } }
        return CallPlacement.place(sets, candles: candles, timeframe: timeframe)
    }

    var selectedPostId: String? {
        if case .call(_, let id) = selection { return id }
        return nil
    }

    func pins(candles: [Candle], timeframe: Timeframe, slotWidth: CGFloat) -> [CallPin] {
        CallPlacement.cluster(placed(candles: candles, timeframe: timeframe), slotWidth: slotWidth, selected: selectedPostId)
    }

    /// The engine tapped a mark: select it if it is ours. Returns false for someone else's mark.
    @discardableResult
    func tap(_ mark: ChartMark) -> Bool {
        switch CallMarkID.parse(mark.id) {
        case .call(let handle, let postId): selection = .call(handle: handle, postId: postId)
        case .stack(let ids): selection = .stack(ids)
        case nil: return false
        }
        return true
    }

    /// The selected call, placed on these candles (nil when it is off this chart).
    func selectedPlaced(candles: [Candle], timeframe: Timeframe) -> PlacedCall? {
        guard case .call(let handle, let postId) = selection, let record = record(handle),
              let call = record.calls.first(where: { $0.postId == postId }) else { return nil }
        return CallPlacement.place([(handle, [call])], candles: candles, timeframe: timeframe).first
    }

    /// Previous/next through the selected account's calls on this chart.
    func step(_ by: Int, candles: [Candle], timeframe: Timeframe) {
        guard case .call(let handle, let postId) = selection, let record = record(handle) else { return }
        let onChart = CallPlacement.place([(handle, record.calls)], candles: candles, timeframe: timeframe)
        guard let at = onChart.firstIndex(where: { $0.call.postId == postId }) else { return }
        let next = at + by
        guard onChart.indices.contains(next) else { return }
        selection = .call(handle: handle, postId: onChart[next].call.postId)
    }

    /// Position of the selected call among its account's calls on this chart: (1-based, of).
    func position(candles: [Candle], timeframe: Timeframe) -> (Int, Int)? {
        guard case .call(let handle, let postId) = selection, let record = record(handle) else { return nil }
        let onChart = CallPlacement.place([(handle, record.calls)], candles: candles, timeframe: timeframe)
        guard let at = onChart.firstIndex(where: { $0.call.postId == postId }) else { return nil }
        return (at + 1, onChart.count)
    }

    /// The calls of a stack, date ascending.
    func stackMembers(_ ids: [String], candles: [Candle], timeframe: Timeframe) -> [PlacedCall] {
        let set = Set(ids)
        return placed(candles: candles, timeframe: timeframe).filter { set.contains($0.call.postId) }
    }

    /// The candle of the selected stack's first call (for keeping it in view).
    func stackFocus(candles: [Candle], timeframe: Timeframe) -> Int? {
        guard case .stack(let ids) = selection else { return nil }
        return stackMembers(ids, candles: candles, timeframe: timeframe).first?.index
    }

    // MARK: Plain words

    /// The one line under the chart when the pins cannot say it themselves. nil = nothing to say.
    func note(candles: [Candle], timeframe: Timeframe, visible: ClosedRange<Int>? = nil) -> CallsNote? {
        switch accounts {
        case .loading, .unavailable: return nil
        case .loaded(let rows) where rows.isEmpty:
            return CallsNote(text: "Nobody's calls are plotted on \(symbol) yet.", howItWorks: true)
        case .loaded: break
        }
        let handles = pinnedHandles
        if handles.isEmpty { return nil }
        if handles.count == 1, let h = handles.first {
            switch records[h] {
            case .scanning?:
                return CallsNote(text: "@\(h)'s posts on \(symbol) are still being read. The calls appear when that is done.", howItWorks: false)
            case .unscanned?:
                return CallsNote(text: "@\(h) has no record on \(symbol) yet.", howItWorks: true)
            case .refused(let reason)?:
                return CallsNote(text: reason, howItWorks: false)
            case .unavailable?:
                return CallsNote(text: "@\(h)'s record did not load.", howItWorks: false)
            case .loading?, nil:
                return nil
            case .ready(let record)?:
                return Self.windowNote(handle: h, record: record, symbol: symbol,
                                       placed: placed(candles: candles, timeframe: timeframe),
                                       timeframe: timeframe, visible: visible)
            }
        }
        return nil
    }

    static func windowNote(handle: String, record: CalledRecord, symbol: String, placed: [PlacedCall],
                           timeframe: Timeframe, visible: ClosedRange<Int>?) -> CallsNote? {
        let total = record.calls.count
        if total == 0 { return CallsNote(text: "@\(handle) has no calls on \(symbol).", howItWorks: false) }
        let calls = total == 1 ? "1 call" : "\(total) calls"
        if placed.isEmpty {
            let hint = timeframe == .d1 ? "" : " Try 1D."
            return CallsNote(text: "@\(handle) has \(calls) on \(symbol). None are in this window.\(hint)", howItWorks: false)
        }
        if let visible, !placed.contains(where: { visible.contains($0.index) }) {
            return CallsNote(text: "@\(handle) has \(placed.count) of \(calls) on these candles. None are in view: pan back.", howItWorks: false)
        }
        return nil
    }

    #if DEBUG
    /// For tests and the demo: drop the session cache.
    static func resetCache() { cache = [:] }
    #endif
}

struct CallsNote: Equatable {
    let text: String
    /// Offer the site's page on how Called it works.
    let howItWorks: Bool
}
