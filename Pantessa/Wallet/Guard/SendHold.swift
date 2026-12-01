import Foundation

// Wallet tab (2026-12-01): what stops a second transaction after one whose outcome the
// app could not see. One executor never sends twice, but a person can close the sheet and
// open a new one. So an unknown outcome leaves a marker with the transaction number
// (nonce) it would have used, and the next Review asks Base what became of it.
//
// 2026-12-01, later: the trade sheet leaves and reads the same marker. One marker per
// phone, whoever wrote it: a held swap also holds Send, and a held send also holds a swap.
// That is why this file is no longer Debug-only: `SwapExecutor` is compiled into every
// build and names these types. Nothing here runs in a Release build, because nothing in
// one makes a `SwapExecutor` or a send sheet (`Features.wallet` is the constant false).

struct SendHoldMarker: Codable, Equatable, Sendable {
    let address: String
    /// The nonce the transaction would have used (the pending count read before it). Nil: not read.
    let nonce: Int?
    let at: Date
}

/// Where the marker is kept. UserDefaults in the app; memory in tests and the demos.
protocol SendHoldStore: AnyObject {
    var marker: SendHoldMarker? { get set }
}

final class DefaultsSendHoldStore: SendHoldStore {
    static let key = "wallet.send.hold.v1"
    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    var marker: SendHoldMarker? {
        get { defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(SendHoldMarker.self, from: $0) } }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: Self.key)
            } else {
                defaults.removeObject(forKey: Self.key)
            }
        }
    }
}

final class MemorySendHoldStore: SendHoldStore {
    var marker: SendHoldMarker?
    init(_ marker: SendHoldMarker? = nil) { self.marker = marker }
}

/// How many of an address's transactions are mined, and how many Base knows of in all.
struct NonceCounts: Equatable, Sendable {
    let mined: Int
    let pending: Int
}

protocol NonceSource: Sendable {
    func counts(_ address: String) async throws -> NonceCounts
}

/// Two independent Base nodes (the same two the receipts use). Each number is the
/// larger of what the nodes say: a node that is behind must not make a send look unsent.
struct TwoNodeNonces: NonceSource {
    var first = EvmRPC()
    var second = EvmRPC(endpoint: TwoSourceReceipts.secondEndpoint)

    func counts(_ address: String) async throws -> NonceCounts {
        async let a = Self.read(first, address)
        async let b = Self.read(second, address)
        let answers = [await a, await b].compactMap { $0 }
        guard let mined = answers.map(\.mined).max(), let pending = answers.map(\.pending).max() else {
            throw EvmRPCError.offline
        }
        return NonceCounts(mined: mined, pending: max(pending, mined))
    }

    private static func read(_ rpc: EvmRPC, _ address: String) async -> NonceCounts? {
        async let mined = rpc.minedNonce(address)
        async let pending = rpc.pendingNonce(address)
        guard let m = try? await mined, let p = try? await pending else { return nil }
        return NonceCounts(mined: m, pending: p)
    }
}

enum SendHold {
    enum Verdict: Equatable {
        /// Nothing is in the way of a new transaction.
        case clear
        /// The earlier one is mined: say so once before another.
        case wentOut
        /// It may still be on its way, or the app cannot tell yet.
        case wait
    }

    /// With the nonce still unused and nothing pending, this long must pass before the
    /// earlier transaction counts as never having gone out.
    static let settle: TimeInterval = 120
    /// With no nonce to check (or no node to ask), the hold lasts this long.
    static let blind: TimeInterval = 600

    // One wording for both sheets: the earlier transaction may have been a send, a swap
    // or a swap's approval, and the next one may be any of them.
    static let waitSentence = "Your last transaction from this wallet may still be on its way. Wait a minute, then try again."
    static let wentOutSentence = "Your last transaction from this wallet did go out. Look at Activity on the Wallet tab before you send or trade again."

    static func verdict(_ marker: SendHoldMarker, counts: NonceCounts?, now: Date) -> Verdict {
        let age = now.timeIntervalSince(marker.at)
        guard let nonce = marker.nonce, let counts else { return age >= blind ? .clear : .wait }
        if counts.mined > nonce { return .wentOut }
        if counts.pending > nonce { return .wait }
        if counts.mined < nonce { return age >= blind ? .clear : .wait }
        return age >= settle ? .clear : .wait
    }

    /// True when the marker was left by this wallet. Another wallet's marker holds nothing here.
    static func isFor(_ marker: SendHoldMarker, wallet address: String) -> Bool {
        marker.address.lowercased() == address.lowercased()
    }

    /// What both sheets ask at Review: is an earlier transaction from this wallet still
    /// unaccounted for? Returns the sentence to show instead of a review, or nil when the
    /// way is clear. A marker that is settled is removed; "did go out" is said once.
    @MainActor
    static func sentence(for address: String, store: SendHoldStore, nonces: NonceSource, now: () -> Date) async -> String? {
        guard let marker = store.marker, isFor(marker, wallet: address) else { return nil }
        let counts = try? await nonces.counts(address)
        // The marker changed while Base was being asked: this answer is about the old one.
        // Gone: it was settled meanwhile. Replaced: a newer transaction is unaccounted for.
        guard store.marker == marker else {
            if let newer = store.marker, isFor(newer, wallet: address) { return waitSentence }
            return nil
        }
        switch verdict(marker, counts: counts, now: now()) {
        case .clear:
            store.marker = nil
            return nil
        case .wentOut:
            store.marker = nil
            return wentOutSentence
        case .wait:
            return waitSentence
        }
    }
}
