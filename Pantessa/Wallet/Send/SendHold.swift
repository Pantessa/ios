#if DEBUG
// Wallet tab: compiled into Debug builds only, like the send sheet.
import Foundation

// Wallet tab (2026-12-01): what stops a second send after one whose outcome the app
// could not see. One executor never sends twice, but a person can close the sheet and
// open a new one. So an unknown outcome leaves a marker with the transaction number
// (nonce) the send would have used, and the next Review asks Base what became of it.

struct SendHoldMarker: Codable, Equatable, Sendable {
    let address: String
    /// The nonce the send would have used (the pending count read before it). Nil: not read.
    let nonce: Int?
    let at: Date
}

/// Where the marker is kept. UserDefaults in the app; memory in tests and the demo.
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
        /// Nothing is in the way of a new send.
        case clear
        /// The earlier send is mined: say so once before another.
        case wentOut
        /// It may still be on its way, or the app cannot tell yet.
        case wait
    }

    /// With the nonce still unused and nothing pending, this long must pass before the
    /// earlier send counts as never having gone out.
    static let settle: TimeInterval = 120
    /// With no nonce to check (or no node to ask), the hold lasts this long.
    static let blind: TimeInterval = 600

    static let waitSentence = "Your last send from this wallet may still be on its way. Wait a minute, then try again."
    static let wentOutSentence = "Your last send from this wallet did go out. Look at Activity before sending again."

    static func verdict(_ marker: SendHoldMarker, counts: NonceCounts?, now: Date) -> Verdict {
        let age = now.timeIntervalSince(marker.at)
        guard let nonce = marker.nonce, let counts else { return age >= blind ? .clear : .wait }
        if counts.mined > nonce { return .wentOut }
        if counts.pending > nonce { return .wait }
        if counts.mined < nonce { return age >= blind ? .clear : .wait }
        return age >= settle ? .clear : .wait
    }
}
#endif
