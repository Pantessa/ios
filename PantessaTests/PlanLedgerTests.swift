import Foundation
import Testing
@testable import Pantessa

// Squad ios-plan (2026-12-15), lane run: `PlanLedger`, the receipts of finished plans on
// this phone. Every test has a `UserDefaults` suite of its own, removed when it ends; none
// touches `UserDefaults.standard`.

private final class LedgerStore {
    let name = "plan.ledger.tests.\(UUID().uuidString)"
    let defaults: UserDefaults
    init() { defaults = UserDefaults(suiteName: name)! }
    deinit { defaults.removePersistentDomain(forName: name) }
}

private let alice = "0x8f3a41c07d2be95a66f01c2d94e7b35a0c1d2e4f"
private let bob = "0x1111111111111111111111111111111111111111"

private func hash(_ n: Int) -> String { "0x" + String(repeating: "0", count: 60) + String(format: "%04x", n) }

private func receipt(_ n: Int, wallet: String = alice, words: String = "lend 50 usdc on morpho", steps: Int = 1) -> PlanReceipt {
    PlanReceipt(words: words, line: "Lend 50 USDC on Morpho", app: "morpho", wallet: wallet,
                hashes: (0..<steps).map { hash(n * 10 + $0) }, date: Date(timeIntervalSince1970: 1_797_000_000 + Double(n)))
}

@Suite struct PlanLedgerTests {
    @Test func aNewPhoneHasNoReceipts() {
        let store = LedgerStore()
        #expect(PlanLedger.receipts(for: alice, store: store.defaults).isEmpty)
        #expect(store.defaults.object(forKey: PlanLedger.key) == nil)
    }

    @Test func newestFirst() {
        let store = LedgerStore()
        PlanLedger.add(receipt(2), store: store.defaults)
        PlanLedger.add(receipt(3), store: store.defaults)
        PlanLedger.add(receipt(1), store: store.defaults)
        #expect(PlanLedger.receipts(for: alice, store: store.defaults) == [receipt(3), receipt(2), receipt(1)])
    }

    @Test func perWalletAndTheWalletIsLowercased() {
        let store = LedgerStore()
        let shouting = "0x8F3A41C07D2BE95A66F01C2D94E7B35A0C1D2E4F"
        PlanLedger.add(receipt(1, wallet: shouting), store: store.defaults)
        PlanLedger.add(receipt(2, wallet: bob), store: store.defaults)
        // Kept under the lowercase address, read back by either spelling.
        #expect(PlanLedger.receipts(for: alice, store: store.defaults) == [receipt(1)])
        #expect(PlanLedger.receipts(for: shouting, store: store.defaults) == [receipt(1)])
        #expect(PlanLedger.receipts(for: bob, store: store.defaults) == [receipt(2, wallet: bob)])
        #expect(PlanLedger.receipts(for: "0x2222222222222222222222222222222222222222", store: store.defaults).isEmpty)
        #expect(PlanLedger.receipts(for: "not a wallet", store: store.defaults).isEmpty)
    }

    @Test func cappedAtFiftyAndTheOldestGoFirst() {
        let store = LedgerStore()
        for n in 1...(PlanLedger.cap + 5) { PlanLedger.add(receipt(n), store: store.defaults) }
        let kept = PlanLedger.receipts(for: alice, store: store.defaults)
        #expect(PlanLedger.cap == 50)
        #expect(kept.count == 50)
        #expect(kept.first == receipt(55))
        #expect(kept.last == receipt(6))
    }

    @Test func theSamePlanAddedTwiceIsKeptOnce() {
        let store = LedgerStore()
        PlanLedger.add(receipt(1), store: store.defaults)
        PlanLedger.add(receipt(1), store: store.defaults)
        #expect(PlanLedger.receipts(for: alice, store: store.defaults).count == 1)
    }

    @Test func oneHashPerStepIsKeptInOrder() {
        let store = LedgerStore()
        PlanLedger.add(receipt(4, steps: 2), store: store.defaults)
        #expect(PlanLedger.receipts(for: alice, store: store.defaults).first?.hashes == [hash(40), hash(41)])
    }

    @Test func whatIsNotAReceiptIsNotKept() {
        let store = LedgerStore()
        let date = Date(timeIntervalSince1970: 1_797_000_000)
        // No hash: nothing was sent, so there is nothing to keep.
        PlanLedger.add(PlanReceipt(words: "w", line: "l", app: "morpho", wallet: alice, hashes: [], date: date), store: store.defaults)
        // Something that is not a hash.
        PlanLedger.add(PlanReceipt(words: "w", line: "l", app: "morpho", wallet: alice, hashes: ["0x12"], date: date), store: store.defaults)
        PlanLedger.add(PlanReceipt(words: "w", line: "l", app: "morpho", wallet: alice, hashes: [hash(1), "javascript:alert(1)"], date: date), store: store.defaults)
        // Something that is not a wallet.
        PlanLedger.add(PlanReceipt(words: "w", line: "l", app: "morpho", wallet: "alice.eth", hashes: [hash(1)], date: date), store: store.defaults)
        #expect(store.defaults.object(forKey: PlanLedger.key) == nil)
    }

    @Test func aLongSentenceIsBounded() {
        let store = LedgerStore()
        PlanLedger.add(receipt(1, words: String(repeating: "lend ", count: 1_000)), store: store.defaults)
        #expect(PlanLedger.receipts(for: alice, store: store.defaults).first?.words.count == PlanLedger.longestText)
    }

    @Test func oneKeyAndNothingButTheReceipt() throws {
        let store = LedgerStore()
        PlanLedger.add(receipt(1, steps: 2), store: store.defaults)
        // One key of the ledger's own in the suite.
        let keys = store.defaults.persistentDomain(forName: store.name)?.keys.sorted() ?? []
        #expect(keys == [PlanLedger.key])
        // And in it, exactly a receipt's six fields: no secret, no balance.
        let data = try #require(store.defaults.data(forKey: PlanLedger.key))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: [[String: Any]]])
        #expect(Array(json.keys) == [alice])
        #expect(json[alice]?.first.map { Set($0.keys) } == ["words", "line", "app", "wallet", "hashes", "date"])
    }

    @Test func whatIsOnDiskIsReadAsStrictlyAsWhatIsAdded() throws {
        let store = LedgerStore()
        // Written by something else: a receipt filed under another wallet, and one with a bad hash.
        let planted: [String: [PlanReceipt]] = [
            alice: [receipt(1), receipt(2, wallet: bob),
                    PlanReceipt(words: "w", line: "l", app: "a", wallet: alice, hashes: ["nope"], date: Date())],
            "not-a-wallet": [receipt(3)],
        ]
        store.defaults.set(try JSONEncoder().encode(planted), forKey: PlanLedger.key)
        #expect(PlanLedger.receipts(for: alice, store: store.defaults) == [receipt(1)])
        #expect(PlanLedger.receipts(for: bob, store: store.defaults).isEmpty)
        // Something that is not the ledger's JSON at all reads as empty and does not crash.
        store.defaults.set(Data("{".utf8), forKey: PlanLedger.key)
        #expect(PlanLedger.receipts(for: alice, store: store.defaults).isEmpty)
        store.defaults.set("a string", forKey: PlanLedger.key)
        #expect(PlanLedger.receipts(for: alice, store: store.defaults).isEmpty)
        PlanLedger.add(receipt(5), store: store.defaults)
        #expect(PlanLedger.receipts(for: alice, store: store.defaults) == [receipt(5)])
    }

    @Test func forgettingOneWalletLeavesTheOther() {
        let store = LedgerStore()
        PlanLedger.add(receipt(1), store: store.defaults)
        PlanLedger.add(receipt(2, wallet: bob), store: store.defaults)
        PlanLedger.forget(alice, store: store.defaults)
        #expect(PlanLedger.receipts(for: alice, store: store.defaults).isEmpty)
        #expect(PlanLedger.receipts(for: bob, store: store.defaults).count == 1)
        PlanLedger.forget(bob, store: store.defaults)
        #expect(store.defaults.object(forKey: PlanLedger.key) == nil)
    }

    @Test func onlySoManyWalletsAreKept() {
        let store = LedgerStore()
        for n in 1...(PlanLedger.walletCap + 2) {
            let wallet = "0x" + String(repeating: "0", count: 38) + String(format: "%02x", n)
            PlanLedger.add(receipt(n, wallet: wallet), store: store.defaults)
        }
        let first = "0x" + String(repeating: "0", count: 38) + "01"
        let last = "0x" + String(repeating: "0", count: 38) + String(format: "%02x", PlanLedger.walletCap + 2)
        #expect(PlanLedger.receipts(for: first, store: store.defaults).isEmpty)
        #expect(PlanLedger.receipts(for: last, store: store.defaults).count == 1)
    }

    @Test func addingSaysSo() async {
        let store = LedgerStore()
        // A wallet no other test adds for: the notification is one centre for the whole
        // app, and the tests of this suite run side by side.
        let mine = "0x" + String(repeating: "5a", count: 20)
        await confirmation { told in
            let token = NotificationCenter.default.addObserver(forName: PlanLedger.didChange, object: nil, queue: nil) { note in
                if note.object as? String == mine { told() }
            }
            PlanLedger.add(receipt(1, wallet: mine), store: store.defaults)
            NotificationCenter.default.removeObserver(token)
        }
    }

    @MainActor @Test func aFinishedRunIsWhatTheLedgerKeeps() async {
        // The runner hands its receipt to `record` once; the app's `record` is `PlanLedger.add`.
        let store = LedgerStore()
        let defaults = store.defaults
        let kept = receipt(7, steps: 2)
        let record: (PlanReceipt) -> Void = { PlanLedger.add($0, store: defaults) }
        record(kept)
        #expect(PlanLedger.receipts(for: alice, store: defaults) == [kept])
    }
}
