import Foundation

// Squad ios-plan, lane card. The pure parts of the card: what each state shows, in words
// and in tiles. No view, no clock, no network. `PlanCardTests` pins every line here.

enum PlanFace {

    // MARK: The mosaic

    /// How one step's tile is drawn.
    enum Stone: Equatable, Sendable {
        /// Not sent yet: an outline.
        case unset
        /// The step in hand: being set.
        case inHand
        /// Included on Base: filled.
        case landed
        /// The step a run stopped on.
        case stopped
    }

    /// One tile per step, in order, for a phase.
    static func stones(steps: Int, phase: PlanPhase) -> [Stone] {
        guard steps > 0 else { return [] }
        switch phase {
        case .ready, .confirming:
            return Array(repeating: .unset, count: steps)
        case .working(let step, _):
            return (0..<steps).map { $0 < step ? .landed : ($0 == step ? .inHand : .unset) }
        case .done:
            return Array(repeating: .landed, count: steps)
        case .failed(let failure):
            // A hash is a step that went through. The step it stopped on is marked only
            // when it did not go through itself.
            let landed = min(failure.hashes.count, steps)
            return (0..<steps).map { $0 < landed ? .landed : ($0 == failure.step ? .stopped : .unset) }
        }
    }

    /// How many tiles are set.
    static func landed(_ stones: [Stone]) -> Int { stones.filter { $0 == .landed }.count }

    /// The small line beside the mosaic: "2 steps, signed once" at rest, "1 of 2 set" after.
    static func count(steps: Int, phase: PlanPhase) -> String {
        switch phase {
        case .ready, .confirming:
            return steps == 1 ? "1 step" : "\(steps) steps, signed once"
        default:
            return "\(landed(stones(steps: steps, phase: phase))) of \(steps) set"
        }
    }

    /// What VoiceOver says for the mosaic: every step by its title and where it stands.
    static func spoken(_ plan: Plan, phase: PlanPhase) -> String {
        let stones = stones(steps: plan.steps.count, phase: phase)
        return zip(plan.steps, stones).map { step, stone in
            let standing: String
            switch stone {
            case .unset: standing = "not sent yet"
            case .inHand: standing = "in hand"
            case .landed: standing = "done"
            case .stopped: standing = "stopped"
            }
            return "Step \(step.id + 1) of \(plan.steps.count): \(step.title), \(standing)"
        }.joined(separator: ". ")
    }

    /// A step's tile carries an app's mark only when the step is the app's own action.
    /// An approval and a wrap are plain stones: no company's mark stands for them.
    static func markedApp(_ step: PlanStep) -> String? {
        guard step.reading.kind != .approve, step.app != PlanWish.wrapped,
              AppCatalog.app(step.app) != nil else { return nil }
        return step.app
    }

    /// The one word under a step's tile: what the step does. A tile holds a colour or one
    /// mark and never text, so the word stands under it.
    static func caption(_ kind: PlanReading.Kind) -> String {
        switch kind {
        case .approve: return "Allow"
        case .supply: return "Lend"
        case .withdraw: return "Withdraw"
        case .wrap: return "Wrap"
        case .unwrap: return "Unwrap"
        case .swap: return "Swap"
        case .register: return "Register"
        }
    }

    // MARK: The checks

    static func checkCount(_ plan: Plan) -> Int { plan.steps.reduce(0) { $0 + $1.reading.checks.count } }

    /// "7 checks passed on this iPhone"
    static func checksLine(_ plan: Plan) -> String {
        let count = checkCount(plan)
        return count == 1 ? "1 check passed on this iPhone" : "\(count) checks passed on this iPhone"
    }

    /// "The WETH contract on Base 0x4200…0006": the contract a step goes to, by the phone's
    /// own name for it and its short address. The name starts a line here, so it starts
    /// with a capital whatever the recipe wrote.
    static func contractLine(_ reading: PlanReading) -> String {
        let name = reading.contractName.trimmingCharacters(in: .whitespaces)
        return (name.prefix(1).uppercased() + name.dropFirst() + " " + short(reading.contract)).trimmingCharacters(in: .whitespaces)
    }

    /// "0x8335…2913": the first six and the last four.
    static func short(_ hex: String) -> String {
        guard hex.count > 12 else { return hex }
        return "\(hex.prefix(6))\u{2026}\(hex.suffix(4))"
    }

    // MARK: While it runs

    /// The one line that stands where the button was. Nil when the button (or the receipt,
    /// or the failure) is there instead.
    static func status(_ phase: PlanPhase, plan: Plan) -> String? {
        switch phase {
        case .ready, .done, .failed:
            return nil
        case .confirming:
            return "Confirm with Face ID"
        case .working(let step, let work):
            let kind = plan.steps.indices.contains(step) ? plan.steps[step].reading.kind : nil
            switch work {
            case .checking: return "Checking your wallet on Base"
            case .sending: return kind == .approve ? "Approving" : (kind == .swap ? "Swapping" : "Sending")
            case .waiting: return "Waiting for Base"
            }
        }
    }

    /// A step is in flight: the sheet cannot be dragged away and Close is off.
    static func inFlight(_ phase: PlanPhase) -> Bool {
        switch phase {
        case .confirming, .working: return true
        case .ready, .done, .failed: return false
        }
    }

    // MARK: The receipt

    /// One word for a step on the receipt, beside its hash.
    static func word(_ kind: PlanReading.Kind) -> String {
        switch kind {
        case .approve: return "Approval"
        case .supply: return "Lend"
        case .withdraw: return "Withdraw"
        case .wrap: return "Wrap"
        case .unwrap: return "Unwrap"
        case .swap: return "Swap"
        case .register: return "Register"
        }
    }

    struct HashRow: Equatable, Identifiable, Sendable {
        let id: Int
        /// "Approval"
        let word: String
        /// "0x12ab…89ef"
        let short: String
        let hash: String
        /// Nil when the hash is not a hash: the row is shown and opens nothing.
        let link: URL?
    }

    /// One row per hash, in order, each named for its step. `madeUp`: a Debug stand-in's
    /// run, whose hashes are made up: the rows are shown and open nothing, so nobody is
    /// sent to a block explorer for a transaction that does not exist.
    static func hashRows(_ hashes: [String], plan: Plan, madeUp: Bool = false) -> [HashRow] {
        hashes.enumerated().map { index, hash in
            let kind = plan.steps.indices.contains(index) ? plan.steps[index].reading.kind : nil
            return HashRow(id: index, word: kind.map(word) ?? "Step \(index + 1)", short: short(hash),
                           hash: hash, link: madeUp ? nil : EvmRPC.basescan(tx: hash))
        }
    }

    /// The rows under a failure: the steps that went through, then the transaction the run
    /// stopped on when one was sent (rejected, or not seen to confirm), named for its step.
    static func hashRows(_ failure: PlanFailure, stopped: String?, plan: Plan, madeUp: Bool = false) -> [HashRow] {
        var rows = hashRows(failure.hashes, plan: plan, madeUp: madeUp)
        guard let stopped, !failure.hashes.contains(stopped) else { return rows }
        let kind = plan.steps.indices.contains(failure.step) ? plan.steps[failure.step].reading.kind : nil
        rows.append(HashRow(id: rows.count, word: kind.map(word) ?? "Step \(failure.step + 1)", short: short(stopped),
                            hash: stopped, link: madeUp ? nil : EvmRPC.basescan(tx: stopped)))
        return rows
    }

    /// "14:32": when it was done, on this phone's clock.
    static func time(_ date: Date, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: timeZone))
    }

    // MARK: The three large lines (security L1)

    /// The card's display line: the sentence the door itself vouches for, written from the
    /// last step's own reading (what the bytes say), in the phone's own words. The same
    /// sentence Face ID is given. Never `plan.line` when there is a reading to write it
    /// from: a line is a recipe's promise, a reading is what the door checked.
    /// (`SendGuard.sentence(for:)` is this sentence; see `PlanCardModel.line`.)
    static func line(_ plan: Plan) -> String {
        guard let last = plan.steps.last, last.reading.kind != .approve, let leaves = last.reading.leaves else { return plan.line }
        return PlanWords.sentence(plan.wish.verb, app: plan.wish.app, token: leaves.symbol, amount: .exact(leaves.human))
    }

    /// What leaves: the last step's own reading when it carries an amount. A step that
    /// moves "all" (a withdraw of everything carries shares, and its atoms are empty)
    /// has its amount on the plan, read from the chain.
    static func leaves(_ plan: Plan) -> PlanMoney {
        if let money = plan.steps.last?.reading.leaves, plan.steps.last?.reading.kind != .approve, !money.atoms.isEmpty { return money }
        return plan.leaves
    }

    // MARK: A plan paid for with ETH

    /// The swap in front of a plan, when it has one: the first step's own reading.
    static func swap(_ plan: Plan) -> PlanReading? {
        guard plan.steps.count > 1, let first = plan.steps.first?.reading, first.kind == .swap else { return nil }
        return first
    }

    /// The Leaves row. What leaves the WALLET: for a plan paid for with ETH that is the
    /// ETH the swap takes ("0.000401 ETH"), and beside it whatever part of the token the
    /// wallet already held ("0.000241 ETH and 0.4 USDC"). Both read from the steps.
    static func leavesLine(_ plan: Plan) -> String {
        let moved = leaves(plan)
        guard let swap = swap(plan), let eth = swap.leaves, let bought = swap.arrives,
              let movedAtoms = Atoms.parse(moved.atoms), let boughtAtoms = Atoms.parse(bought.atoms),
              bought.symbol == moved.symbol, let token = PinnedBase.swapToken(moved.symbol)
        else { return moved.line }
        let held = movedAtoms - boughtAtoms
        guard held > 0 else { return eth.line }
        return "\(eth.line) and \(Atoms.human(held, decimals: token.decimals, places: token.decimals)) \(moved.symbol)"
    }

    /// The Fee row of a plan paid for with ETH. Nil: no swap, no row.
    static func fee(_ plan: Plan) -> String? { swap(plan) == nil ? nil : feeWords }
    static let feeWords = "0.20% of the swap"

    static func arrives(_ plan: Plan) -> PlanMoney {
        if let last = plan.steps.last?.reading, last.kind != .approve, let money = last.arrives,
           let leaves = last.leaves, !leaves.atoms.isEmpty, !money.atoms.isEmpty { return money }
        return plan.arrives
    }

    // MARK: The words at the top

    /// The person's words stand above the plan's line, unless they ARE the line (a row the
    /// phone composed): the same sentence is not written twice.
    static func showsWords(_ words: String, line: String) -> Bool {
        let typed = words.trimmingCharacters(in: .whitespacesAndNewlines)
        return !typed.isEmpty && typed != line.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The same, for a wish: words that are the phone's own sentence for it are not the
    /// person's ("Withdraw all my USDC from Morpho", a row the phone composed, above the
    /// plan's "Withdraw all your USDC from Morpho" said one thing twice).
    static func showsWords(_ words: String, line: String, wish: PlanWish) -> Bool {
        let own = PlanWords.sentence(wish.verb, app: wish.app, token: wish.token, amount: wish.amount)
        return showsWords(words, line: line) && showsWords(words, line: own)
    }

    // MARK: A rate

    /// "4.10%", from a fraction a year. Nil for anything that is not a plain, small, positive
    /// number: a rate is a fact or it is not shown.
    static func rate(_ fraction: Double?) -> String? {
        guard let fraction, fraction.isFinite, fraction > 0, fraction < 10 else { return nil }
        return Format.number(fraction * 100, decimals: 2) + "%"
    }

    static let rateWords = "a year now"

    /// Only a plan that lends has a rate to show.
    static func asksRate(_ verb: PlanWish.Verb) -> Bool { verb == .supply }

    // MARK: Refused

    /// The one way on from a refusal.
    enum Way: Equatable, Sendable {
        case logIn
        case tryAgain
        /// Nothing the card can do: the sheet offers Close, the card in a conversation
        /// stands as the answer.
        case close
    }

    static func way(for refusal: PlanRefusal) -> Way {
        switch refusal.code {
        case PlanRefusal.noWallet.code: return .logIn
        case PlanRefusal.offline.code: return .tryAgain
        // A price that could not be checked, or was off, a moment ago may be fine now.
        case "fund-price", "fund-price-off": return .tryAgain
        default: return .close
        }
    }

    /// The wallet is logged in and waits for a second step this version cannot give.
    static let secondStep = PlanRefusal(code: "second-step", sentence: WalletStanding.secondStepSentence)
}
