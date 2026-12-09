import Foundation
import Observation

/// Search beyond the bundled list. The site charts more than `markets.json`
/// names (any Hyperliquid listing, SKY for one), so when the typed text looks
/// like a ticker and the bundled list has no exact match, the quotes route is
/// asked once, after a short pause, and answers whether the site charts it.
@MainActor
@Observable
final class LiveSearch {
    enum State: Equatable {
        /// Nothing to ask: empty text, not a ticker, or the bundled list has it.
        case idle
        case looking(String)
        /// The site charts it: show it as a result.
        case found(Market)
        /// The site answered and does not chart it.
        case unknown(String)
        /// The question did not get an answer (offline, server error).
        case failed(String)
    }

    /// How long typing must pause before the site is asked.
    nonisolated static let pause: Duration = .milliseconds(400)

    private(set) var state: State = .idle
    /// The symbol `state` is about, so an answer about "SK" is never read for "SKY".
    private(set) var subject: String?

    /// Asks the site about one symbol. Nil: the site has no quote for it.
    private let lookup: @Sendable (String) async throws -> Quote?
    private let pause: Duration

    init(
        pause: Duration = LiveSearch.pause,
        lookup: @escaping @Sendable (String) async throws -> Quote? = { try await APIClient.shared.quote(for: $0) }
    ) {
        self.pause = pause
        self.lookup = lookup
    }

    /// Letters and digits only, 2 to 10 of them.
    nonisolated static func looksLikeTicker(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard (2...10).contains(trimmed.count) else { return false }
        return trimmed.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) && $0.isASCII }
    }

    /// The symbol to ask the site about, or nil when the bundled list answers
    /// on its own (or the text is not a ticker).
    nonisolated static func symbolToAsk(_ text: String, catalog: MarketCatalog) -> String? {
        guard looksLikeTicker(text) else { return nil }
        let symbol = text.trimmingCharacters(in: .whitespaces).uppercased()
        return catalog.market(symbol) == nil ? symbol : nil
    }

    /// Call from `.task(id: text)`: SwiftUI cancels the previous run when the
    /// text changes, which cancels the pause and any request in flight.
    ///
    /// The one bar: `OneBar.lookup` says exactly which typed text is sent, and it is the
    /// only gate. One ticker-shaped word the bundled list lacks is asked about; a first
    /// word such as "why" or "buy", the start of an address ("0x…"), digits alone, and
    /// anything with a space or a "?" are not.
    func update(text: String, catalog: MarketCatalog) async {
        guard let symbol = OneBar.lookup(text, catalog: catalog) else {
            subject = nil
            state = .idle
            return
        }
        if case .found(let market) = state, market.symbol == symbol {
            subject = symbol
            return
        }
        subject = symbol
        state = .looking(symbol)
        do {
            try await Task.sleep(for: pause)
            let quote = try await lookup(symbol)
            try Task.checkCancellation()
            if let quote, quote.chartable {
                state = .found(Market(symbol: symbol, name: symbol))
            } else {
                state = .unknown(symbol)
            }
        } catch is CancellationError {
            return
        } catch let error as APIError {
            state = .failed(error.message)
        } catch {
            state = .failed(APIError.offline.message)
        }
    }

    /// The sentence for a symbol the site does not chart.
    nonisolated static func unknownMessage(_ symbol: String) -> String {
        "Pantessa does not chart \(symbol)."
    }
}
