import Foundation
import LocalAuthentication

// Lane wallet-core (2026-11-30): the seal on `WalletSigner.send`.
//
// A `SendPermit` is the only thing `send` accepts, and its initializer is
// `fileprivate` to THIS file. The one function that can make one is `SendGuard.issue`.
//
// Lane trade (2026-11-30): `issue` runs the verifier (`TradeGuard`: pinned
// allow-list, calldata reading, freshness, intent binding), then device
// authentication, and only then returns a permit for exactly that transaction.
// There is no debug bypass of authentication anywhere in this file.
//
// Wallet tab (2026-12-01): a second door, `issue(forTransfer:)`, for a plain send of
// ETH or USDC on Base (Debug builds only). Same order: the verifier (`TransferGuard`,
// which builds the transaction and reads it back), device authentication, then a permit
// for exactly that transaction. These two functions are the only ways to get one.

/// Proof that the verifier passed this exact transaction. Cannot be made outside this file.
struct SendPermit: Equatable, Sendable {
    let tx: EvmTx
    /// fix-ios #6: single use, short lived. `SendFloor` consumes `id` on the first send
    /// (even one that then fails) and refuses a permit older than `lifetime`.
    let id: UUID
    /// `ProcessInfo.systemUptime` at issue: monotonic, so a clock change cannot extend it.
    let issuedUptime: TimeInterval
    static let lifetime: TimeInterval = 60

    fileprivate init(tx: EvmTx) {
        self.tx = tx
        self.id = UUID()
        self.issuedUptime = ProcessInfo.processInfo.systemUptime
    }
}

/// The permits already used. Process-wide, behind a lock.
enum PermitLedger {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var used: Set<UUID> = []

    /// True the first time for an id, false ever after.
    static func consume(_ id: UUID) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return used.insert(id).inserted
    }
}

enum SendGuardError: Error, Equatable {
    /// The verifier refused the step.
    case refused(GuardRefusal)
    /// Face ID / passcode did not pass, or the device cannot ask for it.
    case notAuthenticated(DeviceAuthProblem)
}

enum DeviceAuthProblem: Error, Equatable, Sendable {
    /// No passcode on this device, or a simulator: the app refuses rather than skipping.
    case unavailable
    case cancelled
    case failed

    var sentence: String {
        switch self {
        case .unavailable: return "This iPhone cannot confirm it is you (no passcode set), so the app will not sign."
        case .cancelled: return "You closed the confirmation."
        case .failed: return "Face ID or the passcode did not match."
        }
    }
}

/// Device authentication, behind a protocol so tests can inject a fake.
protocol DeviceAuthenticator: Sendable {
    func authenticate(reason: String) async throws
}

/// The real one: `LocalAuthentication`, `.deviceOwnerAuthentication` (Face ID or passcode).
struct LocalDeviceAuthenticator: DeviceAuthenticator {
    func authenticate(reason: String) async throws {
        #if targetEnvironment(simulator)
        // A simulator has no owner to confirm. Refuse; never skip.
        throw DeviceAuthProblem.unavailable
        #else
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            throw DeviceAuthProblem.unavailable
        }
        do {
            let ok = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            guard ok else { throw DeviceAuthProblem.failed }
        } catch let la as LAError {
            switch la.code {
            case .userCancel, .appCancel, .systemCancel, .userFallback: throw DeviceAuthProblem.cancelled
            case .passcodeNotSet, .biometryNotAvailable, .biometryNotEnrolled: throw DeviceAuthProblem.unavailable
            default: throw DeviceAuthProblem.failed
            }
        }
        #endif
    }
}

enum SendGuard {
    /// What the system sheet says.
    static let reason = "Sign this trade"

    /// The single way to get a `SendPermit`: verify, authenticate, verify again
    /// (Face ID can sit open past a deadline), then a permit bound to exactly this
    /// step's transaction. The executor asks for a new permit for every send, and
    /// `send` refuses a permit issued for any other transaction.
    static func issue(
        for step: SwapStep,
        in build: SwapBuild,
        verifier: TradeGuard,
        authenticator: DeviceAuthenticator
    ) async throws -> (permit: SendPermit, reading: StepReading) {
        let reading = try check(step, build, verifier)
        do {
            try await authenticator.authenticate(reason: reason)
        } catch let problem as DeviceAuthProblem {
            throw SendGuardError.notAuthenticated(problem)
        } catch {
            throw SendGuardError.notAuthenticated(.failed)
        }
        let again = try check(step, build, verifier)
        guard again.tx == reading.tx else { throw SendGuardError.refused(.malformed) }
        // fix-ios #2: the permit carries the transaction the guard rebuilt from its own
        // parse, not the server's text. The executor sends `permit.tx`.
        return (SendPermit(tx: reading.tx), reading)
    }

    private static func check(_ step: SwapStep, _ build: SwapBuild, _ verifier: TradeGuard) throws -> StepReading {
        do {
            return try verifier.verify(step: step, in: build)
        } catch let refusal as GuardRefusal {
            throw SendGuardError.refused(refusal)
        }
    }
}

// MARK: - A plain send (wallet tab)

extension SendGuard {
    /// What the system sheet says for a send: the amount and where it goes.
    static func reason(for reading: TransferReading) -> String { reading.line }

    /// The single way to get a `SendPermit` for a send: verify (the guard builds the
    /// transaction and reads it back), authenticate, then a permit bound to exactly
    /// that transaction. Nothing in a send changes with time, so there is no second
    /// verify after Face ID as there is for a swap.
    static func issue(
        forTransfer intent: TransferIntent,
        verifier: TransferGuard,
        balances: TransferBalances,
        authenticator: DeviceAuthenticator
    ) async throws -> (permit: SendPermit, reading: TransferReading) {
        let reading: TransferReading
        do {
            reading = try verifier.verify(intent, balances: balances)
        } catch let refusal as TransferRefusal {
            throw TransferGuardError.refused(refusal)
        }
        do {
            try await authenticator.authenticate(reason: reason(for: reading))
        } catch let problem as DeviceAuthProblem {
            throw TransferGuardError.notAuthenticated(problem)
        } catch {
            throw TransferGuardError.notAuthenticated(.failed)
        }
        return (SendPermit(tx: reading.tx), reading)
    }
}

enum TransferGuardError: Error, Equatable {
    /// The verifier refused the send.
    case refused(TransferRefusal)
    /// Face ID / passcode did not pass, or the device cannot ask for it.
    case notAuthenticated(DeviceAuthProblem)
}

// MARK: - A plan (squad ios-plan, 2026-12-15)
//
// Lane guard hardened this section the same day. The door, in full:
//
//   confirm   the door's own floor on every step, the wallet, Face ID ONCE (the system
//             sheet says the door's own sentence, made from what it read), the floor and
//             the wallet again, then a `PlanConfirmation` that holds the plan itself.
//   issue     the SAME plan (every field, not only its bytes), a confirmation still fresh
//             on two clocks, steps once each and in order, the floor again, then a
//             `SendPermit` for the transaction the door rebuilt from its own parse.
//
// The floor does not rest on a recipe being right. Whatever a recipe read, the door
// itself checks that a step is written the one canonical way, goes where its reading
// says, carries ETH only when it is a wrap of exactly that much, that an approval is
// exact, for the very next step's contract and amount, and that the plan ends in the one
// thing the wish asked for, read by the wish's own recipe.

/// Proof that the person confirmed ONE plan, on this phone, a moment ago. Cannot be made
/// outside this file. It holds the plan it was given for: a plan with the same bytes
/// (`Plan.digest`) and any other field changed is a different plan.
struct PlanConfirmation: Equatable, Sendable {
    let digest: String
    /// `ProcessInfo.systemUptime` when Face ID passed: monotonic.
    let issuedUptime: TimeInterval
    fileprivate let id: UUID
    /// The plan that was confirmed, whole.
    fileprivate let plan: Plan
    /// One transaction per step, rebuilt by the door from its own parse. A permit carries
    /// one of these, never the text it was handed.
    fileprivate let sealed: [EvmTx]
    /// `PlanClock.now()` when Face ID passed: a second clock, which also counts the time
    /// the phone was asleep (`systemUptime` stops then).
    fileprivate let issuedClock: TimeInterval
    /// How long one confirmation lasts: long enough for an approval and the step after it
    /// to be included on Base, short enough that a phone put down is not still confirmed.
    static let lifetime: TimeInterval = 180

    fileprivate init(plan: Plan, digest: String, sealed: [EvmTx]) {
        self.plan = plan
        self.digest = digest
        self.sealed = sealed
        self.id = UUID()
        self.issuedUptime = ProcessInfo.processInfo.systemUptime
        self.issuedClock = PlanClock.now()
    }
}

enum PlanGuardError: Error, Equatable {
    /// The door refused the plan or the step.
    case refused(PlanRefusal)
    /// Face ID / passcode did not pass, or the device cannot ask for it.
    case notAuthenticated(DeviceAuthProblem)
}

/// Seconds on a monotonic clock that keeps counting while the phone sleeps. A clock
/// change cannot move it, and neither can putting the phone down.
enum PlanClock {
    static func now() -> TimeInterval { TimeInterval(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1_000_000_000 }
}

/// Whose wallet this phone would sign with right now.
enum PlanHolder: Equatable, Sendable {
    /// A stand-in wallet (Debug builds only): it signs nothing, so there is nobody to match.
    case standIn
    /// The app's real wallet: its address, or nil when nobody is logged in.
    case real(String?)
}

/// Which step of each live confirmation is next. Pure, so its clock can be a test's own.
/// A confirmation is in the book from Face ID until its last step is issued, it runs out,
/// or it is swept: nothing stays for ever.
struct PlanStepBook {
    private struct Entry {
        var next: Int
        let steps: Int
        let opened: TimeInterval
    }

    private var entries: [UUID: Entry] = [:]

    var count: Int { entries.count }
    func holds(_ id: UUID) -> Bool { entries[id] != nil }

    /// Drop every confirmation that has run out. (`now` may be a moment old: two callers
    /// read the clock before they reach the lock. An old `now` only sweeps less.)
    mutating func sweep(now: TimeInterval) {
        entries = entries.filter { now - $0.value.opened <= PlanConfirmation.lifetime }
    }

    mutating func open(_ id: UUID, steps: Int, now: TimeInterval) {
        sweep(now: now)
        guard steps > 0, entries[id] == nil else { return }
        entries[id] = Entry(next: 0, steps: steps, opened: now)
    }

    /// True once for each step, in order. The last step closes the confirmation.
    mutating func take(_ id: UUID, step: Int, now: TimeInterval) -> Bool {
        sweep(now: now)
        guard var entry = entries[id], now >= entry.opened, entry.next == step, step < entry.steps else { return false }
        entry.next = step + 1
        entries[id] = entry.next == entry.steps ? nil : entry
        return true
    }

    mutating func close(_ id: UUID) { entries[id] = nil }
}

/// The one book of the process, behind a lock.
private enum PlanStepLedger {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var book = PlanStepBook()

    static func open(_ id: UUID, steps: Int, now: TimeInterval) {
        lock.lock(); defer { lock.unlock() }
        book.open(id, steps: steps, now: now)
    }

    static func take(_ id: UUID, step: Int, now: TimeInterval) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return book.take(id, step: step, now: now)
    }

    static func close(_ id: UUID) {
        lock.lock(); defer { lock.unlock() }
        book.close(id)
    }

    static func holds(_ id: UUID) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return book.holds(id)
    }
}

extension SendGuard {
    static let planChanged = PlanRefusal(code: "plan-changed", sentence: "This plan changed after you confirmed it, so the app will not sign it. Start it again.")
    static let planExpired = PlanRefusal(code: "plan-expired", sentence: "The confirmation ran out before this step. Nothing more was sent. Start it again.")
    static let planOrder = PlanRefusal(code: "plan-order", sentence: "This step was already signed, or is out of order, so the app will not sign it.")
    static let planUnread = PlanRefusal(code: "plan-unread", sentence: "The app could not read a step of this plan back as what you were shown, so it will not sign it.")
    static let planWallet = PlanRefusal(code: "plan-wallet", sentence: "This plan was made for a different wallet than the one logged in, so the app will not sign it. Start it again.")

    /// A plan is one step, or an approval and the step it is for, and in front of a lend
    /// that is short of its token, one swap of ETH for it.
    static let planMostSteps = 3
    /// A plan's swap must still be valid for at least this long when it is confirmed, and
    /// for `TradeGuard.safetyMargin` when it is handed out to be sent.
    static let planSwapLeastLeft: TimeInterval = 60
    /// The most a plan's swap may pay over Chainlink's price for the least it buys. The
    /// maker allows the pool 2% and adds 0.5% for the price moving; the door allows 3%.
    static let planSwapPriceTolerance: Decimal = 0.03
    static let planPrice = PlanRefusal(code: "plan-price", sentence: "The app could not check this plan's swap against Chainlink's price just now, so it will not sign it. Try again.")
    static let planPriceOff = PlanRefusal(code: "plan-price-off", sentence: "This plan's swap would pay more than 3% over Chainlink's price for what it buys, so the app will not sign it. Try again for a fresh price.")
    static let planStale = PlanRefusal(code: "plan-stale", sentence: "This plan's swap was priced a few minutes ago, so the app will not sign it at that price. Try again for a fresh one.")

    /// What the door read: the transactions it rebuilt, and its own sentence for the plan.
    private struct PlanSeal: Equatable {
        let txs: [EvmTx]
        let sentence: String
        /// The plan's swap, read from its own bytes. Nil: no swap.
        var swap: FundRecipe.Swap?
    }

    private static func kind(for verb: PlanWish.Verb) -> PlanReading.Kind {
        switch verb {
        case .supply: return .supply
        case .withdraw: return .withdraw
        case .wrap: return .wrap
        case .unwrap: return .unwrap
        case .register: return .register
        }
    }

    /// The door's own floor, on every step, whatever a recipe did.
    ///
    /// - The plan is for a wallet written the canonical way, on Base, with one to three
    ///   steps, numbered from 0: a swap that pays for it (or none), an approval (or none),
    ///   and the thing the wish asked for.
    /// - Exactly one recipe takes the wish, and THAT recipe reads every step but a swap.
    /// - A swap is the phone's own (`FundRecipe` reads it, byte for byte): first, never
    ///   last, only in front of a lend, only ETH for the token the lend takes, and for no
    ///   more of it GUARANTEED than the lend takes (what the pool gives above the minimum
    ///   stays in the wallet). Its ETH is exactly what its reading says leaves, and its
    ///   title is the phone's own words for those bytes. Its PRICE is not checked here
    ///   (this is pure): `confirm` holds it to Chainlink's (`checkSwapPrice`).
    /// - A step's transaction is written the one canonical way: `to` 20 bytes of lowercase
    ///   hex, `data` whole bytes of lowercase hex with at least a selector, `value` plain
    ///   digits with no leading zero ("0" for none, never left out). So `Plan.digest` has
    ///   one spelling per transaction, and nil, "0x0" or "00" for a value are refused.
    /// - The step reads back, through the registry (exactly one recipe), as the reading the
    ///   card shows, and goes to the contract that reading names.
    /// - ETH rides only on a wrap, on a name's registration or on a swap (all 2026-12-16
    ///   but the wrap), and then exactly what the reading says leaves.
    /// - An approval is exact (`PlanApprove.read`), is never last, and is for the next
    ///   step: its spender is the contract the next step goes to, its amount what the next
    ///   step's reading says leaves, and its token the phone's own pin for the symbol that
    ///   reading names (`PinnedBase.swapToken`).
    /// - The last step, and only the last, is the thing the wish asked for.
    /// - The plan's own three lines are the last reading's: `leaves` and `arrives` are
    ///   equal to it, and `line` is the door's own sentence. One exception, because the
    ///   bytes carry no amount: a step that moves "all" as shares (its reading's `atoms` is
    ///   empty). There the number on the plan is the chain's, read when the plan was made;
    ///   the token and the place must still be the reading's, the line must still be the
    ///   phone's own sentence for that number, and Face ID says the reading's words.
    private static func verify(_ plan: Plan) throws -> PlanSeal {
        let unread = PlanGuardError.refused(planUnread)
        let takers = PlanRecipes.all.filter { $0.takes(plan.wish) }
        guard StrictASCII.address(plan.wallet) == plan.wallet,
              (1...planMostSteps).contains(plan.steps.count),
              plan.wish.chainId == WalletChain.base,
              takers.count == 1, let recipe = takers.first,
              let last = plan.steps.last, last.reading.kind == kind(for: plan.wish.verb),
              let moved = last.reading.leaves
        else { throw unread }

        var sealed: [EvmTx] = []
        var swap: FundRecipe.Swap?
        for (index, step) in plan.steps.enumerated() {
            let tx = step.tx
            guard step.id == index, tx.chainId == WalletChain.base,
                  let to = StrictASCII.address(tx.to),
                  let data = ABIReader(tx.data), data.byteCount >= 4,
                  let value = StrictASCII.value(tx.value)
            else { throw unread }
            let rebuilt = EvmTx(to: to, data: "0x" + data.hex, value: value.canonical, chainId: WalletChain.base)
            guard rebuilt == tx,
                  let reading = PlanRecipes.reading(of: rebuilt, wallet: plan.wallet), reading == step.reading,
                  reading.contract == to
            else { throw unread }
            // Who must read it: the phone's own swap for a swap, the wish's recipe for the rest.
            let reader: any PlanRecipe = reading.kind == .swap ? FundRecipe() : recipe
            guard reader.reading(of: rebuilt, wallet: plan.wallet) == reading else { throw unread }

            if reading.kind == .wrap || reading.kind == .register || reading.kind == .swap {
                guard value.atoms > 0, reading.leaves?.atoms == value.canonical else { throw unread }
            } else {
                guard value.atoms == 0 else { throw unread }
            }

            let isLast = index == plan.steps.count - 1
            if reading.kind == .swap {
                // First, never last, only in front of a lend, and only for what the lend
                // takes: the same token, and no more of it.
                guard index == 0, !isLast, plan.wish.verb == .supply, swap == nil,
                      step.app == FundRecipe.app,
                      let read = FundRecipe.read(rebuilt, wallet: plan.wallet), step.title == FundRecipe.title(read),
                      reading.leaves?.symbol == "ETH", let bought = reading.arrives, bought.place == nil,
                      bought.symbol == moved.symbol, moved.place == nil,
                      // The token by its address, not only by its name.
                      let lent = PinnedBase.swapToken(moved.symbol), !lent.isNative, lent.address == read.token.address,
                      let boughtAtoms = Atoms.parse(bought.atoms), let movedAtoms = Atoms.parse(moved.atoms),
                      boughtAtoms > 0, boughtAtoms <= movedAtoms
                else { throw unread }
                swap = read
            } else if reading.kind == .approve {
                guard !isLast, let approval = PlanApprove.read(rebuilt) else { throw unread }
                let next = plan.steps[index + 1]
                guard next.reading.kind != .approve, next.tx.to == approval.spender,
                      let taken = next.reading.leaves,
                      let amount = PlanABI.digits(approval.atoms), taken.atoms == amount,
                      let token = PinnedBase.swapToken(taken.symbol), !token.isNative, token.address == approval.token
                else { throw unread }
            } else {
                guard isLast else { throw unread }
            }
            sealed.append(rebuilt)
        }

        // The card's display line and its two rows.
        let arrives = last.reading.arrives
        if moved.atoms.isEmpty {
            guard plan.leaves.symbol == moved.symbol, plan.leaves.place == moved.place,
                  plan.arrives.symbol == arrives?.symbol, plan.arrives.place == arrives?.place
            else { throw unread }
        } else {
            guard plan.leaves == moved, plan.arrives == arrives else { throw unread }
        }
        // What a register buys is said from the READING (the bytes), never from the wish.
        let line = PlanWords.sentence(plan.wish.verb, app: plan.wish.app, token: plan.leaves.symbol, amount: .exact(plan.leaves.human), for: plan.arrives.line)
        var sentence = PlanWords.sentence(plan.wish.verb, app: plan.wish.app, token: moved.symbol, amount: .exact(moved.human), for: arrives?.line)
        guard plan.line == line, !line.isEmpty, !sentence.isEmpty else { throw unread }
        // A plan paid for with ETH says so first, with the ETH that leaves:
        // "Swap 0.000401 ETH, then lend 1 USDC on Morpho". The token the swap buys is the
        // one the sentence already names (checked above).
        if swap != nil {
            guard let first = plan.steps.first?.reading, first.kind == .swap, let eth = first.leaves else { throw unread }
            sentence = PlanWords.funded(sentence, paying: eth)
        }
        return PlanSeal(txs: sealed, sentence: sentence, swap: swap)
    }

    /// The door's own price for a plan's swap, asked before Face ID: the ETH it takes is at
    /// most what its guaranteed minimum is worth at Chainlink's price, and 3% (and the one
    /// millionth of an ETH the amount is rounded up by). Chainlink is read here, by the
    /// door, from two nodes: what the plan's maker checked is not taken on trust. A feed
    /// that cannot be read, or is old: refused. One-sided on purpose: a swap that pays too
    /// little ETH for its minimum harms nobody, Uniswap refuses it.
    private static func checkSwapPrice(_ seal: PlanSeal, prices: PlanChainReading, now: Date) async throws {
        guard let swap = seal.swap else { return }
        guard let ethUsd = (try? await FundRecipe.ethUsd(chain: prices, now: now)) ?? nil, ethUsd > 0 else {
            throw PlanGuardError.refused(planPrice)
        }
        let most = FundRecipe.fairWei(for: swap.minimum, token: swap.token, ethUsd: ethUsd) * (1 + planSwapPriceTolerance) + FundRecipe.ethStep
        guard swap.ethIn <= most else { throw PlanGuardError.refused(planPriceOff) }
    }

    /// Is the plan's swap (when it has one) still good to sign? `least`: the seconds it
    /// must still be valid for. Never further ahead than the phone's own builder writes
    /// (and a minute): a swap that could be held and landed much later is refused.
    private static func checkSwapClock(_ seal: PlanSeal, least: TimeInterval, now: Date) throws {
        guard let deadline = seal.swap?.deadline else { return }
        let left = TimeInterval(deadline) - now.timeIntervalSince1970
        guard left >= least, left <= FundRecipe.deadlineAhead + 60 else { throw PlanGuardError.refused(planStale) }
    }

    /// What Face ID says for a plan: the door's own words, made from the wish's verb and
    /// app (both checked against the steps) and from what the last step's reading says
    /// leaves. It is `plan.line` (the door requires that) except for a step that moves
    /// "all" as shares, where the door says the reading's words ("Withdraw all your USDC
    /// from Morpho") and the plan's line has the chain's number. Nil: the door would
    /// refuse this plan.
    static func sentence(for plan: Plan) -> String? { try? verify(plan).sentence }

    /// The run is over (done, failed, stopped, or its outcome was not seen): the
    /// confirmation opens nothing more, whatever is left of its three minutes. Ending one
    /// twice, or one that already ran out, does nothing.
    static func end(_ confirmation: PlanConfirmation) { PlanStepLedger.close(confirmation.id) }

    /// The wallet this phone signs with. A plan is confirmed only for that wallet.
    private static func holder() async -> PlanHolder {
        #if DEBUG
        if Features.walletStandIn != nil { return .standIn }
        #endif
        return .real(await MainActor.run { AppWallet.shared.address })
    }

    private static func check(_ plan: Plan, heldBy holder: PlanHolder) throws {
        guard case .real(let address) = holder else { return }
        guard let address else { throw PlanGuardError.refused(.noWallet) }
        guard StrictASCII.address(address) == plan.wallet else { throw PlanGuardError.refused(planWallet) }
    }

    /// One confirmation for a whole plan: the floor on every step, the wallet, Face ID once
    /// (the sheet says the door's own sentence), then the floor and the wallet again. The
    /// third way to a `SendPermit` starts here.
    static func confirm(_ plan: Plan, authenticator: DeviceAuthenticator) async throws -> PlanConfirmation {
        try await confirm(plan, authenticator, holder: { await holder() }, prices: PlanChain.live)
    }

    #if DEBUG
    /// For tests: the same door, told whose wallet the phone holds.
    static func confirm(_ plan: Plan, authenticator: DeviceAuthenticator,
                        holder: @escaping @Sendable () async -> PlanHolder,
                        prices: PlanChainReading = PlanChain.live) async throws -> PlanConfirmation {
        try await confirm(plan, authenticator, holder: holder, prices: prices)
    }

    /// For tests: is this confirmation still in the book?
    static func isOpen(_ confirmation: PlanConfirmation) -> Bool { PlanStepLedger.holds(confirmation.id) }
    #endif

    private static func confirm(_ plan: Plan, _ authenticator: DeviceAuthenticator,
                                holder: @Sendable () async -> PlanHolder,
                                prices: PlanChainReading) async throws -> PlanConfirmation {
        let seal = try verify(plan)
        try checkSwapClock(seal, least: planSwapLeastLeft, now: Date())
        try await checkSwapPrice(seal, prices: prices, now: Date())
        try check(plan, heldBy: await holder())
        let digest = plan.digest
        do {
            try await authenticator.authenticate(reason: seal.sentence)
        } catch let problem as DeviceAuthProblem {
            throw PlanGuardError.notAuthenticated(problem)
        } catch {
            throw PlanGuardError.notAuthenticated(.failed)
        }
        // Face ID can sit open: the floor and the wallet are asked again after it.
        let again = try verify(plan)
        guard again == seal, plan.digest == digest else { throw PlanGuardError.refused(planChanged) }
        try checkSwapClock(again, least: planSwapLeastLeft, now: Date())
        try check(plan, heldBy: await holder())
        let confirmation = PlanConfirmation(plan: plan, digest: digest, sealed: seal.txs)
        PlanStepLedger.open(confirmation.id, steps: seal.txs.count, now: confirmation.issuedClock)
        return confirmation
    }

    /// A permit for step `index` of the confirmed plan, and only that: the plan is the one
    /// that was confirmed (every field), the confirmation is fresh, the steps go in order
    /// and once each, and the step passes the floor again. The permit carries the
    /// transaction the door rebuilt: send `permit.tx`.
    ///
    /// `uptime` is the caller's reading of `systemUptime` (the runner hands in its own; a
    /// test hands in a later one). It can only END a confirmation early. It cannot keep one
    /// alive: the door also reads a clock of its own that no caller can hand it
    /// (`PlanClock`), and both must say the confirmation is fresh.
    static func issue(
        forStep index: Int,
        of plan: Plan,
        confirmation: PlanConfirmation,
        uptime: TimeInterval = ProcessInfo.processInfo.systemUptime,
        now: Date = Date()
    ) throws -> SendPermit {
        guard confirmation.digest == plan.digest, confirmation.plan == plan else { throw PlanGuardError.refused(planChanged) }
        let clock = PlanClock.now()
        let age = uptime - confirmation.issuedUptime
        let slept = clock - confirmation.issuedClock
        guard age >= 0, age <= PlanConfirmation.lifetime, slept >= 0, slept <= PlanConfirmation.lifetime else {
            // Run out: it leaves the book, and no later call brings it back.
            PlanStepLedger.close(confirmation.id)
            throw PlanGuardError.refused(planExpired)
        }
        guard plan.steps.indices.contains(index) else { throw PlanGuardError.refused(planOrder) }
        let seal = try verify(plan)
        guard seal.txs == confirmation.sealed else { throw PlanGuardError.refused(planChanged) }
        // The swap itself is handed out only while Uniswap would still take it. The steps
        // after it are not held to its clock: by then it has landed.
        // `now` is a caller's reading of the clock, as `uptime` is: it can only make the
        // door stricter. An earlier one than the door's own is not listened to.
        if plan.steps[index].reading.kind == .swap {
            try checkSwapClock(seal, least: TradeGuard.safetyMargin, now: max(now, Date()))
        }
        guard PlanStepLedger.take(confirmation.id, step: index, now: clock) else { throw PlanGuardError.refused(planOrder) }
        return SendPermit(tx: confirmation.sealed[index])
    }
}
