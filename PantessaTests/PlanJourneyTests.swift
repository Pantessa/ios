import Foundation
import Testing
@testable import Pantessa

// Squad ios-plan (2026-12-15), lane qa: the whole journey of a plan, across the lanes.
//
// Real: the recipes (`WrapRecipe`, `MorphoRecipe`), the reader (`PlanReader`), the wire
// (`PlanWire`), the maker (`PlanMaker`), the door (`SendGuard.confirm`, `SendGuard.issue`,
// `SendGuard.end`, through `SendGuardDoor`) and the runner (`PlanRunner`).
// Fake: the chain (answers from this file), the signer (applies the real `SendFloor`, sends
// nothing), Face ID (counts how often it was asked), the transaction numbers and receipts.
// No network, no `UserDefaults.standard`, nothing signed.

private let journeyWallet = "0x5eed00000000000000000000000000000000c0de"

private func dec(_ digits: String) -> Decimal { Decimal(string: digits, locale: Locale(identifier: "en_US_POSIX"))! }

private func words(_ numbers: [String]) -> String {
    "0x" + numbers.map { PlanABI.word(uint: dec($0))! }.joined()
}

/// A chain for one wallet with something of everything: ETH, USDC, WETH, and a position in
/// both pinned Morpho markets. `market(id)` answers are the ones lane lend recorded on Base.
private struct JourneyChain: PlanChainReading {
    struct Unexpected: Error {}

    var eth: Decimal = 1_000_000_000_000_000_000                  // 1 ETH
    var balances: [String: Decimal] = [
        PinnedBase.usdc: 120_000_000,                             // 120 USDC
        PinnedBase.weth: 500_000_000_000_000_000,                 // 0.5 WETH
    ]
    /// Supply shares in each pinned market.
    var shares: [String: String] = [
        MorphoPins.usdc.id: "44929242921950",                     // 50.25 USDC
        MorphoPins.weth.id: "1000000000000000000000000",          // about 1.05 WETH
    ]
    let totals: [String: [String]] = [
        MorphoPins.usdc.id: ["1083257298670726", "968555827242816631433", "980564753423238", "864470795882747604776", "1797361760", "0"],
        MorphoPins.weth.id: ["3924071952986812548762", "3723780003494726678398912161", "3507766279775338646181", "3305673067933169035639520049", "1797361738", "0"],
    ]

    func ethBalance(_ owner: String) async throws -> Decimal {
        guard owner == journeyWallet else { throw Unexpected() }
        return eth
    }

    func balance(token: String, owner: String) async throws -> Decimal {
        guard owner == journeyWallet, let balance = balances[token.lowercased()] else { throw Unexpected() }
        return balance
    }

    func allowance(token: String, owner: String, spender: String) async throws -> Decimal {
        guard owner == journeyWallet, spender == MorphoPins.singleton else { throw Unexpected() }
        return 0
    }

    func call(to: String, data: String) async throws -> String {
        guard to == MorphoPins.singleton else { throw Unexpected() }
        let owner = String(repeating: "0", count: 24) + journeyWallet.dropFirst(2)
        for market in [MorphoPins.usdc, MorphoPins.weth] {
            let id = String(market.id.dropFirst(2))
            if data == "0x93c52062" + id + owner { return words([shares[market.id] ?? "0", "0", "0"]) }
            if data == "0x5c60e39a" + id, let totals = totals[market.id] { return words(totals) }
        }
        throw Unexpected()
    }
}

/// Face ID, asked nobody. Counts the asks and keeps what the sheet would say.
private struct JourneyFaceID: DeviceAuthenticator {
    final class Box: @unchecked Sendable { var reasons: [String] = [] }
    let box = Box()
    func authenticate(reason: String) async throws { box.reasons.append(reason) }
}

private struct JourneyNonces: NonceSource {
    final class Box: @unchecked Sendable { var next = 41 }
    let box = Box()
    func counts(_ address: String) async throws -> NonceCounts {
        NonceCounts(mined: box.next, pending: box.next)
    }
}

/// Every receipt included and successful, for the hash asked about. Each one moves the
/// fake nonce on, as the chain would.
private struct JourneyReceipts: ReceiptSource {
    let nonces: JourneyNonces
    func receipt(for hash: String, timeout: Duration) async throws -> EvmReceipt {
        nonces.box.next += 1
        return EvmReceipt(transactionHash: hash, succeeded: true, blockNumber: 1)
    }
}

/// A wallet that signs nothing: the real floor (`SendFloor.check`, which takes the permit
/// and refuses any other transaction) and then a made-up hash. Keeps every permit it was handed.
private final class JourneySigner: WalletSigner, @unchecked Sendable {
    var address: String? = journeyWallet
    private(set) var sent: [EvmTx] = []
    private(set) var permits: [SendPermit] = []
    func signMessage(_ text: String) async throws -> String { "0x" }
    func send(_ tx: EvmTx, permit: SendPermit?, nonce: Int?) async throws -> String {
        try SendFloor.check(tx, permit: permit)
        if let permit { permits.append(permit) }
        sent.append(tx)
        return "0x" + String(repeating: "0", count: 62) + String(format: "%02x", sent.count)
    }
}

@MainActor
private final class JourneyPresence: PlanPresence {
    var away = false
    func start() {}
    func stop() {}
}

/// The real door, told whose wallet the phone holds (the door's own overload for tests).
private struct JourneyDoor: PlanDoor {
    private let real = SendGuardDoor()
    func confirm(_ plan: Plan, authenticator: DeviceAuthenticator) async throws -> PlanPass {
        PlanPass(confirmation: try await SendGuard.confirm(plan, authenticator: authenticator,
                                                           holder: { .real(journeyWallet) }))
    }
    func permit(forStep index: Int, of plan: Plan, pass: PlanPass, uptime: TimeInterval) throws -> PlanStepPermit {
        try real.permit(forStep: index, of: plan, pass: pass, uptime: uptime)
    }
    func end(_ pass: PlanPass) { real.end(pass) }
}

/// Every wish the phone's own recipes offer, in both amount shapes.
private func everyWish() -> [PlanWish] {
    var wishes: [PlanWish] = []
    // A name is not a token and an amount (`PlanNameTests` has its own run to the door).
    for offer in PlanRecipes.offers where offer.verb != .register {
        for token in offer.tokens {
            let exact = token == "USDC" ? "1" : "0.01"
            for amount in [PlanWish.Amount.exact(exact), .all] {
                wishes.append(PlanWords.wish(offer.verb, app: offer.app, token: token, amount: amount))
            }
        }
    }
    return wishes
}

/// The route's JSON object for the recipe's own transactions, as the site would send them.
private func answer(for plan: Plan) -> [String: Any] {
    func tx(_ tx: EvmTx) -> [String: Any] {
        var object: [String: Any] = ["to": tx.to, "chainId": tx.chainId]
        if let data = tx.data { object["data"] = data }
        if let value = tx.value, value != "0" { object["value"] = value }
        return object
    }
    if plan.steps.count == 1 { return ["txRequest": tx(plan.steps[0].tx)] }
    return ["txChain": ["steps": plan.steps.map { ["tx": tx($0.tx)] }]]
}

private struct Journey {
    let plan: Plan
    let faceID: JourneyFaceID
    let signer: JourneySigner
    let kept: [PlanReceipt]
    let phase: PlanPhase
}

@MainActor
private func run(_ plan: Plan) async -> Journey {
    let faceID = JourneyFaceID()
    let signer = JourneySigner()
    let nonces = JourneyNonces()
    var kept: [PlanReceipt] = []
    let runner = PlanRunner(plan: plan, signer: signer, authenticator: faceID, nonces: nonces,
                            receipts: JourneyReceipts(nonces: nonces), hold: MemorySendHoldStore(),
                            presence: JourneyPresence(), record: { kept.append($0) }, door: JourneyDoor())
    await runner.sign()
    return Journey(plan: plan, faceID: faceID, signer: signer, kept: kept, phase: runner.phase)
}

private func make(_ wish: PlanWish) async -> Plan? {
    switch await PlanMaker.make(wish, wallet: journeyWallet, chain: JourneyChain()) {
    case .success(let plan): return plan
    case .failure(let refusal):
        Issue.record("\(wish.words): refused \(refusal.code): \(refusal.sentence)")
        return nil
    }
}

private func expectDone(_ journey: Journey, _ label: String) {
    let plan = journey.plan
    guard case .done(let receipt) = journey.phase else {
        Issue.record("\(label): ended \(journey.phase), not done")
        return
    }
    #expect(journey.faceID.box.reasons.count == 1, "\(label): Face ID asked \(journey.faceID.box.reasons.count) times")
    #expect(journey.signer.sent == plan.steps.map(\.tx), "\(label): sent other bytes than the plan's")
    #expect(journey.signer.permits.map(\.tx) == plan.steps.map(\.tx), "\(label): a permit carried other bytes")
    #expect(Set(journey.signer.permits.map(\.id)).count == plan.steps.count, "\(label): a permit was used twice")
    #expect(receipt.hashes.count == plan.steps.count)
    #expect(receipt.line == plan.line)
    #expect(receipt.words == plan.wish.words)
    #expect(journey.kept == [receipt])
}

@MainActor @Suite struct PlanJourneyTests {
    @Test func theRecipesOfferWhatThisRunPromised() {
        let offers = Set(PlanRecipes.offers.flatMap { offer in offer.tokens.map { "\(offer.verb) \(offer.app) \($0)" } })
        #expect(offers.contains("supply morpho USDC"))
        #expect(offers.contains("withdraw morpho USDC"))
        #expect(offers.contains("supply morpho WETH"))
        #expect(offers.contains("withdraw morpho WETH"))
        #expect(offers.contains("wrap \(PlanWish.wrapped) ETH"))
        #expect(offers.contains("unwrap \(PlanWish.wrapped) WETH"))
        #expect(everyWish().count == 2 * PlanRecipes.offers.filter { $0.verb != .register }.reduce(0) { $0 + $1.tokens.count })
    }

    /// (a) Every sentence the phone writes reads back as the same wish, becomes a plan,
    /// is confirmed once and runs to done, each permit carrying exactly the plan's bytes.
    @Test func everySentenceThePhoneWritesIsReadMadeConfirmedOnceAndRunToDone() async {
        var journeys = 0
        for wish in everyWish() {
            let sentence = PlanWords.sentence(wish.verb, app: wish.app, token: wish.token, amount: wish.amount)
            let read = PlanReader.read(sentence)
            #expect(read == wish, "\(sentence) read as \(String(describing: read))")
            #expect(PlanReader.read(sentence.lowercased()) != nil, "\(sentence) in small letters")
            guard let read, let plan = await make(read) else { continue }
            #expect(plan.wish == wish)
            #expect(plan.wallet == journeyWallet)
            #expect(SendGuard.sentence(for: plan) != nil, "\(sentence): the door would refuse the plan")
            expectDone(await run(plan), sentence)
            journeys += 1
        }
        #expect(journeys == everyWish().count)
        #expect(journeys == 12)
    }

    /// A lend from nothing allowed is two steps (an exact approval, then the lend) and still
    /// one Face ID.
    @Test func aLendIsTwoStepsAndOneFaceID() async throws {
        let plan = try #require(await make(PlanWords.wish(.supply, app: MorphoPins.app, token: "USDC", amount: .exact("1"))))
        #expect(plan.steps.map(\.reading.kind) == [.approve, .supply])
        let journey = await run(plan)
        expectDone(journey, plan.line)
        #expect(journey.faceID.box.reasons == [plan.line])
    }

    /// (b) The same through the wire: the site's answer, built from the recipe's own bytes,
    /// is read into the same wish, which the phone then builds again itself.
    @Test func everyRecipesOwnBytesFromTheSiteBecomeTheSameWishAndRunToDone() async {
        var journeys = 0
        defer { #expect(journeys == everyWish().count) }
        for wish in everyWish() {
            let sentence = wish.words
            guard let first = await make(wish) else { continue }
            let object = answer(for: first)
            let wired = PlanWire.wish(in: object, wallet: journeyWallet, words: sentence)
            #expect(wired == wish, "\(sentence) came off the wire as \(String(describing: wired))")
            guard let wired, let plan = await make(wired) else { continue }
            #expect(plan.steps.map(\.tx) == first.steps.map(\.tx), "\(sentence): the phone built other bytes the second time")
            expectDone(await run(plan), "wire: \(sentence)")

            // The site's answer through JSON text, as it arrives.
            let data = try? JSONSerialization.data(withJSONObject: object)
            let parsed = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            #expect(parsed.flatMap { PlanWire.wish(in: $0, wallet: journeyWallet, words: sentence) } == wish)

            // A Morpho step names its wallet in its bytes: read for another wallet's turn it
            // is no wish. (A wrap's bytes name no wallet; the phone builds its own for the
            // wallet it holds.) No typed words in the conversation is no wish either.
            let stranger = PlanWire.wish(in: object, wallet: "0x00000000000000000000000000000000000a11ce", words: sentence)
            if wish.app == MorphoPins.app { #expect(stranger == nil, "\(sentence): read for another wallet") }
            #expect(PlanWire.wish(in: object, wallet: journeyWallet, words: "  ") == nil)
            journeys += 1
        }
    }

    /// (c) A plan changed by one byte after Face ID is refused at the door, and nothing is
    /// sent for it.
    @Test func aPlanChangedByOneByteAfterConfirmationIsRefused() async throws {
        for wish in [PlanWords.wish(.supply, app: MorphoPins.app, token: "USDC", amount: .exact("1")),
                     PlanWords.wish(.wrap, app: PlanWish.wrapped, token: "ETH", amount: .exact("0.01")),
                     PlanWords.wish(.withdraw, app: MorphoPins.app, token: "USDC", amount: .all)] {
            let plan = try #require(await make(wish))
            let confirmation = try await SendGuard.confirm(plan, authenticator: JourneyFaceID(), holder: { .real(journeyWallet) })
            defer { SendGuard.end(confirmation) }

            let last = plan.steps.count - 1
            let step = plan.steps[last]
            let data = try #require(step.tx.data)
            let flipped = String(data.dropLast()) + (data.hasSuffix("0") ? "1" : "0")
            #expect(flipped.count == data.count && flipped != data)
            var steps = plan.steps
            steps[last] = PlanStep(id: step.id, app: step.app, title: step.title,
                                   tx: EvmTx(to: step.tx.to, data: flipped, value: step.tx.value, chainId: step.tx.chainId),
                                   reading: step.reading)
            let changed = Plan(wish: plan.wish, wallet: plan.wallet, steps: steps, line: plan.line,
                               leaves: plan.leaves, arrives: plan.arrives)
            #expect(changed.digest != plan.digest)

            // Asked for the changed plan's steps, in order, the door refuses the first one.
            #expect(throws: PlanGuardError.refused(SendGuard.planChanged)) {
                try SendGuard.issue(forStep: 0, of: changed, confirmation: confirmation)
            }
            // The plan that was confirmed still goes, step by step, each permit its own bytes.
            for index in plan.steps.indices {
                let permit = try SendGuard.issue(forStep: index, of: plan, confirmation: confirmation)
                #expect(permit.tx == plan.steps[index].tx)
            }
        }
    }

    /// (c) The same inside a run: the runner holds the plan it was made with, so a plan
    /// changed after Face ID cannot be the one it sends.
    @Test func aRunSendsOnlyTheBytesThatWereConfirmed() async throws {
        let plan = try #require(await make(PlanWords.wish(.supply, app: MorphoPins.app, token: "WETH", amount: .exact("0.01"))))
        let journey = await run(plan)
        expectDone(journey, plan.line)
        #expect(journey.signer.permits.allSatisfy { permit in plan.steps.contains { $0.tx == permit.tx } })
    }

    /// (d) Words from outside the app (a link, the Home Screen action, an intent) are typed,
    /// never run, and never become a wish, for every sentence the phone can write.
    @Test func wordsFromOutsideNeverBecomeAWish() {
        for wish in everyWish() {
            let sentence = wish.words
            let router = AppRouter()
            router.openAsk(sentence, fromOutside: true, submit: true)
            #expect(router.ask?.text == sentence)
            #expect(router.ask?.fromOutside == true)
            #expect(router.ask?.submit == false, "\(sentence): words from outside would run")
            #expect(router.plan == nil)

            let forced = AskRequest(text: sentence, fromOutside: true, submit: true)
            #expect(!AskSubmit.runs(forced))
            let prompt = AskButton.Prompt(answering: forced, on: nil)
            #expect(!prompt.runAtOnce)
            #expect(AskPlan.atOnce(prompt.text, runs: prompt.runAtOnce, standing: .readyToSign(address: journeyWallet),
                                   offers: PlanRecipes.offers) == nil)

            let query = sentence.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
            if let url = URL(string: "pantessa://ask?q=\(query)"), let link = AskLink(url: url) {
                let linked = AppRouter()
                linked.open(link)
                #expect(linked.ask?.text == sentence)
                #expect(linked.ask?.fromOutside == true)
                #expect(linked.ask?.submit == false)
                #expect(linked.plan == nil)
            } else {
                Issue.record("\(sentence): the ask link did not parse")
            }
        }
    }

    /// (d) The site's own words never become a wish's words: a choice the person pressed
    /// carries the site's sentence, and the card says the phone's own.
    @Test func theSitesWordsAreNeverTheWishsWords() async throws {
        let wish = PlanWords.wish(.supply, app: MorphoPins.app, token: "USDC", amount: .exact("1"))
        let plan = try #require(await make(wish))
        let object = answer(for: plan)
        let site = "Yes, lend 1 USDC on Morpho for me please"
        let pressed = PlanWire.wish(in: object, wallet: journeyWallet, words: "put my dollars to work", pressed: site)
        #expect(pressed?.words == "Lend 1 USDC on Morpho")
        #expect(pressed?.words != site)

        // Typed words that read as another wish get no wish at all.
        #expect(PlanWire.wish(in: object, wallet: journeyWallet, words: "lend 5000 usdc on morpho") == nil)
        #expect(PlanWire.wish(in: object, wallet: journeyWallet, words: "withdraw 1 usdc from morpho") == nil)
    }
}
