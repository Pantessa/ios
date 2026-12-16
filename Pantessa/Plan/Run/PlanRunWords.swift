import Foundation

// Squad ios-plan (2026-12-15), lane run.
//
// Every sentence a stopped run says. Two per failure, as on the trade sheet: what happened,
// and where the money is now. Pure, so each one is pinned in `PlanRunnerTests`.
//
// The rule for the money sentence: it is composed from what the phone READ BACK out of the
// steps (`PlanReading.kind`, `leaves`, `arrives`, `contractName`) and from the approval's
// own bytes (`PlanApprove.read`), and from nothing else. Where the phone cannot read a
// fact, the sentence says less. It never says "nothing was sent" about a step whose
// outcome the app did not see.
//
// Plain words: "transaction number" not "nonce", and never an address or a hash in a
// sentence (the card has the hashes, in `PlanFailure.hashes` and `PlanRunner.stoppedHash`).

enum PlanRunWords {
    static let nothingSent = "Nothing was sent."
    static let whereToLook = "Look at Activity on the Wallet tab before you try again."

    static let nothingToSign = "There is nothing to sign."
    static let otherWallet = "This plan was made for a different wallet from the one that is logged in."
    static let notChecked = "The app could not check this plan."

    /// What a step is called in a sentence: "the approval", "the lend". The card's own
    /// words (`PlanWords`: Lend, Withdraw, Wrap, Unwrap), so a failure reads in one voice
    /// with the line above it and the word under its tile.
    static func noun(_ kind: PlanReading.Kind) -> String {
        switch kind {
        case .approve: return "approval"
        case .supply: return "lend"
        case .withdraw: return "withdrawal"
        case .wrap: return "wrap"
        case .unwrap: return "unwrap"
        case .swap: return "swap"
        case .register: return "registration"
        }
    }

    // MARK: What happened

    static func expired(_ kind: PlanReading.Kind) -> String { "Your confirmation ran out before the \(noun(kind)) could be sent." }
    static func away(_ kind: PlanReading.Kind) -> String { "The app left the screen before the \(noun(kind)) could be sent, so it stopped." }
    static func notSent(_ kind: PlanReading.Kind) -> String { "Your wallet did not send the \(noun(kind))." }
    static func lost(_ kind: PlanReading.Kind) -> String { "We could not confirm whether your \(noun(kind)) was sent." }
    static func unconfirmed(_ kind: PlanReading.Kind) -> String { "The \(noun(kind)) was sent, but the app could not confirm what happened to it." }
    static func notSeen(_ kind: PlanReading.Kind) -> String { "The \(noun(kind)) was sent, but the app did not see Base include it." }
    static func rejected(_ kind: PlanReading.Kind) -> String { "The network rejected the \(noun(kind))." }

    // MARK: Where the money is

    /// The first `landed` steps went through (two nodes agreed on each) and NOTHING else
    /// left the phone. "Nothing was sent." when none did.
    static func stopped(_ plan: Plan, landed: Int) -> String {
        let done = Array(plan.steps.prefix(landed))
        guard !done.isEmpty else { return nothingSent }
        var out = [went(done) + " and nothing else was sent."]
        out += arrivals(done)
        out += allowances(done, in: plan, alone: done.count == 1)
        return out.joined(separator: " ")
    }

    /// Step `step` was included and rejected by the network: it changed nothing but the fee.
    static func rejected(_ plan: Plan, landed: Int, step: Int) -> String {
        let done = Array(plan.steps.prefix(landed))
        guard plan.steps.indices.contains(step) else { return stopped(plan, landed: landed) }
        let reading = plan.steps[step].reading
        var out: [String] = []
        if !done.isEmpty { out.append(went(done) + "; the \(noun(reading.kind)) did not.") }
        if let leaves = reading.leaves {
            out.append(leaves.place == nil
                ? "\(capital(yours(leaves))) is still in your wallet; only the network fee was spent."
                : "\(capital(yours(leaves))) has not moved; only the network fee was spent.")
        } else {
            out.append("No money moved; only the network fee was spent.")
        }
        out += arrivals(done)
        out += allowances(done, in: plan, alone: false)
        return out.joined(separator: " ")
    }

    /// The app did not see what became of step `step`. `sent`: the wallet answered with a
    /// transaction (so it is out there); false: the wallet was asked and the answer was lost.
    static func unseen(_ plan: Plan, landed: Int, step: Int, sent: Bool) -> String {
        let done = Array(plan.steps.prefix(landed))
        guard plan.steps.indices.contains(step) else { return whereToLook }
        let reading = plan.steps[step].reading
        var out: [String] = []
        if !done.isEmpty { out.append(went(done) + ".") }
        // A swap that landed moved money: say how much, whatever became of the next step.
        out += arrivals(done.filter { $0.reading.kind == .swap })
        let name = "The \(noun(reading.kind))"
        let may = sent ? "may have gone through" : "may still go through"
        if let leaves = reading.leaves {
            out.append("\(name) \(may), and \(yours(leaves)) \(sent ? "may have moved" : "may move").")
        } else if reading.kind == .approve {
            out.append("\(name) \(may). It moves no money by itself.")
        } else {
            out.append("\(name) \(may).")
        }
        out.append(whereToLook)
        return out.joined(separator: " ")
    }

    // MARK: Pieces

    /// "The approval went through" · "The first step went through" · "The first 2 steps went through"
    private static func went(_ done: [PlanStep]) -> String {
        if done.allSatisfy({ $0.reading.kind == .approve }) {
            return done.count == 1 ? "The approval went through" : "The approvals went through"
        }
        // A plan paid for with ETH: say which steps by name, the swap is real money.
        if done.first?.reading.kind == .swap {
            if done.count == 1 { return "The swap went through" }
            if done.count == 2, done[1].reading.kind == .approve { return "The swap and the approval went through" }
        }
        return done.count == 1 ? "The first step went through" : "The first \(done.count) steps went through"
    }

    /// What the wallet has because of the steps that landed: "You now have 0.01 WETH."
    /// A step whose bytes carry no amount (a withdraw of everything) says nothing here:
    /// the phone did not read how much arrived.
    private static func arrivals(_ done: [PlanStep]) -> [String] {
        done.compactMap { step in
            guard let arrives = step.reading.arrives, hasAmount(arrives) else { return nil }
            // A swap's amount is its minimum, and the wallet may have held some already.
            if step.reading.kind == .swap, let leaves = step.reading.leaves {
                return "It took \(leaves.line) and left at least \(arrives.line) in your wallet."
            }
            return "You now have \(arrives.line)."
        }
    }

    /// "your 50 USDC in Morpho" · "all your USDC in Morpho". A reading with an amount is a
    /// number and a symbol; one without (the bytes carry shares, not an amount) is already
    /// in words that say whose it is, so "your" is not said twice.
    private static func yours(_ money: PlanMoney) -> String {
        hasAmount(money) ? "your \(money.line)" : money.line
    }

    private static func hasAmount(_ money: PlanMoney) -> Bool {
        guard let first = money.human.unicodeScalars.first else { return false }
        return ("0"..."9").contains(first)
    }

    private static func capital(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }

    /// What each landed approval allows, read from its own bytes.
    private static func allowances(_ done: [PlanStep], in plan: Plan, alone: Bool) -> [String] {
        let approvals = done.filter { $0.reading.kind == .approve }
        return approvals.compactMap { approval in
            guard let allowed = allowance(of: approval, in: plan) else { return nil }
            let subject = alone ? "It" : (approvals.count == 1 ? "The approval" : "An approval")
            return "\(subject) lets \(allowed.spender) take \(allowed.amount) and no more."
        }
    }

    /// What a landed approval allows, in words: who may take, and exactly how much.
    ///
    /// The spender and the amount are read from the approval's own calldata. The words for
    /// them come from the step the approval is for: the later step of this plan that is
    /// sent to that same contract and takes exactly that many atoms. Its reading is the
    /// phone's own read-back, so its name and its amount are the phone's own words. If no
    /// later step matches, nothing is said (nil) rather than guessed.
    static func allowance(of approval: PlanStep, in plan: Plan) -> (spender: String, amount: String)? {
        guard approval.reading.kind == .approve, let read = PlanApprove.read(approval.tx) else { return nil }
        for step in plan.steps where step.id > approval.id {
            guard let leaves = step.reading.leaves, StrictASCII.address(step.reading.contract) == read.spender,
                  Atoms.parse(leaves.atoms) == read.atoms else { continue }
            return (step.reading.contractName, "\(leaves.human) \(leaves.symbol)")
        }
        return nil
    }
}
