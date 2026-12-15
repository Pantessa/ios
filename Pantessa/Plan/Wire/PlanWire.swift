import Foundation

// Squad ios-plan, lane talk. The site's answer, read into a WISH. Pure.
//
// THE RULE: the phone builds what it signs. A transaction the site built is never signed,
// stored or shown. Here it is read into a wish through a recipe, and thrown away: what
// leaves this file is a `PlanWish` (a verb, an app, a token, an amount, the person's own
// words) and nothing of the site's bytes, addresses or text. The phone then builds its own
// transactions from that wish (`PlanMaker`), with its own pins and its own approvals.
//
// What is read, and how strictly:
// - `txRequest` (one transaction) or `txChain.steps[].tx` (one to four), never both.
// - every field with `StrictASCII`: `to` an address, `data` hex, `value` canonical decimal
//   digits or absent, `chainId` the JSON number 8453 and nothing else.
// - a key this file does not know, in the transaction, the step or the chain: no wish.
// - EXACTLY ONE step must read as a wish through the phone's recipes, and every other step
//   must be a plain exact approval. The site's approvals are checked for being no more
//   than that, then dropped: the phone decides its own.
// - anything else to sign or to answer beside it (an order, a vote, a job, a paid plan, a
//   standing order, a card, a question with choices, a gate), a blocked answer, or the
//   site's own checks not passing: no wish.
// - the wallet is the address this turn sent. No wallet, no wish.
// - the person typed something in this conversation. Nothing typed, no wish.
//
// THE WORDS (squad ios-plan security M3 and L6). What a wish DOES (its verb, app, token and
// amount) comes from the site's transaction; the words on the card and the receipt must
// never say something else. So the phone's own reader (`PlanReader`) reads the sentence
// the person asked this turn with:
// - it reads as this same wish: the person's typed words are kept, as they wrote them;
// - it reads as a DIFFERENT wish (50 typed and 5,000 built, "withdraw" typed and a lend
//   built): the answer is wrong and the phone knows it. No wish;
// - it does not read at all (loose words: "put my idle dollars to work"): the words are
//   the phone's own sentence for what the wish does (`PlanWords.sentence`).
// When the turn was a choice the person pressed, its sentence was written by the site: it
// is checked the same way and is never the words. The site's words are never the words.
//
// No wish is never an error: the answer falls back to the honest hand-off card.

enum PlanWire {
    /// The most steps a chain may have and still be read.
    static let stepsMax = 4

    /// How a transaction is read as a wish, whether the phone can then build it, and how
    /// the phone reads a typed sentence. `phone` is the app's own; a test passes its own.
    struct Recipes: Sendable {
        var wish: @Sendable (EvmTx, String) -> PlanWish?
        var takes: @Sendable (PlanWish) -> Bool
        /// The phone's own reader of a sentence (lane say's `PlanReader`): every word or nil.
        var says: @Sendable (String) -> PlanWish?

        static let phone = Recipes(
            wish: { PlanRecipes.wish(in: $0, wallet: $1) },
            takes: { PlanRecipes.recipe(for: $0) != nil },
            says: { PlanReader.read($0) }
        )
    }

    /// The wish in the route's JSON object, or nil.
    ///
    /// - `wallet`: the address this turn sent as `walletAddress`.
    /// - `words`: the last sentence the person typed in this conversation.
    /// - `pressed`: when this turn was a choice the person pressed and not typed words,
    ///   the sentence of that choice (the site's). Nil for a typed turn.
    static func wish(in object: [String: Any], wallet: String?, words: String, pressed: String? = nil, recipes: Recipes = .phone) -> PlanWish? {
        guard let wallet = StrictASCII.address(wallet) else { return nil }
        let typed = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return nil }
        guard settled(object), let txs = transactions(object) else { return nil }

        var wish: PlanWish?
        for tx in txs {
            if let read = recipes.wish(tx, wallet) {
                // A second step that moves money: not one wish, so not a wish.
                guard wish == nil else { return nil }
                wish = read
            } else if PlanApprove.read(tx) == nil {
                // Not a wish and not a plain exact approval: something the phone cannot name.
                return nil
            }
        }
        guard var wish, wish.chainId == WalletChain.base, recipes.takes(wish) else { return nil }

        // The words are the phone's own sentence for what the wish does, whatever the
        // recipe wrote, unless the person's own typed sentence says exactly this.
        wish.words = PlanWords.sentence(wish.verb, app: wish.app, token: wish.token, amount: wish.amount)
        if let pressed {
            // The person pressed a choice. Its sentence is the site's: checked, never kept.
            if let said = recipes.says(pressed), !agree(said: said, built: wish) { return nil }
        } else if let said = recipes.says(typed) {
            guard agree(said: said, built: wish) else { return nil }
            // "all my USDC", typed: the phone does what was typed, and its recipe reads
            // how much that is from the chain itself, not from the site's number.
            if said.amount == .all { wish.amount = .all }
            wish.words = typed
        }
        return wish
    }

    /// Does the wish the phone read in a sentence agree with the wish built from the
    /// site's transaction? The same verb, app and token; the same amount, or "all" said
    /// where an exact amount was built (the site wrote the balance out). An exact amount
    /// said where "all" was built does not agree.
    static func agree(said: PlanWish, built: PlanWish) -> Bool {
        guard said.verb == built.verb, said.app == built.app,
              said.token.uppercased() == built.token.uppercased(), said.chainId == built.chainId
        else { return false }
        if let asked = said.market, let got = built.market, asked != got { return false }
        switch (said.amount, built.amount) {
        case (.all, _): return true
        case (.exact, .all): return false
        case (.exact(let asked), .exact(let got)):
            guard let asked = number(asked), let got = number(got) else { return false }
            return asked == got
        }
    }

    /// "50", "50.0", "0.004": plain ASCII digits with at most one point, as a number.
    private static func number(_ text: String) -> Decimal? {
        guard !text.isEmpty, text.unicodeScalars.allSatisfy({ StrictASCII.isDigit($0) || $0 == "." }),
              text.filter({ $0 == "." }).count <= 1, text != "."
        else { return nil }
        return Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))
    }

    // MARK: Nothing else beside it

    /// Keys that mean the answer carries something more than one settled thing to do.
    static let besides = [
        "orderRequest", "voteRequest", "voteProposal", "jobId", "jobToken", "plan", "ticket",
        "dcaArm", "spotGuardArm", "guardianPolicyId", "card", "clarify",
        "connectWallet", "connectAsk", "signInGate", "rateGate", "planGate",
    ]

    /// Is there a value under this key at all? Only an absent key, `null` and `false` are not.
    static func carries(_ value: Any?) -> Bool {
        switch value {
        case nil, is NSNull: return false
        default: return flag(value) != false
        }
    }

    /// A JSON `true` or `false`, and only that (a number is not a flag).
    static func flag(_ value: Any?) -> Bool? {
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
        return number.boolValue
    }

    /// The answer is one settled thing: nothing else to sign, not blocked, and the site's
    /// own checks, when it sent them, passed.
    static func settled(_ object: [String: Any]) -> Bool {
        for key in besides where carries(object[key]) { return false }
        if carries(object["blocked"]) { return false }
        if object["phase"] as? String == "awaiting-signatures" { return false }
        if let guardrails = object["guardrails"], !(guardrails is NSNull) {
            guard let checks = guardrails as? [String: Any], flag(checks["ok"]) == true else { return false }
        }
        return true
    }

    // MARK: The transactions, strictly

    private static let txKeys: Set<String> = ["to", "data", "value", "chainId", "action"]
    private static let stepKeys: Set<String> = ["label", "title", "tx", "validUntil"]
    private static let chainKeys: Set<String> = ["summary", "steps", "refresh"]

    /// The one transaction of `txRequest`, or the one to four of `txChain`, each read
    /// strictly. Nil for both at once, neither, or anything misshapen.
    static func transactions(_ object: [String: Any]) -> [EvmTx]? {
        let single = object["txRequest"]
        let chain = object["txChain"]
        switch (carries(single), carries(chain)) {
        case (true, false):
            return transaction(single).map { [$0] }
        case (false, true):
            guard let chain = chain as? [String: Any], Set(chain.keys).isSubset(of: chainKeys),
                  // A step the site rebuilds later is not the step that was read.
                  !carries(chain["refresh"]),
                  let steps = chain["steps"] as? [Any], (1...stepsMax).contains(steps.count)
            else { return nil }
            var txs: [EvmTx] = []
            for step in steps {
                guard let step = step as? [String: Any], Set(step.keys).isSubset(of: stepKeys),
                      let tx = transaction(step["tx"])
                else { return nil }
                txs.append(tx)
            }
            return txs
        default:
            return nil
        }
    }

    /// One `EvmTxRequest`, strictly. The `action` label is the site's text and is not read.
    static func transaction(_ raw: Any?) -> EvmTx? {
        guard let raw = raw as? [String: Any], Set(raw.keys).isSubset(of: txKeys),
              let to = StrictASCII.address(raw["to"] as? String),
              chainIsBase(raw["chainId"])
        else { return nil }

        var data: String?
        if let field = raw["data"] {
            guard let text = field as? String, let body = StrictASCII.hexBody(text), body.utf8.count % 2 == 0 else { return nil }
            data = "0x" + body
        }

        var value: String?
        if let field = raw["value"] {
            // Wei as canonical decimal digits: no sign, no hex, no leading zero, ASCII only.
            guard let text = field as? String, let digits = StrictASCII.digits(text),
                  digits == "0" || digits.unicodeScalars.first != "0", Atoms.parse(digits) != nil
            else { return nil }
            value = digits
        }
        return EvmTx(to: to, data: data, value: value, chainId: WalletChain.base)
    }

    /// `chainId` is the JSON number 8453. A string, a flag, a fraction or any other chain is not.
    static func chainIsBase(_ raw: Any?) -> Bool {
        guard let number = raw as? NSNumber, !(raw is String), CFGetTypeID(number) != CFBooleanGetTypeID() else { return false }
        return number.doubleValue == Double(WalletChain.base) && number.intValue == WalletChain.base
    }
}
