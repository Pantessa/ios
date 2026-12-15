import Foundation

// Squad ios-plan (2026-12-15), lane run.
//
// The receipts of finished plans, kept on this phone only. Lane moves reads them for the
// wallet's activity; the runner adds one when a plan is done.
//
// What is kept is exactly a `PlanReceipt`: the words that started the plan, the phone's
// own line for it, the app, the wallet's public address, one transaction hash per step and
// the time. Never a secret, never a balance, never anything the site said. It is JSON in
// `UserDefaults` under ONE key, per wallet (lowercased), newest first, at most `cap` each.
// Nothing here is sent anywhere, and nothing here is read to decide what may be signed.

enum PlanLedger {
    /// The one key. The value is JSON: `[wallet: [PlanReceipt]]`.
    static let key = "plan.ledger.v1"
    /// Receipts kept per wallet. The oldest go first.
    static let cap = 50
    /// Wallets kept on one phone. Past it, the wallet whose newest receipt is oldest goes.
    static let walletCap = 8
    /// The longest sentence kept. A person's own words are short; this only bounds the store.
    static let longestText = 280
    /// Posted (on the caller's thread) after the receipts changed, so a screen that shows
    /// them can read again. The object is the wallet, lowercased.
    static let didChange = Notification.Name("plan.ledger.didChange")

    // No lock is held here, on purpose. Writing `UserDefaults` posts its change notification
    // before it returns, and an observer on the main queue is waited for: a lock held across
    // the write would stop the main thread dead the moment it asked for a receipt. The app
    // adds from the main actor only (the runner), and `UserDefaults` is safe to read from
    // any thread, so the read, change and write below need nothing more.

    /// Newest first, for one wallet.
    static func receipts(for wallet: String, store: UserDefaults = .standard) -> [PlanReceipt] {
        guard let wallet = StrictASCII.address(wallet) else { return [] }
        return read(store)[wallet] ?? []
    }

    /// Adds one finished plan. A receipt that does not read as one (no wallet, no hash, a
    /// hash that is not a hash) is not kept. The same plan added twice is kept once.
    static func add(_ receipt: PlanReceipt, store: UserDefaults = .standard) {
        guard let clean = clean(receipt) else { return }
        var all = read(store)
        var mine = all[clean.wallet] ?? []
        mine.removeAll { $0.id == clean.id }
        mine.append(clean)
        mine.sort { $0.date > $1.date }
        all[clean.wallet] = Array(mine.prefix(cap))
        while all.count > walletCap {
            guard let oldest = all.filter({ $0.key != clean.wallet }).min(by: { newest($0.value) < newest($1.value) })?.key else { break }
            all[oldest] = nil
        }
        write(all, store)
        NotificationCenter.default.post(name: didChange, object: clean.wallet)
    }

    /// Forget one wallet's receipts on this phone. Not called by the runner; here so the
    /// screen that owns signing out has one line to call.
    static func forget(_ wallet: String, store: UserDefaults = .standard) {
        guard let wallet = StrictASCII.address(wallet) else { return }
        var all = read(store)
        all[wallet] = nil
        write(all, store)
        NotificationCenter.default.post(name: didChange, object: wallet)
    }

    // MARK: Reading and writing

    private static func newest(_ receipts: [PlanReceipt]) -> Date { receipts.first?.date ?? .distantPast }

    /// The receipt as it is kept: the wallet lowercased, the sentences bounded, every hash
    /// a hash. Nil when it is not a receipt of something that was sent.
    private static func clean(_ receipt: PlanReceipt) -> PlanReceipt? {
        guard let wallet = StrictASCII.address(receipt.wallet), !receipt.hashes.isEmpty,
              receipt.hashes.count <= 8, receipt.hashes.allSatisfy(EvmRPC.isHash) else { return nil }
        return PlanReceipt(words: String(receipt.words.prefix(longestText)), line: String(receipt.line.prefix(longestText)),
                           app: String(receipt.app.prefix(64)), wallet: wallet,
                           hashes: receipt.hashes.map { $0.lowercased() }, date: receipt.date)
    }

    private static func read(_ store: UserDefaults) -> [String: [PlanReceipt]] {
        guard let data = store.data(forKey: key),
              let raw = try? JSONDecoder().decode([String: [PlanReceipt]].self, from: data) else { return [:] }
        // What is on disk is read as strictly as what is added: anything else is dropped.
        var out: [String: [PlanReceipt]] = [:]
        for (wallet, receipts) in raw {
            guard let wallet = StrictASCII.address(wallet) else { continue }
            let kept = receipts.compactMap(clean).filter { $0.wallet == wallet }.sorted { $0.date > $1.date }
            if !kept.isEmpty { out[wallet] = Array(kept.prefix(cap)) }
        }
        return out
    }

    private static func write(_ all: [String: [PlanReceipt]], _ store: UserDefaults) {
        if all.isEmpty {
            store.removeObject(forKey: key)
        } else if let data = try? JSONEncoder().encode(all) {
            store.set(data, forKey: key)
        }
    }
}
