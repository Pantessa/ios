import Foundation
import SwiftUI
import Testing
@testable import Pantessa

/// Squad ios-plan, lane card: the pure parts of the plan's card. What each phase shows in
/// tiles and in words, the check count, the receipt's rows, the gesture's numbers, and what
/// the card's model does with a refusal or a plan. Plans are made by hand: no recipe, no
/// runner, no network.
@Suite struct PlanCardTests {

    // MARK: Plans made by hand

    static let wallet = "0x7eca937acc3e65a7f12bf50dba2015e551ab261c"
    static let usdc = "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913"
    static let market = "0xbbbbbbbbbb9cc5e90e3b3af64bdaf62c37eeffcb"
    static let weth = "0x4200000000000000000000000000000000000006"
    static let hashA = "0x3f1c9a52b7d04e86a1c5f0b29d7e4a6813c2b95f7a0d6e41c8b3f27a5d90e1c4"
    static let hashB = "0x8a27d5e0c94b1f63a7e2d08c5b4f9a1637d0c2e8b5a41f97c3e6d2a0b8f45d19"

    static let lendWish = PlanWish(verb: .supply, app: "morpho", token: "USDC", amount: .exact("50"), words: "lend 50 usdc on morpho")
    static let wrapWish = PlanWish(verb: .wrap, app: PlanWish.wrapped, token: "ETH", amount: .exact("0.01"), words: "Wrap 0.01 ETH")

    static var lend: Plan {
        let leaves = PlanMoney(symbol: "USDC", human: "50", atoms: "50000000")
        let arrives = PlanMoney(symbol: "USDC", human: "50", atoms: "50000000", place: "in Morpho")
        let approve = PlanStep(id: 0, app: "morpho", title: "Let Morpho take 50 USDC",
                               tx: EvmTx(to: usdc, data: "0x095ea7b3", value: "0", chainId: 8453),
                               reading: PlanReading(kind: .approve, leaves: nil, arrives: nil, contract: usdc, contractName: "USDC on Base",
                                                    checks: ["The approval is for exactly 50 USDC", "Only Morpho on Base may take it", "Nothing moves in this step"]))
        let supply = PlanStep(id: 1, app: "morpho", title: "Lend 50 USDC",
                              tx: EvmTx(to: market, data: "0xa99aad89", value: "0", chainId: 8453),
                              reading: PlanReading(kind: .supply, leaves: leaves, arrives: arrives, contract: market, contractName: "Morpho on Base",
                                                   checks: ["Goes to Morpho on Base", "Lends exactly 50 USDC", "Only your wallet can take it back", "The market is one this iPhone pins"]))
        return Plan(wish: lendWish, wallet: wallet, steps: [approve, supply], line: "Lend 50 USDC on Morpho", leaves: leaves, arrives: arrives)
    }

    static var wrap: Plan {
        let leaves = PlanMoney(symbol: "ETH", human: "0.01", atoms: "10000000000000000")
        let arrives = PlanMoney(symbol: "WETH", human: "0.01", atoms: "10000000000000000")
        let step = PlanStep(id: 0, app: PlanWish.wrapped, title: "Wrap 0.01 ETH",
                            tx: EvmTx(to: weth, data: "0xd0e30db0", value: "10000000000000000", chainId: 8453),
                            reading: PlanReading(kind: .wrap, leaves: leaves, arrives: arrives, contract: weth, contractName: "The WETH contract on Base",
                                                 checks: ["Goes to the WETH contract on Base"]))
        return Plan(wish: wrapWish, wallet: wallet, steps: [step], line: "Wrap 0.01 ETH", leaves: leaves, arrives: arrives)
    }

    static func receipt(_ plan: Plan, hashes: [String]) -> PlanReceipt {
        PlanReceipt(words: plan.wish.words, line: plan.line, app: plan.wish.app, wallet: plan.wallet, hashes: hashes,
                    date: Date(timeIntervalSince1970: 1_797_364_320))
    }

    // MARK: The mosaic: one tile per step, drawn from the phase and nothing else

    @Test func atRestEveryTileIsAnOutline() {
        #expect(PlanFace.stones(steps: 2, phase: .ready) == [.unset, .unset])
        // Face ID is on screen: nothing is in hand yet.
        #expect(PlanFace.stones(steps: 2, phase: .confirming) == [.unset, .unset])
        #expect(PlanFace.stones(steps: 0, phase: .ready).isEmpty)
    }

    @Test func theStepInHandIsTheOnlyOneInHand() {
        #expect(PlanFace.stones(steps: 2, phase: .working(step: 0, .checking)) == [.inHand, .unset])
        #expect(PlanFace.stones(steps: 2, phase: .working(step: 0, .waiting)) == [.inHand, .unset])
        #expect(PlanFace.stones(steps: 2, phase: .working(step: 1, .sending)) == [.landed, .inHand])
        #expect(PlanFace.stones(steps: 3, phase: .working(step: 1, .sending)) == [.landed, .inHand, .unset])
    }

    @Test func doneSetsEveryTile() {
        let phase = PlanPhase.done(Self.receipt(Self.lend, hashes: [Self.hashA, Self.hashB]))
        #expect(PlanFace.stones(steps: 2, phase: phase) == [.landed, .landed])
        #expect(PlanFace.landed(PlanFace.stones(steps: 2, phase: phase)) == 2)
    }

    @Test func aFailureKeepsWhatLandedAndMarksWhereItStopped() {
        let nothing = PlanFailure(step: 0, sentence: "Face ID did not confirm it.", money: "Nothing was sent.")
        #expect(PlanFace.stones(steps: 2, phase: .failed(nothing)) == [.stopped, .unset])
        let afterApproval = PlanFailure(step: 1, sentence: "s", money: "m", hashes: [Self.hashA])
        #expect(PlanFace.stones(steps: 2, phase: .failed(afterApproval)) == [.landed, .stopped])
        // A step that has a hash went through, whatever the failure says about it: it is
        // never drawn as stopped.
        let sentButUnseen = PlanFailure(step: 0, sentence: "s", money: "m", hashes: [Self.hashA])
        #expect(PlanFace.stones(steps: 2, phase: .failed(sentButUnseen)) == [.landed, .unset])
        // More hashes than steps is not drawn as more tiles.
        let tooMany = PlanFailure(step: 5, sentence: "s", money: "m", hashes: [Self.hashA, Self.hashB, Self.hashA])
        #expect(PlanFace.stones(steps: 2, phase: .failed(tooMany)) == [.landed, .landed])
    }

    @Test func theLineBesideTheMosaic() {
        #expect(PlanFace.count(steps: 1, phase: .ready) == "1 step")
        #expect(PlanFace.count(steps: 2, phase: .ready) == "2 steps, signed once")
        #expect(PlanFace.count(steps: 2, phase: .confirming) == "2 steps, signed once")
        #expect(PlanFace.count(steps: 2, phase: .working(step: 0, .sending)) == "0 of 2 set")
        #expect(PlanFace.count(steps: 2, phase: .working(step: 1, .waiting)) == "1 of 2 set")
        #expect(PlanFace.count(steps: 2, phase: .done(Self.receipt(Self.lend, hashes: []))) == "2 of 2 set")
        #expect(PlanFace.count(steps: 2, phase: .failed(PlanFailure(step: 1, sentence: "s", money: "m", hashes: [Self.hashA]))) == "1 of 2 set")
    }

    @Test func anApprovalAndAWrapArePlainStones() {
        let lend = Self.lend
        // No company's mark stands for an approval, even one made for that company's app.
        #expect(PlanFace.markedApp(lend.steps[0]) == nil)
        #expect(PlanFace.markedApp(lend.steps[1]) == "morpho")
        #expect(PlanFace.markedApp(Self.wrap.steps[0]) == nil)
        // An app the catalog does not have gets no mark, never a broken image.
        let unknown = PlanStep(id: 0, app: "nobody", title: "t", tx: lend.steps[1].tx, reading: lend.steps[1].reading)
        #expect(PlanFace.markedApp(unknown) == nil)
        let pieces = PlanMosaic.pieces(lend, phase: .working(step: 1, .sending))
        #expect(pieces == [PlanMosaic.Piece(id: 0, app: nil, stone: .landed, caption: "Allow"),
                           PlanMosaic.Piece(id: 1, app: "morpho", stone: .inHand, caption: "Lend")])
    }

    @Test func everyTileHasOneWordUnderIt() {
        #expect(PlanFace.caption(.approve) == "Allow")
        #expect(PlanFace.caption(.supply) == "Lend")
        #expect(PlanFace.caption(.withdraw) == "Withdraw")
        #expect(PlanFace.caption(.wrap) == "Wrap")
        #expect(PlanFace.caption(.unwrap) == "Unwrap")
        #expect(PlanMosaic.pieces(Self.wrap, phase: .ready).map(\.caption) == ["Wrap"])
    }

    @Test func aContractsNameStartsItsLineWithACapital() {
        let real = PlanReading(kind: .wrap, leaves: nil, arrives: nil, contract: Self.weth,
                               contractName: "the WETH contract on Base", checks: [])
        #expect(PlanFace.contractLine(real) == "The WETH contract on Base 0x4200\u{2026}0006")
        #expect(PlanFace.contractLine(Self.lend.steps[1].reading) == "Morpho on Base 0xbbbb\u{2026}ffcb")
        let unnamed = PlanReading(kind: .wrap, leaves: nil, arrives: nil, contract: Self.weth, contractName: "", checks: [])
        #expect(PlanFace.contractLine(unnamed) == "0x4200\u{2026}0006")
    }

    @Test func theMosaicIsSpokenStepByStep() {
        let spoken = PlanFace.spoken(Self.lend, phase: .working(step: 1, .waiting))
        #expect(spoken == "Step 1 of 2: Let Morpho take 50 USDC, done. Step 2 of 2: Lend 50 USDC, in hand")
        #expect(PlanFace.spoken(Self.wrap, phase: .ready) == "Step 1 of 1: Wrap 0.01 ETH, not sent yet")
    }

    // MARK: The checks

    @Test func theChecksAreCountedAcrossEveryStep() {
        #expect(PlanFace.checkCount(Self.lend) == 7)
        #expect(PlanFace.checksLine(Self.lend) == "7 checks passed on this iPhone")
        #expect(PlanFace.checksLine(Self.wrap) == "1 check passed on this iPhone")
    }

    @Test func aShortAddressKeepsBothEnds() {
        #expect(PlanFace.short(Self.usdc) == "0x8335\u{2026}2913")
        #expect(PlanFace.short(Self.hashA) == "0x3f1c\u{2026}e1c4")
        #expect(PlanFace.short("0x1234") == "0x1234")
    }

    // MARK: While it runs

    @Test func oneLineSaysWhatIsHappening() {
        let plan = Self.lend
        #expect(PlanFace.status(.ready, plan: plan) == nil)
        #expect(PlanFace.status(.confirming, plan: plan) == "Confirm with Face ID")
        #expect(PlanFace.status(.working(step: 0, .checking), plan: plan) == "Checking your wallet on Base")
        #expect(PlanFace.status(.working(step: 0, .sending), plan: plan) == "Approving")
        #expect(PlanFace.status(.working(step: 0, .waiting), plan: plan) == "Waiting for Base")
        #expect(PlanFace.status(.working(step: 1, .sending), plan: plan) == "Sending")
        #expect(PlanFace.status(.working(step: 1, .waiting), plan: plan) == "Waiting for Base")
        // A step the plan does not have is still plain words, never a crash.
        #expect(PlanFace.status(.working(step: 9, .sending), plan: plan) == "Sending")
        #expect(PlanFace.status(.done(Self.receipt(plan, hashes: [])), plan: plan) == nil)
        #expect(PlanFace.status(.failed(PlanFailure(step: 0, sentence: "s", money: "m")), plan: plan) == nil)
    }

    @Test func aStepInFlightHoldsTheSheet() {
        #expect(!PlanFace.inFlight(.ready))
        #expect(PlanFace.inFlight(.confirming))
        #expect(PlanFace.inFlight(.working(step: 0, .checking)))
        #expect(PlanFace.inFlight(.working(step: 1, .waiting)))
        #expect(!PlanFace.inFlight(.done(Self.receipt(Self.lend, hashes: []))))
        #expect(!PlanFace.inFlight(.failed(PlanFailure(step: 0, sentence: "s", money: "m"))))
    }

    // MARK: The receipt

    @Test func oneRowPerHashNamedForItsStep() {
        let rows = PlanFace.hashRows([Self.hashA, Self.hashB], plan: Self.lend)
        #expect(rows.map(\.word) == ["Approval", "Lend"])
        #expect(rows.map(\.short) == ["0x3f1c\u{2026}e1c4", "0x8a27\u{2026}5d19"])
        #expect(rows[0].link?.absoluteString == "https://basescan.org/tx/\(Self.hashA)")
        #expect(PlanFace.hashRows([Self.hashA], plan: Self.wrap).map(\.word) == ["Wrap"])
    }

    @Test func aHashThatIsNotAHashOpensNothing() {
        let rows = PlanFace.hashRows(["https://example.com/x", Self.hashA, Self.hashB], plan: Self.lend)
        #expect(rows[0].link == nil)
        #expect(rows[1].link != nil)
        // A hash past the plan's steps is still shown, by its number.
        #expect(rows[2].word == "Step 3")
    }

    @Test func aFailureListsWhatWentThroughThenWhereItStopped() {
        let failure = PlanFailure(step: 1, sentence: "s", money: "m", hashes: [Self.hashA])
        let rows = PlanFace.hashRows(failure, stopped: Self.hashB, plan: Self.lend)
        #expect(rows.map(\.word) == ["Approval", "Lend"])
        #expect(rows.map(\.id) == [0, 1])
        #expect(rows[1].link?.absoluteString == "https://basescan.org/tx/\(Self.hashB)")
        // Nothing was sent on the step it stopped on: only what went through.
        #expect(PlanFace.hashRows(failure, stopped: nil, plan: Self.lend).map(\.word) == ["Approval"])
        // The same transaction is never listed twice.
        #expect(PlanFace.hashRows(failure, stopped: Self.hashA, plan: Self.lend).count == 1)
        let nothing = PlanFailure(step: 0, sentence: "s", money: "Nothing was sent.")
        #expect(PlanFace.hashRows(nothing, stopped: nil, plan: Self.lend).isEmpty)
    }

    @Test func everyKindHasAWord() {
        #expect(PlanFace.word(.approve) == "Approval")
        #expect(PlanFace.word(.supply) == "Lend")
        #expect(PlanFace.word(.withdraw) == "Withdraw")
        #expect(PlanFace.word(.wrap) == "Wrap")
        #expect(PlanFace.word(.unwrap) == "Unwrap")
    }

    @Test func theTimeIsShortAndOnThePhonesClock() {
        let date = Date(timeIntervalSince1970: 1_797_366_720) // 2026-12-15 20:32 UTC
        let utc = TimeZone(identifier: "UTC")!
        #expect(PlanFace.time(date, locale: Locale(identifier: "en_GB"), timeZone: utc) == "20:32")
    }

    // MARK: The three large lines come from what the door checked (security L1)

    @Test func theDisplayLineIsWrittenFromTheLastStepsReading() {
        // The recipes' own plans read the same either way.
        #expect(PlanFace.line(Self.lend) == "Lend 50 USDC on Morpho")
        #expect(PlanFace.line(Self.wrap) == "Wrap 0.01 ETH")
        #expect(PlanFace.leaves(Self.lend).line == "50 USDC")
        #expect(PlanFace.arrives(Self.lend).line == "50 USDC in Morpho")
        // A plan put together wrongly: its headline says 5, its bytes read 5,000. The card
        // shows what the bytes read, in all three lines.
        let honest = Self.lend
        let big = PlanMoney(symbol: "USDC", human: "5000", atoms: "5000000000")
        let bigIn = PlanMoney(symbol: "USDC", human: "5000", atoms: "5000000000", place: "in Morpho")
        let supply = PlanStep(id: 1, app: "morpho", title: "Lend 5 USDC", tx: honest.steps[1].tx,
                              reading: PlanReading(kind: .supply, leaves: big, arrives: bigIn, contract: Self.market,
                                                   contractName: "Morpho on Base", checks: ["Lends exactly 5000 USDC"]))
        let lying = Plan(wish: Self.lendWish, wallet: Self.wallet, steps: [honest.steps[0], supply], line: "Lend 5 USDC on Morpho",
                         leaves: PlanMoney(symbol: "USDC", human: "5", atoms: "5000000"),
                         arrives: PlanMoney(symbol: "USDC", human: "5", atoms: "5000000", place: "in Morpho"))
        #expect(PlanFace.line(lying) == "Lend 5000 USDC on Morpho")
        #expect(PlanFace.leaves(lying).line == "5000 USDC")
        #expect(PlanFace.arrives(lying).line == "5000 USDC in Morpho")
    }

    @Test func aWithdrawOfEverythingSaysAllAndShowsTheAmountFromTheChain() {
        // Lane lend: the step carries shares, so its reading says "all your" with no atoms;
        // the amount is on the plan.
        let wish = PlanWish(verb: .withdraw, app: "morpho", token: "USDC", amount: .all, words: "Withdraw all my USDC from Morpho")
        let step = PlanStep(id: 0, app: "morpho", title: "Withdraw all your USDC", tx: EvmTx(to: Self.market, data: "0x5c2bea49", value: "0", chainId: 8453),
                            reading: PlanReading(kind: .withdraw,
                                                 leaves: PlanMoney(symbol: "USDC", human: "all your", atoms: "", place: "in Morpho"),
                                                 arrives: PlanMoney(symbol: "USDC", human: "all your", atoms: ""),
                                                 contract: Self.market, contractName: "Morpho on Base", checks: ["Comes back to your wallet"]))
        let plan = Plan(wish: wish, wallet: Self.wallet, steps: [step], line: "Withdraw 50.25 USDC from Morpho",
                        leaves: PlanMoney(symbol: "USDC", human: "50.25", atoms: "50250000", place: "in Morpho"),
                        arrives: PlanMoney(symbol: "USDC", human: "50.25", atoms: "50250000"))
        #expect(PlanFace.line(plan) == "Withdraw all your USDC from Morpho")
        #expect(PlanFace.leaves(plan).line == "50.25 USDC in Morpho")
        #expect(PlanFace.arrives(plan).line == "50.25 USDC")
    }

    @Test func aPlanWithNothingToReadKeepsItsOwnLine() {
        // Only an approval (the door refuses such a plan): there is no reading to write from.
        let approval = Self.lend.steps[0]
        let plan = Plan(wish: Self.lendWish, wallet: Self.wallet, steps: [approval], line: "Lend 50 USDC on Morpho",
                        leaves: Self.lend.leaves, arrives: Self.lend.arrives)
        #expect(PlanFace.line(plan) == "Lend 50 USDC on Morpho")
        #expect(PlanFace.leaves(plan) == plan.leaves)
        #expect(PlanFace.arrives(plan) == plan.arrives)
    }

    // MARK: The words at the top

    @Test func thePersonsWordsStandUnlessTheyAreTheLine() {
        #expect(PlanFace.showsWords("lend 50 usdc on morpho", line: "Lend 50 USDC on Morpho"))
        // A row the phone composed: its sentence IS the line, and is written once.
        #expect(!PlanFace.showsWords("Wrap 0.01 ETH", line: "Wrap 0.01 ETH"))
        #expect(!PlanFace.showsWords("  Wrap 0.01 ETH \n", line: "Wrap 0.01 ETH"))
        #expect(!PlanFace.showsWords("", line: "Wrap 0.01 ETH"))
    }

    // MARK: A rate is a fact or it is not shown

    @Test func aRateIsOneNumber() {
        #expect(PlanFace.rate(0.0412) == "4.12%")
        #expect(PlanFace.rate(0.05) == "5.00%")
        #expect(PlanFace.rateWords == "a year now")
    }

    @Test func aRateThatIsNotAPlainNumberIsNotShown() {
        #expect(PlanFace.rate(nil) == nil)
        #expect(PlanFace.rate(0) == nil)
        #expect(PlanFace.rate(-0.02) == nil)
        #expect(PlanFace.rate(.nan) == nil)
        #expect(PlanFace.rate(.infinity) == nil)
        // A thousand percent a year is a mistake somewhere, not a rate to put on a card.
        #expect(PlanFace.rate(10) == nil)
    }

    @Test func onlyAPlanThatLendsHasARate() {
        #expect(PlanFace.asksRate(.supply))
        #expect(!PlanFace.asksRate(.withdraw))
        #expect(!PlanFace.asksRate(.wrap))
        #expect(!PlanFace.asksRate(.unwrap))
    }

    @MainActor @Test func aWithdrawIsNotShownARate() async {
        let plan = Self.wrap
        let wish = PlanWish(verb: .withdraw, app: "morpho", token: "USDC", amount: .all, words: "Withdraw all my USDC from Morpho")
        let model = PlanCardModel(wish: wish, doors: PlanCardDoors(make: { _, _ in .success(plan) }, rate: { _ in 0.052 }))
        await model.make(wallet: nil)
        #expect(model.plan != nil)
        #expect(model.rate == nil)
    }

    // MARK: Refused: one way on

    @Test func everyRefusalHasOneWayOn() {
        #expect(PlanFace.way(for: .noWallet) == .logIn)
        #expect(PlanFace.way(for: .offline) == .tryAgain)
        #expect(PlanFace.way(for: .noRecipe) == .close)
        #expect(PlanFace.way(for: .notBuilt) == .close)
        #expect(PlanFace.way(for: PlanRefusal(code: "anything-else", sentence: "x")) == .close)
        #expect(PlanFace.way(for: PlanFace.secondStep) == .close)
        #expect(PlanFace.secondStep.sentence == WalletStanding.secondStepSentence)
    }

    // MARK: Hold to sign: the gesture's numbers

    @Test func theHoldsNumbers() {
        #expect(HoldToSignNumbers.duration == 0.7)
        #expect(HoldToSignNumbers.runBack < HoldToSignNumbers.duration)
        // Every control is at least 44 points.
        #expect(HoldToSignNumbers.height >= 44)
        #expect(HoldToSignNumbers.slack >= 44)
    }

    @Test func withVoiceOverOrSwitchControlItIsAnOrdinaryButton() {
        #expect(!HoldToSignNumbers.isPlainButton(voiceOver: false, switchControl: false))
        #expect(HoldToSignNumbers.isPlainButton(voiceOver: true, switchControl: false))
        #expect(HoldToSignNumbers.isPlainButton(voiceOver: false, switchControl: true))
        #expect(HoldToSignNumbers.isPlainButton(voiceOver: false, switchControl: false, forced: true))
    }

    @Test func withReduceMotionTheFillIsAStepChange() {
        #expect(HoldToSignNumbers.fillAnimation(pressing: true, reduceMotion: true) == nil)
        #expect(HoldToSignNumbers.fillAnimation(pressing: false, reduceMotion: true) == nil)
        #expect(HoldToSignNumbers.fillAnimation(pressing: true, reduceMotion: false) == .linear(duration: 0.7))
        #expect(HoldToSignNumbers.fillAnimation(pressing: false, reduceMotion: false) != nil)
    }

    @Test func theFillTravelsFromNothingToTheWholeButton() {
        let rect = CGRect(x: 0, y: 0, width: 300, height: 52)
        #expect(SlantFill(progress: 0).path(in: rect).isEmpty)
        #expect(SlantFill(progress: -1).path(in: rect).isEmpty)
        let full = SlantFill(progress: 1).path(in: rect)
        for corner in [CGPoint(x: 1, y: 1), CGPoint(x: 299, y: 1), CGPoint(x: 1, y: 51), CGPoint(x: 299, y: 51)] {
            #expect(full.contains(corner))
        }
        // Past the end is the end.
        #expect(SlantFill(progress: 3).path(in: rect).boundingRect == full.boundingRect)
        // Half way, the left is filled and the right is not; the edge leans the way the
        // brand's cut does, so it is further along at the top than at the bottom.
        let half = SlantFill(progress: 0.5).path(in: rect)
        #expect(half.contains(CGPoint(x: 10, y: 26)))
        #expect(!half.contains(CGPoint(x: 290, y: 26)))
        #expect(half.contains(CGPoint(x: 170, y: 2)))
        #expect(!half.contains(CGPoint(x: 170, y: 50)))
    }

    // MARK: The tile

    @Test func anAppTileIsTheKitsTileWithNoGap() {
        let s: CGFloat = 52
        let whole = PlanTileShape.whole(.zero, s)
        // The two cut corners are off the tile; the other two are on it.
        #expect(!whole.contains(CGPoint(x: 2, y: 2)))
        #expect(!whole.contains(CGPoint(x: s - 2, y: s - 2)))
        #expect(whole.contains(CGPoint(x: s - 2, y: 2)))
        #expect(whole.contains(CGPoint(x: 2, y: s - 2)))
        // The shade is everything below the diagonal: it meets the lit tone on it.
        let lower = PlanTileShape.lower(.zero, s)
        #expect(lower.contains(CGPoint(x: s / 2 + 1, y: s / 2 + 1)))
        #expect(!lower.contains(CGPoint(x: s / 2 - 2, y: s / 2 - 2)))
        // One size for every tile, and the brand's own spacing on the grid.
        #expect(PlanMosaic.side == 52)
        #expect(TileGeometry.gap >= 0.12 && TileGeometry.gap <= 0.16)
    }

    // MARK: The sheet is as tall as its card

    @Test func thePhonesOwnSentenceIsNotWrittenAboveThePlansLine() {
        let all = PlanWords.wish(.withdraw, app: "morpho", token: "USDC", amount: .all)
        // A row the phone composed: "all my" above the door's "all your" is one thing twice.
        #expect(!PlanFace.showsWords(all.words, line: "Withdraw all your USDC from Morpho", wish: all))
        // What a person typed always shows, even when only its capitals differ.
        let typed = PlanWish(verb: .withdraw, app: "morpho", token: "USDC", amount: .all, words: "withdraw all my usdc from morpho")
        #expect(PlanFace.showsWords(typed.words, line: "Withdraw all your USDC from Morpho", wish: typed))
    }

    @Test func aStandInsHashOpensNothing() {
        let hash = "0x" + String(repeating: "ab", count: 32)
        let plan = PlanDemo.wrap
        #expect(PlanFace.hashRows([hash], plan: plan).first?.link != nil)
        #expect(PlanFace.hashRows([hash], plan: plan, madeUp: true).first?.link == nil)
        #expect(PlanFace.hashRows([hash], plan: plan, madeUp: true).first?.short == PlanFace.short(hash))
    }

    // MARK: The card's model

    private actor Calls {
        var wallets: [String?] = []
        func add(_ wallet: String?) { wallets.append(wallet) }
    }

    @MainActor @Test func beforeThereIsAPlanTheLineIsThePhonesOwnSentence() {
        let model = PlanCardModel(wish: Self.lendWish, doors: PlanCardDoors(make: { _, _ in .failure(.offline) }, rate: { _ in nil }))
        #expect(model.isMaking)
        #expect(model.plan == nil)
        // Never the person's words in the display line: the phone's own sentence for the wish.
        #expect(model.line == "Lend 50 USDC on Morpho")
        #expect(!model.isBusy)
        #expect(!model.claim())
    }

    @MainActor @Test func aRefusalIsKeptAsItsSentence() async {
        let model = PlanCardModel(wish: Self.lendWish, doors: PlanCardDoors(make: { _, _ in .failure(.offline) }, rate: { _ in 0.05 }))
        await model.make(wallet: nil)
        #expect(model.refusal == .offline)
        #expect(model.plan == nil)
        #expect(model.rate == nil)
        #expect(!model.claim())
    }

    @MainActor @Test func withNoWalletTheMakerIsAskedWithNoAddress() async {
        let calls = Calls()
        let model = PlanCardModel(wish: Self.lendWish, doors: PlanCardDoors(
            make: { _, wallet in await calls.add(wallet); return .failure(.noWallet) }, rate: { _ in nil }))
        await model.make(wallet: nil)
        #expect(await calls.wallets == [nil])
        #expect(model.refusal == .noWallet)
        #expect(PlanFace.way(for: model.refusal!) == .logIn)
    }

    @MainActor @Test func aPlanIsReadyWithItsRateAndClaimedOnce() async {
        let plan = Self.lend
        let model = PlanCardModel(wish: Self.lendWish, doors: PlanCardDoors(make: { _, _ in .success(plan) }, rate: { _ in 0.0412 }))
        await model.make(wallet: nil)
        #expect(model.plan == plan)
        #expect(model.runner?.phase == .ready)
        #expect(model.line == "Lend 50 USDC on Morpho")
        #expect(model.rate == 0.0412)
        #expect(model.receipt == nil)
        #expect(!model.isBusy)
    }

    /// (A scripted card: the runner itself is never claimed here, so nothing of the app's
    /// own traffic count or the door is touched by a test that only asks about the card.)
    @MainActor @Test func theHoldsEndClaimsTheRunOnce() async {
        let done = PlanPhase.done(Self.receipt(Self.wrap, hashes: [Self.hashA]))
        let (model, _) = Self.scripted("claimed once", ending: done)
        #expect(!model.isBusy)
        // The hold's end claims the run. A second hold in the same moment gets nothing.
        #expect(model.claim())
        #expect(model.isBusy)
        #expect(model.signing)
        #expect(!model.claim())
        // While a run is on, the plan is not made again under it.
        await model.make(wallet: nil)
        #expect(model.runner?.phase == .ready)
        #expect(model.signing)
        model.appeared()
        await model.run()
        #expect(!model.signing)
        #expect(!model.isBusy)
        #expect(model.runner?.phase == done)
        // A run that is over is not claimed again.
        #expect(!model.claim())
    }

    @MainActor @Test func aPlanAtRestIsNotLeftStandingForAnotherWallet() async {
        let plan = Self.lend
        let model = PlanCardModel(wish: Self.lendWish, doors: PlanCardDoors(make: { _, _ in .success(plan) }, rate: { _ in nil }))
        // Still making: nothing to be stale.
        #expect(!model.isStale(for: Self.wallet))
        await model.make(wallet: nil)
        #expect(!model.isStale(for: Self.wallet))
        #expect(!model.isStale(for: Self.wallet.uppercased().replacingOccurrences(of: "0X", with: "0x")))
        #expect(model.isStale(for: "0x1111111111111111111111111111111111111111"))
        // Logged out with the plan on screen: it is made again, and refused for want of a wallet.
        #expect(model.isStale(for: nil))
    }

    @MainActor @Test func aRefusalForNoWalletIsMadeAgainOnceThereIsOne() async {
        let model = PlanCardModel(wish: Self.lendWish, doors: PlanCardDoors(make: { _, _ in .failure(.noWallet) }, rate: { _ in nil }))
        await model.make(wallet: nil)
        #expect(!model.isStale(for: nil))
        #expect(model.isStale(for: Self.wallet))
        // Any other refusal stands whatever the wallet does.
        let other = PlanCardModel(wish: Self.lendWish, doors: PlanCardDoors(make: { _, _ in .failure(.noRecipe) }, rate: { _ in nil }))
        await other.make(wallet: nil)
        #expect(!other.isStale(for: Self.wallet))
        #expect(!other.isStale(for: nil))
    }

    @MainActor @Test func aPlanTheDoorWouldRefuseGetsNoButton() async {
        let plan = Self.lend
        let model = PlanCardModel(wish: Self.lendWish, doors: PlanCardDoors(
            make: { _, _ in .success(plan) }, rate: { _ in 0.05 }, sentence: { _ in nil }))
        await model.make(wallet: nil)
        #expect(model.plan == nil)
        #expect(model.refusal == SendGuard.planUnread)
        #expect(PlanFace.way(for: model.refusal!) == .close)
        #expect(!model.claim())
    }

    @MainActor @Test func theDisplayLineIsTheDoorsSentenceNotThePlansLine() async {
        let plan = Self.lend
        let model = PlanCardModel(wish: Self.lendWish, doors: PlanCardDoors(
            make: { _, _ in .success(plan) }, rate: { _ in nil }, sentence: { _ in "The door's own sentence" }))
        await model.make(wallet: nil)
        #expect(model.plan == plan)
        #expect(model.line == "The door's own sentence")
        // The real door refuses a plan made by hand: nothing a recipe did not build is signable.
        #expect(PlanCardDoors.live.sentence(plan) == nil)
    }

    @MainActor @Test func makeIfNeededMakesOnce() async {
        let calls = Calls()
        let plan = Self.wrap
        let model = PlanCardModel(wish: Self.wrapWish, doors: PlanCardDoors(
            make: { _, wallet in await calls.add(wallet); return .success(plan) }, rate: { _ in nil }))
        await model.makeIfNeeded(wallet: nil)
        await model.makeIfNeeded(wallet: nil)
        #expect(await calls.wallets.count == 1)
        // "Try again" makes it again from the wish.
        await model.make(wallet: nil)
        #expect(await calls.wallets.count == 2)
        #expect(model.rate == nil)
    }

    // MARK: A run that ends with no card on screen (security L8)

    @MainActor private static func scripted(_ words: String, ending phase: PlanPhase) -> (PlanCardModel, PlanWish) {
        let plan = Self.wrap
        let wish = PlanWish(verb: .wrap, app: PlanWish.wrapped, token: "ETH", amount: .exact("0.03"), words: words)
        let runner = PlanRunner(plan: plan, signer: nil)
        let model = PlanCardModel.demo(wish: wish, stage: .plan(runner), script: { $0.phase = phase },
                                       doors: PlanCardDoors(make: { _, _ in .success(plan) }, rate: { _ in nil }))
        return (model, wish)
    }

    @MainActor @Test func anOutcomeNobodySawIsKeptUntilACardDrawsIt() async {
        let failure = PlanFailure(step: 0, sentence: "The app could not see whether it went through.", money: "Check Basescan before doing it again.")
        let (model, wish) = Self.scripted("shelf: ended unseen", ending: .failed(failure))
        #expect(model.claim())
        // The conversation was closed: no card is on screen when the run ends.
        await model.run()
        #expect(!model.isBusy)
        #expect(PlanShelf.model(for: wish) === model)
        #expect(PlanShelf.model(for: wish).runner?.phase == .failed(failure))
        // The card that comes back for the same wish draws that outcome, and it is let go.
        model.appeared()
        #expect(PlanShelf.model(for: wish) !== model)
    }

    @MainActor @Test func anOutcomeDrawnOnScreenIsNotKept() async {
        let (model, wish) = Self.scripted("shelf: ended on screen", ending: .done(Self.receipt(Self.wrap, hashes: [Self.hashA])))
        model.appeared()
        #expect(model.claim())
        #expect(PlanShelf.model(for: wish) === model)
        await model.run()
        #expect(PlanShelf.model(for: wish) !== model)
        // The card's host is told once, however many times the card asks.
        #expect(model.receiptToTell()?.hashes == [Self.hashA])
        #expect(model.receiptToTell() == nil)
    }

    @MainActor @Test func aCardLeavingTheScreenMidRunKeepsItsRunAndItsReceipt() async {
        let (model, wish) = Self.scripted("shelf: left mid run", ending: .done(Self.receipt(Self.wrap, hashes: [Self.hashA])))
        model.appeared()
        #expect(model.claim())
        model.disappeared()
        await model.run()
        // Nobody was told: the receipt waits for the card that comes back.
        let back = PlanShelf.model(for: wish)
        #expect(back === model)
        back.appeared()
        #expect(back.receiptToTell()?.hashes == [Self.hashA])
        #expect(PlanShelf.model(for: wish) !== model)
    }

    @MainActor @Test func aCardThatComesBackMidRunIsGivenTheSameRun() async {
        let (model, wish) = Self.scripted("shelf: mid run", ending: .done(Self.receipt(Self.wrap, hashes: [Self.hashA])))
        // At rest a new card for the same wish is a new card.
        #expect(PlanShelf.model(for: wish) !== model)
        #expect(model.claim())
        #expect(PlanShelf.model(for: wish) === model)
        PlanShelf.let(go: model)
        #expect(PlanShelf.model(for: wish) !== model)
    }
}
