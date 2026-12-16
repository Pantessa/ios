import Foundation
import Testing
@testable import Pantessa

// Squad ios-plan (2026-12-15), lane guard: the door a plan goes through
// (`SendGuard.confirm`, `SendGuard.issue(forStep:of:confirmation:)`).
// Real `WrapRecipe` plans, a fake authenticator, `MockSigner`. No network, nothing signed.

private let me = "0x7eca937acc3e65a7f12bf50dba2015e551ab261c"
private let other = "0x5aaeb6053f3e94c9b9a09f33669435e7ef1beaed"
private let cent = "10000000000000000"
private let centWord = String(repeating: "0", count: 50) + "2386f26fc10000"
private let facts = PlanFacts(eth: 50_000_000_000_000_000, balances: ["ETH": 50_000_000_000_000_000, "WETH": 20_000_000_000_000_000])

/// Counts how often Face ID was asked and what the sheet said.
private final class Asked: DeviceAuthenticator, @unchecked Sendable {
    private let lock = NSLock()
    private var said: [String] = []
    private let failure: Error?

    init(_ failure: Error? = nil) { self.failure = failure }

    var reasons: [String] { lock.lock(); defer { lock.unlock() }; return said }

    private func note(_ reason: String) { lock.lock(); defer { lock.unlock() }; said.append(reason) }

    func authenticate(reason: String) async throws {
        note(reason)
        if let failure { throw failure }
    }
}

/// A wallet answer that changes from one ask to the next.
private final class Holders: @unchecked Sendable {
    private let lock = NSLock()
    private var script: [PlanHolder]
    init(_ script: PlanHolder...) { self.script = script }
    func next() -> PlanHolder {
        lock.lock(); defer { lock.unlock() }
        return script.count > 1 ? script.removeFirst() : script[0]
    }
}

private struct NotAProblem: Error {}

/// `PlanStepBook` behind a reference, so an expectation can call what changes it.
private final class Book {
    private var book = PlanStepBook()
    var count: Int { book.count }
    func holds(_ id: UUID) -> Bool { book.holds(id) }
    func open(_ id: UUID, steps: Int, now: TimeInterval) { book.open(id, steps: steps, now: now) }
    func take(_ id: UUID, step: Int, now: TimeInterval) -> Bool { book.take(id, step: step, now: now) }
    func close(_ id: UUID) { book.close(id) }
    func sweep(now: TimeInterval) { book.sweep(now: now) }
}

private func wrapPlan(_ amount: String = "0.01", wallet: String = me) throws -> Plan {
    try WrapRecipe().plan(for: PlanWords.wish(.wrap, app: PlanWish.wrapped, token: "ETH", amount: .exact(amount)), wallet: wallet, facts: facts)
}

private func morphoFacts(balance: Decimal = 120_000_000, allowance: Decimal = 0, token: String = "USDC") -> PlanFacts {
    let market = MorphoPins.market(token: token)!
    var facts = PlanFacts()
    facts.eth = 2_000_000_000_000_000
    facts.balances[market.token] = token == "USDC" ? balance : 2_000_000_000_000_000_000
    facts.allowances[PlanFacts.allowanceKey(token: market.token, spender: MorphoPins.singleton)] = allowance
    facts.positions[PlanFacts.positionKey(app: "morpho", market: nil, token: market.token)] = 50_250_000
    facts.positions[PlanFacts.positionKey(app: "morpho", market: market.id, token: market.token)] = 50_250_000
    facts.positions[MorphoRecipe.sharesKey(market)] = Atoms.parse("48000000000000")!
    facts.positions[MorphoRecipe.liquidityKey(market)] = 100_000_000_000
    return facts
}

/// A real Morpho lend: an approval and the lend, unless the chain already allows it.
private func lendPlan(_ amount: String = "50", token: String = "USDC", wallet: String = me, allowance: Decimal = 0) throws -> Plan {
    try MorphoRecipe().plan(for: PlanWords.wish(.supply, app: "morpho", token: token, amount: .exact(amount)), wallet: wallet,
                            facts: morphoFacts(allowance: allowance, token: token))
}

private func unwrapPlan(_ amount: PlanWish.Amount = .exact("0.01")) throws -> Plan {
    try WrapRecipe().plan(for: PlanWords.wish(.unwrap, app: PlanWish.wrapped, token: "WETH", amount: amount), wallet: me, facts: facts)
}

private extension Plan {
    /// The same plan with pieces swapped: what a bug or an attacker upstream of the door could hand it.
    func with(wish: PlanWish? = nil, wallet: String? = nil, steps: [PlanStep]? = nil, line: String? = nil,
              leaves: PlanMoney? = nil, arrives: PlanMoney? = nil) -> Plan {
        Plan(wish: wish ?? self.wish, wallet: wallet ?? self.wallet, steps: steps ?? self.steps, line: line ?? self.line,
             leaves: leaves ?? self.leaves, arrives: arrives ?? self.arrives)
    }

    /// Step 0 with another transaction, keeping the reading the card would show.
    func withTx(to: String? = nil, data: String?? = nil, value: String?? = nil, chainId: Int? = nil) -> Plan {
        let step = steps[0]
        let tx = EvmTx(to: to ?? step.tx.to, data: data ?? step.tx.data, value: value ?? step.tx.value, chainId: chainId ?? step.tx.chainId)
        return with(steps: [PlanStep(id: step.id, app: step.app, title: step.title, tx: tx, reading: step.reading)])
    }

    func withReading(_ reading: PlanReading) -> Plan {
        let step = steps[0]
        return with(steps: [PlanStep(id: step.id, app: step.app, title: step.title, tx: step.tx, reading: reading)])
    }
}

private extension PlanReading {
    func with(kind: Kind? = nil, leaves: PlanMoney?? = nil, arrives: PlanMoney?? = nil, contract: String? = nil,
              contractName: String? = nil, checks: [String]? = nil) -> PlanReading {
        PlanReading(kind: kind ?? self.kind, leaves: leaves ?? self.leaves, arrives: arrives ?? self.arrives,
                    contract: contract ?? self.contract, contractName: contractName ?? self.contractName, checks: checks ?? self.checks)
    }
}

/// The door's refusal code for a confirm, "auth" when Face ID did not pass, nil when it let the plan through.
private func confirmRefusal(_ plan: Plan, auth: Asked = Asked(), holder: PlanHolder = .standIn) async -> String? {
    do { _ = try await SendGuard.confirm(plan, authenticator: auth, holder: { holder }); return nil }
    catch PlanGuardError.refused(let refusal) { return refusal.code }
    catch PlanGuardError.notAuthenticated { return "auth" }
    catch { return "other" }
}

private func issueRefusal(_ step: Int, _ plan: Plan, _ confirmation: PlanConfirmation, uptime: TimeInterval? = nil) -> String? {
    do {
        if let uptime { _ = try SendGuard.issue(forStep: step, of: plan, confirmation: confirmation, uptime: uptime) }
        else { _ = try SendGuard.issue(forStep: step, of: plan, confirmation: confirmation) }
        return nil
    }
    catch PlanGuardError.refused(let refusal) { return refusal.code }
    catch { return "other" }
}

@Suite struct PlanGuardTests {
    // MARK: The way through

    @Test func onePlanOneFaceIDOnePermitForExactlyItsTransaction() async throws {
        let plan = try wrapPlan()
        let auth = Asked()
        let confirmation = try await SendGuard.confirm(plan, authenticator: auth)
        #expect(auth.reasons == ["Wrap 0.01 ETH"])
        #expect(confirmation.digest == plan.digest)
        #expect(SendGuard.isOpen(confirmation))

        let permit = try SendGuard.issue(forStep: 0, of: plan, confirmation: confirmation)
        #expect(permit.tx == EvmTx(to: PinnedBase.weth, data: "0xd0e30db0", value: cent, chainId: 8453))
        #expect(permit.tx == plan.steps[0].tx)
        #expect(auth.reasons.count == 1) // a step is not a second Face ID

        // The signer's own floor takes it once, for that transaction only.
        let signer = MockSigner(address: me)
        _ = try await signer.send(permit.tx, permit: permit, nonce: 7)
        #expect(signer.sent == [plan.steps[0].tx])
        await #expect(throws: SendRefusal.permitUsed) { try await signer.send(permit.tx, permit: permit, nonce: 8) }
    }

    @Test func aPermitForAStepSignsNothingElse() async throws {
        let plan = try wrapPlan()
        let confirmation = try await SendGuard.confirm(plan, authenticator: Asked())
        let permit = try SendGuard.issue(forStep: 0, of: plan, confirmation: confirmation)
        let signer = MockSigner(address: me)
        let bigger = EvmTx(to: PinnedBase.weth, data: "0xd0e30db0", value: "20000000000000000", chainId: 8453)
        await #expect(throws: SendRefusal.noPermit) { try await signer.send(bigger, permit: permit, nonce: 1) }
        await #expect(throws: SendRefusal.noPermit) { try await signer.send(try unwrapPlan().steps[0].tx, permit: permit, nonce: 1) }
        #expect(signer.sent.isEmpty)
    }

    @Test func theUnwrapGoesThroughTheSameDoor() async throws {
        let plan = try unwrapPlan(.all)
        let auth = Asked()
        let confirmation = try await SendGuard.confirm(plan, authenticator: auth)
        #expect(auth.reasons == ["Unwrap 0.02 WETH"])
        let permit = try SendGuard.issue(forStep: 0, of: plan, confirmation: confirmation)
        #expect(permit.tx.value == "0")
        #expect(permit.tx.data == "0x2e1a7d4d" + String(repeating: "0", count: 50) + "470de4df820000")
    }

    // MARK: Face ID

    @Test func withoutFaceIDThereIsNoConfirmation() async throws {
        let plan = try wrapPlan()
        for problem in [DeviceAuthProblem.cancelled, .failed, .unavailable] {
            await #expect(throws: PlanGuardError.notAuthenticated(problem)) {
                try await SendGuard.confirm(plan, authenticator: Asked(problem))
            }
        }
        // Anything else the authenticator throws is a failure, never a pass.
        await #expect(throws: PlanGuardError.notAuthenticated(.failed)) {
            try await SendGuard.confirm(plan, authenticator: Asked(NotAProblem()))
        }
        // The simulator has no owner to ask: the real authenticator refuses.
        await #expect(throws: PlanGuardError.notAuthenticated(.unavailable)) {
            try await SendGuard.confirm(plan, authenticator: LocalDeviceAuthenticator())
        }
    }

    @Test func aPlanWhoseOwnLinesAreNotWhatItsStepsDoIsRefused() async throws {
        // The steps unwrap everything; the lines on the plan say something smaller and kinder.
        let honest = try unwrapPlan(.all)
        let little = PlanMoney(symbol: "WETH", human: "0.0001", atoms: "100000000000000")
        let lies: [Plan] = [
            honest.with(line: "Wrap 0.0001 ETH"),
            honest.with(line: "Unwrap 0.0001 WETH"),
            honest.with(line: ""),
            honest.with(line: honest.line + " "),
            honest.with(leaves: little),
            honest.with(line: "Unwrap 0.0001 WETH", leaves: little),     // a line that agrees with a false row
            honest.with(leaves: PlanMoney(symbol: "WETH", human: "0.02", atoms: "20000000000000000", place: "in Morpho")),
            honest.with(arrives: PlanMoney(symbol: "ETH", human: "2", atoms: "2000000000000000000")),
            honest.with(arrives: PlanMoney(symbol: "USDC", human: "0.02", atoms: "20000000000000000")),
        ]
        for lie in lies {
            let auth = Asked()
            #expect(await confirmRefusal(lie, auth: auth) == "plan-unread", "\(lie.line)")
            #expect(auth.reasons.isEmpty)
            #expect(SendGuard.sentence(for: lie) == nil)
        }
        let auth = Asked()
        _ = try await SendGuard.confirm(honest, authenticator: auth)
        #expect(auth.reasons == ["Unwrap 0.02 WETH"])
    }

    @Test func forAnHonestPlanTheDoorsSentenceIsThePlansLine() throws {
        for plan in [try wrapPlan(), try wrapPlan("0.0498"), try unwrapPlan(), try unwrapPlan(.all)] {
            #expect(SendGuard.sentence(for: plan) == plan.line)
        }
        #expect(SendGuard.sentence(for: try wrapPlan().withTx(value: .some(nil))) == nil)
    }

    // MARK: Whose wallet

    @Test func aPlanIsConfirmedOnlyForTheWalletThePhoneHolds() async throws {
        let plan = try wrapPlan()
        let nobody = Asked(), stranger = Asked(), mine = Asked()
        #expect(await confirmRefusal(plan, auth: nobody, holder: .real(nil)) == "no-wallet")
        #expect(await confirmRefusal(plan, auth: stranger, holder: .real(other)) == "plan-wallet")
        #expect(await confirmRefusal(plan, auth: stranger, holder: .real("not an address")) == "plan-wallet")
        // Refused before Face ID is ever asked.
        #expect(nobody.reasons.isEmpty && stranger.reasons.isEmpty)
        // The wallet's own spelling of its address (a checksum) is the same wallet.
        #expect(await confirmRefusal(plan, auth: mine, holder: .real("0x7eCA937acC3E65a7f12bF50dBA2015E551Ab261c")) == nil)
        #expect(mine.reasons.count == 1)
    }

    @Test func aWalletThatChangedWhileFaceIDWasOpenIsRefused() async throws {
        let plan = try wrapPlan()
        let holders = Holders(.real(me), .real(other))
        let auth = Asked()
        await #expect(throws: PlanGuardError.refused(SendGuard.planWallet)) {
            try await SendGuard.confirm(plan, authenticator: auth, holder: { holders.next() })
        }
        #expect(auth.reasons.count == 1)
        let gone = Holders(.real(me), .real(nil))
        await #expect(throws: PlanGuardError.refused(.noWallet)) {
            try await SendGuard.confirm(plan, authenticator: Asked(), holder: { gone.next() })
        }
    }

    @Test func aTestProcessRunsOnAStandInWallet() async throws {
        // No `-wallet YES`: the door has no real wallet to match, and the stand-in signs nothing.
        #expect(Features.walletStandIn != nil)
        _ = try await SendGuard.confirm(try wrapPlan(wallet: other), authenticator: Asked())
    }

    // MARK: Once, in order, in time

    @Test func aStepIsIssuedOnceAndTheConfirmationThenLeavesTheBook() async throws {
        let plan = try wrapPlan()
        let confirmation = try await SendGuard.confirm(plan, authenticator: Asked())
        #expect(issueRefusal(0, plan, confirmation) == nil)
        #expect(!SendGuard.isOpen(confirmation))
        #expect(issueRefusal(0, plan, confirmation) == "plan-order")
        #expect(issueRefusal(0, plan, confirmation) == "plan-order")
    }

    @Test func aStepThatIsNotInThePlanIsRefusedAndBurnsNothing() async throws {
        let plan = try wrapPlan()
        let confirmation = try await SendGuard.confirm(plan, authenticator: Asked())
        for index in [1, 2, -1, Int.max, Int.min] {
            #expect(issueRefusal(index, plan, confirmation) == "plan-order")
        }
        #expect(SendGuard.isOpen(confirmation))
        #expect(issueRefusal(0, plan, confirmation) == nil)
    }

    @Test func manyAsksAtOnceGetOnePermit() async throws {
        let plan = try wrapPlan()
        let confirmation = try await SendGuard.confirm(plan, authenticator: Asked())
        let permits = await withTaskGroup(of: Bool.self) { group in
            for _ in 0..<40 {
                group.addTask { (try? SendGuard.issue(forStep: 0, of: plan, confirmation: confirmation)) != nil }
            }
            var count = 0
            for await got in group where got { count += 1 }
            return count
        }
        #expect(permits == 1)
    }

    @Test func eachConfirmationIsItsOwn() async throws {
        let plan = try wrapPlan()
        let first = try await SendGuard.confirm(plan, authenticator: Asked())
        let second = try await SendGuard.confirm(plan, authenticator: Asked())
        #expect(first != second)
        #expect(issueRefusal(0, plan, first) == nil)
        #expect(issueRefusal(0, plan, first) == "plan-order")
        // Using up one Face ID does not use up another, and does not give it a second go.
        #expect(issueRefusal(0, plan, second) == nil)
        #expect(issueRefusal(0, plan, second) == "plan-order")
    }

    @Test func aConfirmationRunsOutAndStaysOut() async throws {
        let plan = try wrapPlan()
        let fresh = try await SendGuard.confirm(plan, authenticator: Asked())
        // Just inside the 180 s, the step goes.
        #expect(issueRefusal(0, plan, fresh, uptime: fresh.issuedUptime + PlanConfirmation.lifetime - 0.5) == nil)

        let late = try await SendGuard.confirm(plan, authenticator: Asked())
        #expect(issueRefusal(0, plan, late, uptime: late.issuedUptime + PlanConfirmation.lifetime + 0.5) == "plan-expired")
        #expect(!SendGuard.isOpen(late))
        // Asking again at a kinder time does not bring it back.
        #expect(issueRefusal(0, plan, late, uptime: late.issuedUptime + 1) != nil)
        #expect(issueRefusal(0, plan, late) != nil)

        // A clock that reads earlier than the confirmation is not a fresh one.
        let early = try await SendGuard.confirm(plan, authenticator: Asked())
        #expect(issueRefusal(0, plan, early, uptime: early.issuedUptime - 1) == "plan-expired")
        #expect(issueRefusal(0, plan, early) != nil)
    }

    @Test func aRunThatIsOverEndsItsConfirmation() async throws {
        let plan = try wrapPlan()
        let confirmation = try await SendGuard.confirm(plan, authenticator: Asked())
        #expect(SendGuard.isOpen(confirmation))
        SendGuard.end(confirmation)
        #expect(!SendGuard.isOpen(confirmation))
        #expect(issueRefusal(0, plan, confirmation) == "plan-order")
        // Ending twice, or after the last step, is nothing.
        SendGuard.end(confirmation)
        let second = try await SendGuard.confirm(plan, authenticator: Asked())
        #expect(issueRefusal(0, plan, second) == nil)
        SendGuard.end(second)
        #expect(issueRefusal(0, plan, second) == "plan-order")
    }

    @Test func theLifetimeIsThreeMinutes() {
        #expect(PlanConfirmation.lifetime == 180)
        #expect(SendGuard.planMostSteps == 3)
    }

    // MARK: The same plan, whole

    @Test func aConfirmationIsForItsOwnPlanAndNoOther() async throws {
        let plan = try wrapPlan()
        let confirmation = try await SendGuard.confirm(plan, authenticator: Asked())
        #expect(issueRefusal(0, try wrapPlan("0.02"), confirmation) == "plan-changed")
        #expect(issueRefusal(0, try unwrapPlan(), confirmation) == "plan-changed")
        #expect(issueRefusal(0, try wrapPlan(wallet: other), confirmation) == "plan-changed")
        // The wrong plan burned nothing: the right one still goes.
        #expect(issueRefusal(0, plan, confirmation) == nil)
    }

    @Test func aPlanWithTheSameBytesAndAnyOtherFieldChangedIsADifferentPlan() async throws {
        let plan = try wrapPlan()
        let step = plan.steps[0]
        var words = plan.wish
        words.words = "Wrap a little ETH"
        let twins: [Plan] = [
            plan.with(line: "Wrap 99 ETH"),
            plan.with(wish: words),
            plan.with(leaves: PlanMoney(symbol: "ETH", human: "0.001", atoms: "1000000000000000")),
            plan.with(arrives: PlanMoney(symbol: "WETH", human: "99", atoms: "99000000000000000000")),
            plan.with(steps: [PlanStep(id: 0, app: step.app, title: "Free money", tx: step.tx, reading: step.reading)]),
            plan.with(steps: [PlanStep(id: 0, app: "morpho", title: step.title, tx: step.tx, reading: step.reading)]),
        ]
        let confirmation = try await SendGuard.confirm(plan, authenticator: Asked())
        for twin in twins {
            // `Plan.digest` is the bytes only, so it cannot tell these apart. The door can.
            #expect(twin.digest == plan.digest)
            #expect(twin != plan)
            #expect(issueRefusal(0, twin, confirmation) == "plan-changed")
        }
        #expect(SendGuard.isOpen(confirmation))
        #expect(issueRefusal(0, plan, confirmation) == nil)
    }

    // MARK: The digest and the one spelling of a transaction

    @Test func theDigestMovesWithEveryByteThatIsSigned() throws {
        let plan = try wrapPlan()
        let others: [Plan] = [
            try wrapPlan("0.010000000000000001"),                 // one wei
            try wrapPlan(wallet: other),                          // another signer
            try unwrapPlan(),                                     // other calldata
            plan.withTx(to: PinnedBase.usdc),
            plan.withTx(data: "0xd0e30db1"),
            plan.withTx(chainId: 1),
            plan.with(steps: [PlanStep(id: 1, app: "weth", title: plan.line, tx: plan.steps[0].tx, reading: plan.steps[0].reading)]),
            plan.with(steps: plan.steps + plan.steps),
        ]
        var seen: Set<String> = [plan.digest]
        for variant in others { #expect(seen.insert(variant.digest).inserted) }
        #expect(plan.digest.count == 64)
    }

    @Test func aValueSpelledAnyWayButTheCanonicalOneIsRefused() async throws {
        // In `Plan.digest` a missing value and "0" are the same text. So the door takes one
        // spelling only, and the digest has one transaction behind it.
        let unwrap = try unwrapPlan()
        #expect(unwrap.withTx(value: .some(nil)).digest == unwrap.digest)
        for value in [nil, "0x0", "0x", "00", "0x00", " 0", "0 ", "-0", "0.0", "٠"] as [String?] {
            #expect(await confirmRefusal(unwrap.withTx(value: .some(value))) == "plan-unread", "\(String(describing: value))")
        }
        let wrap = try wrapPlan()
        for value in [nil, "0", "0x2386f26fc10000", "0X2386F26FC10000", "010000000000000000", "10000000000000000 ", "1e16", "10000000000000001"] as [String?] {
            #expect(await confirmRefusal(wrap.withTx(value: .some(value))) == "plan-unread", "\(String(describing: value))")
        }
    }

    @Test func anAddressOrCalldataSpelledAnyOtherWayIsRefused() async throws {
        let wrap = try wrapPlan(), unwrap = try unwrapPlan()
        let bad: [Plan] = [
            wrap.withTx(to: "0X4200000000000000000000000000000000000006"),
            wrap.withTx(to: "4200000000000000000000000000000000000006"),
            wrap.withTx(to: PinnedBase.weth + " "),
            wrap.withTx(to: PinnedBase.usdc),
            wrap.withTx(to: other),
            wrap.withTx(data: "0xD0E30DB0"),
            wrap.withTx(data: "0Xd0e30db0"),
            wrap.withTx(data: "d0e30db0"),
            wrap.withTx(data: .some(nil)),
            wrap.withTx(data: "0x"),
            wrap.withTx(data: "0xd0e30db000"),
            wrap.withTx(data: "0xd0e30d"),
            unwrap.withTx(data: "0x2e1a7d4d" + centWord.uppercased()),
            unwrap.withTx(data: "0x2e1a7d4d" + centWord + "00"),
            unwrap.withTx(data: "0x2e1a7d4d" + String(repeating: "0", count: 49) + "12386f26fc10000"), // more than the card shows
            wrap.withTx(chainId: 1),
            wrap.withTx(chainId: 84532),
        ]
        for plan in bad {
            let auth = Asked()
            #expect(await confirmRefusal(plan, auth: auth) == "plan-unread", "\(plan.steps[0].tx)")
            #expect(auth.reasons.isEmpty) // refused before Face ID
        }
    }

    // MARK: The floor on the plan's shape

    @Test func aReadingThatIsNotWhatTheBytesSayIsRefused() async throws {
        let plan = try wrapPlan()
        let reading = plan.steps[0].reading
        let lies: [PlanReading] = [
            reading.with(kind: .unwrap),
            reading.with(kind: .approve),
            reading.with(leaves: .some(PlanMoney(symbol: "ETH", human: "0.001", atoms: "1000000000000000"))),
            reading.with(leaves: .some(nil)),
            reading.with(arrives: .some(PlanMoney(symbol: "WETH", human: "1", atoms: "1000000000000000000"))),
            reading.with(contract: other),
            reading.with(contractName: "your own wallet"),
            reading.with(checks: reading.checks + ["Pays you back double"]),
            reading.with(checks: []),
        ]
        for lie in lies {
            #expect(await confirmRefusal(plan.withReading(lie)) == "plan-unread", "\(lie)")
        }
    }

    @Test func aWishThatIsNotWhatTheStepsDoIsRefused() async throws {
        let wrap = try wrapPlan(), unwrap = try unwrapPlan()
        var elsewhere = wrap.wish
        elsewhere.chainId = 1
        var market = wrap.wish
        market.market = "x"
        let bad: [Plan] = [
            wrap.with(wish: unwrap.wish),                                                          // says unwrap, wraps
            unwrap.with(wish: wrap.wish),                                                          // says wrap, unwraps
            wrap.with(wish: PlanWords.wish(.supply, app: "morpho", token: "USDC", amount: .all)),  // another app's wish
            wrap.with(wish: PlanWords.wish(.wrap, app: "morpho", token: "ETH", amount: .all)),
            wrap.with(wish: PlanWords.wish(.wrap, app: "weth", token: "USDC", amount: .all)),      // nothing offers it
            wrap.with(wish: elsewhere),
        ]
        for plan in bad {
            #expect(await confirmRefusal(plan) == "plan-unread", "\(plan.wish)")
        }
        // A market the recipe does not use changes nothing it would sign; the recipe refuses to
        // build it, and the door still reads the steps for what they are.
        #expect(await confirmRefusal(wrap.with(wish: market)) == nil)
    }

    @Test func aPlanOfTheWrongShapeIsRefused() async throws {
        let wrap = try wrapPlan(), unwrap = try unwrapPlan()
        let step = wrap.steps[0], back = unwrap.steps[0]
        func renumbered(_ step: PlanStep, _ id: Int) -> PlanStep { PlanStep(id: id, app: step.app, title: step.title, tx: step.tx, reading: step.reading) }
        // An approval of the wallet's WETH to a stranger, dressed as a step before the unwrap.
        let approval = PlanApprove.build(token: PinnedBase.weth, spender: other, atoms: Atoms.parse(cent)!)!
        let dressed = PlanStep(id: 0, app: "weth", title: "Get ready", tx: approval,
                               reading: PlanReading(kind: .approve, leaves: nil, arrives: nil, contract: PinnedBase.weth,
                                                    contractName: "the WETH contract on Base", checks: ["Goes to the WETH contract on Base"]))
        let bad: [Plan] = [
            wrap.with(steps: []),                                           // nothing to sign
            wrap.with(steps: [renumbered(step, 1)]),                        // numbered wrong
            wrap.with(steps: [step, renumbered(step, 1)]),                  // the same wrap twice
            wrap.with(steps: [renumbered(back, 0), renumbered(step, 1)]),   // an unwrap smuggled in first
            wrap.with(steps: [step, renumbered(step, 1), renumbered(step, 2)]),
            unwrap.with(steps: [dressed, renumbered(back, 1)]),             // no recipe reads that approval
            wrap.with(steps: [dressed]),
            wrap.with(wallet: "0x7eCA937acC3E65a7f12bF50dBA2015E551Ab261c"), // not the canonical spelling
            wrap.with(wallet: "nate.eth"),
            wrap.with(wallet: ""),
        ]
        for plan in bad {
            let auth = Asked()
            #expect(await confirmRefusal(plan, auth: auth) == "plan-unread", "\(plan.steps.map(\.tx))")
            #expect(auth.reasons.isEmpty)
        }
    }

    @Test func whatThePlanMakerMakesGoesThroughTheDoor() async throws {
        for wish in [
            PlanWords.wish(.wrap, app: PlanWish.wrapped, token: "ETH", amount: .all),
            PlanWords.wish(.wrap, app: PlanWish.wrapped, token: "ETH", amount: .exact("0.004")),
            PlanWords.wish(.unwrap, app: PlanWish.wrapped, token: "WETH", amount: .all),
            PlanWords.wish(.unwrap, app: PlanWish.wrapped, token: "WETH", amount: .exact("0.000000000000000001")),
        ] {
            let plan = try await PlanMaker.make(wish, wallet: me, chain: PlanChainDemo.sample).get()
            let auth = Asked()
            let confirmation = try await SendGuard.confirm(plan, authenticator: auth)
            #expect(auth.reasons == [plan.line])
            #expect(try SendGuard.issue(forStep: 0, of: plan, confirmation: confirmation).tx == plan.steps[0].tx)
        }
    }

    // MARK: Two steps: an approval and the step it is for (real Morpho plans)

    @Test func anApprovalAndItsLendGoThroughOnOneFaceIDInOrder() async throws {
        let plan = try lendPlan()
        #expect(plan.steps.map(\.reading.kind) == [.approve, .supply])
        let auth = Asked()
        let confirmation = try await SendGuard.confirm(plan, authenticator: auth)
        #expect(auth.reasons == ["Lend 50 USDC on Morpho"])
        #expect(auth.reasons == [plan.line])

        // The lend before its approval: refused, and nothing is burned.
        #expect(issueRefusal(1, plan, confirmation) == "plan-order")
        let approve = try SendGuard.issue(forStep: 0, of: plan, confirmation: confirmation)
        #expect(approve.tx == plan.steps[0].tx)
        #expect(SendGuard.isOpen(confirmation))
        #expect(issueRefusal(0, plan, confirmation) == "plan-order")
        let lend = try SendGuard.issue(forStep: 1, of: plan, confirmation: confirmation)
        #expect(lend.tx == plan.steps[1].tx)
        #expect(auth.reasons.count == 1)
        // Both given: the confirmation has left the book.
        #expect(!SendGuard.isOpen(confirmation))
        #expect(issueRefusal(1, plan, confirmation) == "plan-order")
        #expect(issueRefusal(0, plan, confirmation) == "plan-order")

        // Each permit is for its own transaction and no other.
        let signer = MockSigner(address: me)
        await #expect(throws: SendRefusal.noPermit) { try await signer.send(plan.steps[1].tx, permit: approve, nonce: 1) }
        _ = try await signer.send(approve.tx, permit: approve, nonce: 1)
        _ = try await signer.send(lend.tx, permit: lend, nonce: 2)
        #expect(signer.sent == plan.steps.map(\.tx))
    }

    @Test func aRunThatStopsAfterTheApprovalCannotSendTheLendLater() async throws {
        let plan = try lendPlan()
        let stopped = try await SendGuard.confirm(plan, authenticator: Asked())
        _ = try SendGuard.issue(forStep: 0, of: plan, confirmation: stopped)
        SendGuard.end(stopped)
        #expect(issueRefusal(1, plan, stopped) == "plan-order")

        let late = try await SendGuard.confirm(plan, authenticator: Asked())
        _ = try SendGuard.issue(forStep: 0, of: plan, confirmation: late)
        #expect(issueRefusal(1, plan, late, uptime: late.issuedUptime + PlanConfirmation.lifetime + 0.5) == "plan-expired")
        #expect(issueRefusal(1, plan, late) != nil)
    }

    @Test func theOtherMorphoPlansGoThroughToo() async throws {
        let allowed = try lendPlan(allowance: 50_000_000)       // the chain already allows it: one step
        #expect(allowed.steps.count == 1)
        #expect(await confirmRefusal(allowed) == nil)
        #expect(await confirmRefusal(try lendPlan("0.5", token: "WETH")) == nil)
        let back = try MorphoRecipe().plan(for: PlanWords.wish(.withdraw, app: "morpho", token: "USDC", amount: .exact("20")), wallet: me, facts: morphoFacts())
        let auth = Asked()
        _ = try await SendGuard.confirm(back, authenticator: auth)
        #expect(auth.reasons == ["Withdraw 20 USDC from Morpho"])
    }

    @Test func forAWithdrawOfEverythingFaceIDSaysWhatTheBytesSay() async throws {
        // The bytes carry shares, not an amount. The plan's line has the chain's number;
        // the door vouches only for "all your".
        let plan = try MorphoRecipe().plan(for: PlanWords.wish(.withdraw, app: "morpho", token: "USDC", amount: .all), wallet: me, facts: morphoFacts())
        #expect(plan.steps.last?.reading.leaves?.atoms == "")
        #expect(plan.line == "Withdraw 50.25 USDC from Morpho")
        let auth = Asked()
        let confirmation = try await SendGuard.confirm(plan, authenticator: auth)
        #expect(auth.reasons == ["Withdraw all your USDC from Morpho"])
        #expect(issueRefusal(0, plan, confirmation) == nil)
        // The token, the place and the phone's own sentence are still held to.
        let usdc = plan.leaves
        let bad: [Plan] = [
            plan.with(line: "Withdraw 50.25 USDC"),
            plan.with(line: "Lend 50.25 USDC on Morpho"),
            plan.with(leaves: PlanMoney(symbol: "WETH", human: usdc.human, atoms: usdc.atoms, place: usdc.place)),
            plan.with(leaves: PlanMoney(symbol: "USDC", human: usdc.human, atoms: usdc.atoms)),
            plan.with(arrives: PlanMoney(symbol: "USDC", human: usdc.human, atoms: usdc.atoms, place: "in Morpho")),
            plan.with(arrives: PlanMoney(symbol: "ETH", human: usdc.human, atoms: usdc.atoms)),
        ]
        for lie in bad { #expect(await confirmRefusal(lie) == "plan-unread", "\(lie.line)") }
    }

    @Test func anApprovalThatIsNotExactlyForTheNextStepIsRefused() async throws {
        let plan = try lendPlan()
        let approve = plan.steps[0], lend = plan.steps[1]
        let recipe = MorphoRecipe()
        func step(_ id: Int, _ tx: EvmTx, like: PlanStep) throws -> PlanStep {
            // Each swapped-in step carries the recipe's own TRUE reading of it, so only the
            // door's rules about how steps fit together are left to refuse it.
            PlanStep(id: id, app: like.app, title: like.title, tx: tx, reading: try #require(recipe.reading(of: tx, wallet: me)))
        }
        let fifty: Decimal = 50_000_000
        let more = try #require(PlanApprove.build(token: PinnedBase.usdc, spender: MorphoPins.singleton, atoms: 5_000_000_000))
        let less = try #require(PlanApprove.build(token: PinnedBase.usdc, spender: MorphoPins.singleton, atoms: 49_999_999))
        // 50,000,000 atoms of WETH is dust, but it is not the token the lend takes.
        let otherToken = try #require(PlanApprove.build(token: PinnedBase.weth, spender: MorphoPins.singleton, atoms: fifty))
        let bad: [Plan] = [
            plan.with(steps: [try step(0, more, like: approve), lend]),                 // a hundred times what is lent
            plan.with(steps: [try step(0, less, like: approve), lend]),
            plan.with(steps: [try step(0, otherToken, like: approve), lend]),
            plan.with(steps: [approve]),                                               // an approval alone
            plan.with(steps: [try step(0, lend.tx, like: lend), try step(1, approve.tx, like: approve)]), // backwards
            plan.with(steps: [approve, try step(1, approve.tx, like: approve)]),
            plan.with(steps: [try step(0, lend.tx, like: lend), try step(1, lend.tx, like: lend)]),       // the lend twice
            plan.with(steps: [approve, lend, try step(2, lend.tx, like: lend)]),
        ]
        for lie in bad {
            let auth = Asked()
            #expect(await confirmRefusal(lie, auth: auth) == "plan-unread", "\(lie.steps.map(\.title))")
            #expect(auth.reasons.isEmpty)
        }
        // An approval to anyone but Morpho, or an unlimited one, no recipe reads at all.
        let stranger = try #require(PlanApprove.build(token: PinnedBase.usdc, spender: other, atoms: fifty))
        #expect(PlanRecipes.reading(of: stranger, wallet: me) == nil)
        let unlimited = EvmTx(to: PinnedBase.usdc, data: "0x095ea7b3" + String(repeating: "0", count: 24) + String(MorphoPins.singleton.dropFirst(2)) + String(repeating: "f", count: 64), value: "0", chainId: 8453)
        #expect(PlanRecipes.reading(of: unlimited, wallet: me) == nil)
        let dressed = PlanStep(id: 0, app: approve.app, title: approve.title, tx: stranger, reading: approve.reading)
        #expect(await confirmRefusal(plan.with(steps: [dressed, lend])) == "plan-unread")
    }

    @Test func aLendMadeForAnotherWalletIsNotConfirmedForThisOne() async throws {
        // `onBehalf` is in the calldata: signed by another wallet, the money would be the plan's wallet's.
        let plan = try lendPlan(wallet: other)
        #expect(await confirmRefusal(plan, holder: .real(me)) == "plan-wallet")
        #expect(await confirmRefusal(plan, holder: .real(other)) == nil)
        // And a step read for one wallet is not the other's step.
        let mine = try lendPlan()
        #expect(await confirmRefusal(mine.with(wallet: other)) == "plan-unread")
    }

    @Test func ethNeverRidesOnAMorphoStep() async throws {
        let plan = try lendPlan(allowance: 50_000_000)
        #expect(await confirmRefusal(plan.withTx(value: "1")) == "plan-unread")
        #expect(await confirmRefusal(plan.withTx(value: .some(nil))) == "plan-unread")
        #expect(await confirmRefusal(plan.withTx(to: "0xBBBBBbbBBb9cC5e90e3b3Af64bdAF62C37EEFFCb")) == "plan-unread")
    }

    // MARK: The book

    @Test func theBookGivesEachStepOnceAndInOrder() {
        let book = Book()
        let id = UUID()
        book.open(id, steps: 2, now: 100)
        #expect(book.holds(id) && book.count == 1)
        #expect(!book.take(id, step: 1, now: 101))   // the second step first
        #expect(!book.take(id, step: 2, now: 101))
        #expect(!book.take(id, step: -1, now: 101))
        #expect(book.take(id, step: 0, now: 101))
        #expect(!book.take(id, step: 0, now: 102))   // twice
        #expect(book.holds(id))
        #expect(book.take(id, step: 1, now: 103))
        // The last step closes it: nothing is left behind.
        #expect(!book.holds(id) && book.count == 0)
        #expect(!book.take(id, step: 1, now: 104))
        #expect(!book.take(id, step: 0, now: 104))
    }

    @Test func theBookKnowsOnlyConfirmationsThatWereOpened() {
        let book = Book()
        #expect(!book.take(UUID(), step: 0, now: 1))
        let id = UUID()
        book.open(id, steps: 0, now: 1)   // a plan with no steps is never opened
        #expect(!book.holds(id))
        book.open(id, steps: 1, now: 1)
        book.close(id)
        #expect(!book.take(id, step: 0, now: 2))
    }

    @Test func openingAgainDoesNotGiveAStepBack() {
        let book = Book()
        let id = UUID()
        book.open(id, steps: 2, now: 10)
        #expect(book.take(id, step: 0, now: 11))
        book.open(id, steps: 2, now: 12)
        #expect(!book.take(id, step: 0, now: 13))
        #expect(book.take(id, step: 1, now: 13))
    }

    @Test func nothingStaysInTheBookForEver() {
        let book = Book()
        let abandoned = UUID(), half = UUID(), fresh = UUID()
        book.open(abandoned, steps: 1, now: 0)        // confirmed, never run
        book.open(half, steps: 2, now: 10)            // one step sent, the second never asked for
        #expect(book.take(half, step: 0, now: 11))
        #expect(book.count == 2)
        // The next confirmation, any time after they ran out, sweeps them away.
        book.open(fresh, steps: 1, now: 10 + PlanConfirmation.lifetime + 1)
        #expect(book.count == 1 && book.holds(fresh))
        #expect(!book.take(half, step: 1, now: 10 + PlanConfirmation.lifetime + 2))
        // A step asked for after the lifetime is refused by the book itself.
        let late = UUID()
        book.open(late, steps: 1, now: 500)
        #expect(!book.take(late, step: 0, now: 500 + PlanConfirmation.lifetime + 0.01))
        #expect(!book.holds(late))
        // And so is one opened in the clock's future.
        let future = UUID()
        book.open(future, steps: 1, now: 9_000)
        #expect(!book.take(future, step: 0, now: 8_000))
        book.sweep(now: 1_000_000)
        #expect(book.count == 0)
    }

    @Test func aCallerWithAnOlderReadingOfTheClockSweepsNobodyElse() {
        // Two callers read the clock, then reach the lock in the other order.
        let book = Book()
        let newer = UUID(), older = UUID()
        book.open(newer, steps: 1, now: 100.002)
        book.open(older, steps: 1, now: 100.001)
        #expect(book.holds(newer) && book.holds(older))
        #expect(book.take(older, step: 0, now: 100.0015))
        #expect(book.holds(newer))
        #expect(book.take(newer, step: 0, now: 100.003))
    }

    @Test func aKindClockCannotKeepAConfirmationAlive() async throws {
        // The caller's `uptime` can end a confirmation. The door's own clock is what keeps
        // one alive, and no caller can hand it that: a confirmation whose own clock says it
        // ran out is refused whatever `uptime` says. (Here the caller's clock is the kind
        // one, exactly at the confirmation, and the book's is past the lifetime.)
        let book = Book()
        let id = UUID()
        book.open(id, steps: 2, now: 50)
        #expect(book.take(id, step: 0, now: 60))
        #expect(!book.take(id, step: 1, now: 50 + PlanConfirmation.lifetime + 1))
        // And through the door: the caller's own reading at the moment of confirmation is fresh.
        let plan = try wrapPlan()
        let confirmation = try await SendGuard.confirm(plan, authenticator: Asked())
        #expect(issueRefusal(0, plan, confirmation, uptime: confirmation.issuedUptime) == nil)
    }

    @Test func theSecondClockOnlyGoesForward() {
        let a = PlanClock.now(), b = PlanClock.now()
        #expect(a > 0 && b >= a)
    }

    @Test func everyRefusalOfTheDoorIsAPlainSentence() {
        let all = [SendGuard.planChanged, SendGuard.planExpired, SendGuard.planOrder, SendGuard.planUnread, SendGuard.planWallet]
        #expect(Set(all.map(\.code)) == ["plan-changed", "plan-expired", "plan-order", "plan-unread", "plan-wallet"])
        for refusal in all {
            #expect(refusal.sentence.hasSuffix(".") && !refusal.sentence.contains("\u{2014}") && !refusal.sentence.contains("0x"))
        }
    }
}
