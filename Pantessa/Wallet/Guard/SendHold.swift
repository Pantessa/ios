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
//
// 2026-12-01, squad ios-act, lane fix (security.md H1 and M2):
// - H1. The marker is written BEFORE the wallet is asked to send, and removed only when
//   an outcome was SEEN (the wallet refused before anything left the phone, or a receipt
//   two nodes agree on). An app that is ended mid-send leaves the marker behind.
// - M2. One number: the marker's nonce is the nonce the transaction carries (the executor
//   reads it, writes it here and hands the same number to the signer). A marker that has a
//   number is never dropped while no node can be asked. A marker dropped as "never went
//   out" is kept as `released`: the next transaction from that wallet must carry that same
//   number, so it can only take the earlier one's place, never follow it.

struct SendHoldMarker: Codable, Equatable, Sendable {
    let address: String
    /// The nonce the transaction would have used (the pending count read before it). Nil: not read.
    let nonce: Int?
    let at: Date
}

/// Where the marker is kept. UserDefaults in the app; memory in tests and the demos.
protocol SendHoldStore: AnyObject {
    var marker: SendHoldMarker? { get set }
    /// A marker that was dropped as "never went out". While it is here, the next
    /// transaction from that wallet must carry its number (`SendHold.stopAtConfirm`).
    var released: SendHoldMarker? { get set }
}

final class DefaultsSendHoldStore: SendHoldStore {
    static let key = "wallet.send.hold.v1"
    static let releasedKey = "wallet.send.hold.released.v1"
    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    var marker: SendHoldMarker? {
        get { read(Self.key) }
        set { write(newValue, Self.key) }
    }

    var released: SendHoldMarker? {
        get { read(Self.releasedKey) }
        set { write(newValue, Self.releasedKey) }
    }

    private func read(_ key: String) -> SendHoldMarker? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(SendHoldMarker.self, from: $0) }
    }

    private func write(_ value: SendHoldMarker?, _ key: String) {
        if let value, let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }
}

final class MemorySendHoldStore: SendHoldStore {
    var marker: SendHoldMarker?
    var released: SendHoldMarker?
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
    /// With no nonce to check, the hold lasts this long. (A marker that HAS a nonce is
    /// never dropped while no node answers: security.md M2.)
    static let blind: TimeInterval = 600
    /// A released marker whose number Base's count has fallen BELOW (a transaction queued
    /// before it was dropped) holds until it is this old. A day is far longer than any
    /// node keeps a waiting transaction.
    static let forget: TimeInterval = 86_400

    // One wording for both sheets: the earlier transaction may have been a send, a swap
    // or a swap's approval, and the next one may be any of them.
    static let waitSentence = "Your last transaction from this wallet may still be on its way. Wait a minute, then try again."
    static let wentOutSentence = "Your last transaction from this wallet did go out. Look at Activity on the Wallet tab before you send or trade again."

    /// Said in place of "Nothing was sent." when a hold stops a transaction at Confirm:
    /// this one did not go, but an earlier one may have.
    static let notNow = "Nothing was sent just now."
    /// The transaction's number could not be read from Base, so it is not sent (M2).
    static let noNumberSentence = "The app could not reach Base to check your wallet. Check your connection, then try again."

    static func verdict(_ marker: SendHoldMarker, counts: NonceCounts?, now: Date) -> Verdict {
        let age = now.timeIntervalSince(marker.at)
        // No number (a marker from an older build): there is nothing to ask Base about.
        guard let nonce = marker.nonce else { return age >= blind ? .clear : .wait }
        // A number, and no node to ask: never dropped on time alone.
        guard let counts else { return .wait }
        if counts.mined > nonce { return .wentOut }
        if counts.pending > nonce { return .wait }
        if counts.mined < nonce { return age >= blind ? .clear : .wait }
        return age >= settle ? .clear : .wait
    }

    /// True when the marker was left by this wallet. Another wallet's marker holds nothing here.
    static func isFor(_ marker: SendHoldMarker, wallet address: String) -> Bool {
        marker.address.lowercased() == address.lowercased()
    }

    /// A released marker (dropped as "never went out") against Base's counts now.
    /// `.clear`: the way is open. The caller then checks the count IS the marker's number.
    static func verdict(released pin: SendHoldMarker, counts: NonceCounts, now: Date) -> Verdict {
        guard let nonce = pin.nonce else { return .clear }
        // The number is used: the earlier transaction (or one from elsewhere) took it.
        if counts.mined > nonce { return .wentOut }
        // Something is waiting at that number after all.
        if counts.pending > nonce { return .wait }
        // The count fell below it: a new transaction would not take the earlier one's place.
        if counts.pending < nonce { return now.timeIntervalSince(pin.at) >= forget ? .clear : .wait }
        return .clear
    }

    /// What both sheets ask at Review: is an earlier transaction from this wallet still
    /// unaccounted for? Returns the sentence to show instead of a review, or nil when the
    /// way is clear. A marker that is settled is removed; "did go out" is said once.
    @MainActor
    static func sentence(for address: String, store: SendHoldStore, nonces: NonceSource, now: () -> Date) async -> String? {
        let before = store.marker
        let marker = before.flatMap { isFor($0, wallet: address) ? $0 : nil }
        let pin = store.released.flatMap { isFor($0, wallet: address) ? $0 : nil }
        guard marker != nil || pin != nil else { return nil }
        let counts = try? await nonces.counts(address)
        // The marker changed while Base was being asked: this answer is about the old one.
        // Gone: it was settled meanwhile. Replaced: a newer transaction is unaccounted for.
        guard store.marker == before else {
            if let newer = store.marker, isFor(newer, wallet: address) { return waitSentence }
            return nil
        }
        if let marker {
            switch verdict(marker, counts: counts, now: now()) {
            case .clear:
                store.marker = nil
                // Dropped as never having gone out: the next transaction must take its number.
                if marker.nonce != nil { store.released = marker }
                return nil
            case .wentOut:
                store.marker = nil
                dropReleased(for: address, upTo: marker.nonce, store: store)
                return wentOutSentence
            case .wait:
                return waitSentence
            }
        }
        // Only a released marker. With no node to ask, Review may open: Confirm asks again
        // and sends nothing without an answer.
        guard let counts else { return nil }
        return stopAtConfirm(for: address, counts: counts, store: store, now: now())
    }

    /// What both executors ask at Confirm, BEFORE Face ID, with the counts they just read
    /// (the transaction will carry `counts.pending` or, after an approval, the next number).
    /// Returns the sentence that stops this transaction, or nil.
    @MainActor
    static func stopAtConfirm(for address: String, counts: NonceCounts, store: SendHoldStore, now: Date) -> String? {
        if let marker = store.marker, isFor(marker, wallet: address) { return waitSentence }
        guard let pin = store.released, isFor(pin, wallet: address) else { return nil }
        switch verdict(released: pin, counts: counts, now: now) {
        case .wentOut:
            store.released = nil
            return wentOutSentence
        case .wait:
            return waitSentence
        case .clear:
            // Forgotten (no number, or a day old with the count below it).
            if counts.pending != pin.nonce { store.released = nil }
            return nil
        }
    }

    /// An outcome was SEEN for the transaction `mine` was written for, so its marker goes.
    /// `mined`: a receipt two nodes agree on (confirmed or rejected). The number is used
    /// up, so a released marker for it or an earlier one means nothing any more.
    /// Not mined: the wallet refused before anything left the phone; a released marker stays.
    @MainActor
    static func seen(_ mine: SendHoldMarker, mined: Bool, store: SendHoldStore) {
        if store.marker == mine { store.marker = nil }
        if mined { dropReleased(for: mine.address, upTo: mine.nonce, store: store) }
    }

    @MainActor
    private static func dropReleased(for address: String, upTo nonce: Int?, store: SendHoldStore) {
        guard let pin = store.released, isFor(pin, wallet: address), let nonce else { return }
        if (pin.nonce ?? Int.min) <= nonce { store.released = nil }
    }
}

/// security.md N2 (2026-12-01): one process-wide answer to "is a send or a swap in flight
/// right now?", for anything that could take the screen away from under its sheet (the
/// router, a link, an intent). Both executors count themselves in from the instant Confirm
/// is pressed until their run ends. It decides nothing by itself: the hold marker is what
/// protects the money; this only lets a caller wait.
@MainActor
enum WalletTraffic {
    private(set) static var inFlight = 0
    static var isBusy: Bool { inFlight > 0 }
    static func begin() { inFlight += 1 }
    static func end() { inFlight = max(0, inFlight - 1) }
}
