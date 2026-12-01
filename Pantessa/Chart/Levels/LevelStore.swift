import Foundation
import Observation

/// The levels a person keeps, per market, on this iPhone (UserDefaults, like the
/// watchlist). Small and versioned: one key per symbol, `levels.v1.<SYMBOL>`.
@MainActor
@Observable
final class LevelStore {
    /// The most levels one market keeps.
    static let cap = 12
    static let capMessage = "12 levels is the most for one market. Remove one to keep this price."

    enum AddResult: Equatable {
        case added(Level)
        /// A level within a hair of this price already exists.
        case exists(Level)
        case atCap
    }

    private let defaults: UserDefaults
    private var cache: [String: [Level]] = [:]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    static func key(_ symbol: String) -> String { "levels.v1.\(symbol.uppercased())" }

    /// This market's levels, highest price first.
    func levels(for symbol: String) -> [Level] {
        let sym = symbol.uppercased()
        if let hit = cache[sym] { return hit }
        let loaded = defaults.data(forKey: Self.key(sym))
            .flatMap { try? JSONDecoder().decode([Level].self, from: $0) } ?? []
        let sorted = loaded.filter { $0.price > 0 && $0.price.isFinite }.sorted { $0.price > $1.price }
        cache[sym] = sorted
        return sorted
    }

    /// This market's levels, nearest to `last` first (the list's order).
    func nearest(for symbol: String, last: Double?) -> [Level] {
        guard let last else { return levels(for: symbol) }
        return levels(for: symbol).sorted { abs($0.price - last) < abs($1.price - last) }
    }

    /// The level at (or within a hair of) this price.
    func level(near price: Double, for symbol: String) -> Level? {
        levels(for: symbol).first { abs($0.price - price) <= max(price, 1e-12) * 0.00005 }
    }

    @discardableResult
    func add(_ price: Double, note: String? = nil, for symbol: String, at date: Date = Date()) -> AddResult {
        var list = levels(for: symbol)
        if let existing = level(near: price, for: symbol) { return .exists(existing) }
        guard list.count < Self.cap else { return .atCap }
        let level = Level(price: price, note: note, setAt: date)
        list.append(level)
        save(list, for: symbol)
        return .added(level)
    }

    func move(_ id: UUID, to price: Double, for symbol: String) {
        guard price > 0, price.isFinite else { return }
        var list = levels(for: symbol)
        guard let i = list.firstIndex(where: { $0.id == id }) else { return }
        list[i].price = price
        save(list, for: symbol)
    }

    func setNote(_ note: String?, on id: UUID, for symbol: String) {
        var list = levels(for: symbol)
        guard let i = list.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        list[i].note = (trimmed?.isEmpty ?? true) ? nil : String(trimmed!.prefix(Level.noteLimit))
        save(list, for: symbol)
    }

    func remove(_ id: UUID, for symbol: String) {
        save(levels(for: symbol).filter { $0.id != id }, for: symbol)
    }

    func removeAll(for symbol: String) {
        save([], for: symbol)
    }

    private func save(_ list: [Level], for symbol: String) {
        let sym = symbol.uppercased()
        let sorted = list.sorted { $0.price > $1.price }
        cache[sym] = sorted
        if sorted.isEmpty {
            defaults.removeObject(forKey: Self.key(sym))
        } else if let data = try? JSONEncoder().encode(sorted) {
            defaults.set(data, forKey: Self.key(sym))
        }
    }
}
