#if DEBUG
import SwiftUI

// Squad ios-plan, lane card. DEBUG ONLY, compiled out of Release: the card in each state,
// from plans made by hand, so it can be seen and tested without a recipe, a runner or a
// wallet. A "Demo, nothing is sent" band sits on every one. Nothing here can sign: the
// demo never calls `PlanRunner.sign()`, it plays the phases with a script.
//
//   xcrun simctl launch <sim> com.pantessa.app -onboarding off -skipLaunch YES \
//       -walletPreview ready -liveTicks NO -planDemo ready2
//
//   -planDemo  making | ready | ready2 | confirming | working | done | refused
//              | failed | failedRetry
//              | refusedOffline | refusedClose | done1   (the other ways on, and one step done)
//   -planDemoInline YES   the bare card on a plain screen, as it sits in the conversation
//   -planPlainSign YES    the ordinary "Sign" button VoiceOver gets, without VoiceOver
//   -planHoldAt 0.5       the button's fill part of the way, as it is mid-hold
//   -planChecksOpen YES   the checks open at launch (closed by default, always)
//   -planWish "supply morpho USDC 50"   NOT a demo: the real card for a wish the phone
//              composes (`PlanWords.wish`), through the real maker and the real runner, on
//              whatever wallet the launch has (a stand-in: `-walletPreview ready`). Verb,
//              app, token, amount (or "all"). With `-planDemoInline YES`, the bare card.
//
// "ready" is one step ("Wrap 0.01 ETH"); "ready2" is two ("Lend 50 USDC on Morpho" with
// its approval). Holding the button in either plays the whole run to "Done".

enum PlanDemo {
    static var state: String? { UserDefaults.standard.string(forKey: "planDemo") }
    static var inline: Bool { UserDefaults.standard.bool(forKey: "planDemoInline") }

    /// `-planWish "<verb> <app> <token> <amount|all>"`: a wish in the phone's own words.
    static var wish: PlanWish? {
        guard let parts = UserDefaults.standard.string(forKey: "planWish")?.split(separator: " "), parts.count == 4,
              let verb = PlanWish.Verb(rawValue: parts[0].lowercased()) else { return nil }
        let amount: PlanWish.Amount = parts[3].lowercased() == "all" ? .all : .exact(String(parts[3]))
        return PlanWords.wish(verb, app: parts[1].lowercased(), token: String(parts[2]), amount: amount)
    }

    static let wallet = "0x7eca937acc3e65a7f12bf50dba2015e551ab261c"
    /// Demo data only. The recipe's own pin is lane lend's (`Plan/Recipes`).
    static let morpho = "0xbbbbbbbbbb9cc5e90e3b3af64bdaf62c37eeffcb"
    static let hashes = [
        "0x3f1c9a52b7d04e86a1c5f0b29d7e4a6813c2b95f7a0d6e41c8b3f27a5d90e1c4",
        "0x8a27d5e0c94b1f63a7e2d08c5b4f9a1637d0c2e8b5a41f97c3e6d2a0b8f45d19",
    ]
    static let rate = 0.0412

    // MARK: The two plans, made by hand

    static let wrapWish = PlanWish(verb: .wrap, app: PlanWish.wrapped, token: "ETH", amount: .exact("0.01"), words: "wrap 0.01 eth")
    static let lendWish = PlanWish(verb: .supply, app: "morpho", token: "USDC", amount: .exact("50"), words: "lend 50 usdc on morpho")

    /// One step: "Wrap 0.01 ETH".
    static var wrap: Plan {
        let leaves = PlanMoney(symbol: "ETH", human: "0.01", atoms: "10000000000000000")
        let arrives = PlanMoney(symbol: "WETH", human: "0.01", atoms: "10000000000000000")
        let step = PlanStep(
            id: 0, app: PlanWish.wrapped, title: "Wrap 0.01 ETH",
            tx: EvmTx(to: PinnedBase.weth, data: "0xd0e30db0", value: "10000000000000000", chainId: WalletChain.base),
            reading: PlanReading(kind: .wrap, leaves: leaves, arrives: arrives, contract: PinnedBase.weth,
                                 contractName: "The WETH contract on Base",
                                 checks: ["Goes to the WETH contract on Base", "Sends exactly 0.01 ETH", "You get 0.01 WETH back, one for one"]))
        return Plan(wish: wrapWish, wallet: wallet, steps: [step], line: "Wrap 0.01 ETH", leaves: leaves, arrives: arrives)
    }

    /// Two steps: the approval, then "Lend 50 USDC on Morpho".
    static var lend: Plan {
        let leaves = PlanMoney(symbol: "USDC", human: "50", atoms: "50000000")
        let arrives = PlanMoney(symbol: "USDC", human: "50", atoms: "50000000", place: "in Morpho")
        let word = String(repeating: "0", count: 24)
        let approve = PlanStep(
            id: 0, app: "morpho", title: "Let Morpho take 50 USDC",
            tx: EvmTx(to: PinnedBase.usdc, data: "0x095ea7b3" + word + morpho.dropFirst(2) + String(repeating: "0", count: 57) + "2faf080",
                      value: "0", chainId: WalletChain.base),
            reading: PlanReading(kind: .approve, leaves: nil, arrives: nil, contract: PinnedBase.usdc, contractName: "USDC on Base",
                                 checks: ["The approval is for exactly 50 USDC", "Only Morpho on Base may take it", "Nothing moves in this step"]))
        let supply = PlanStep(
            id: 1, app: "morpho", title: "Lend 50 USDC",
            tx: EvmTx(to: morpho, data: "0xa99aad89", value: "0", chainId: WalletChain.base),
            reading: PlanReading(kind: .supply, leaves: leaves, arrives: arrives, contract: morpho, contractName: "Morpho on Base",
                                 checks: ["Goes to Morpho on Base", "Lends exactly 50 USDC", "Only your wallet can take it back",
                                          "The market is one this iPhone pins"]))
        return Plan(wish: lendWish, wallet: wallet, steps: [approve, supply], line: "Lend 50 USDC on Morpho", leaves: leaves, arrives: arrives)
    }

    static func receipt(_ plan: Plan, date: Date = Date()) -> PlanReceipt {
        PlanReceipt(words: plan.wish.words, line: plan.line, app: plan.wish.app, wallet: plan.wallet,
                    hashes: Array(hashes.prefix(plan.steps.count)), date: date)
    }

    // MARK: A card in a state

    /// The demo's doors: the hand-made plan for the wish after a moment, never the chain.
    private static func doors(never: Bool = false) -> PlanCardDoors {
        PlanCardDoors(
            make: { wish, _ in
                try? await Task.sleep(for: never ? .seconds(3600) : .milliseconds(500))
                return .success(wish.verb == .wrap ? wrap : lend)
            },
            rate: { wish in wish.verb == .supply ? rate : nil })
    }

    /// The whole run, played: Face ID, then every step checked, sent and waited for.
    @MainActor
    static func play(_ runner: PlanRunner) async {
        func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        runner.phase = .confirming
        await pause(0.8)
        for step in runner.plan.steps {
            runner.phase = .working(step: step.id, .checking)
            await pause(0.4)
            runner.phase = .working(step: step.id, .sending)
            await pause(0.7)
            runner.phase = .working(step: step.id, .waiting)
            await pause(1.0)
        }
        runner.phase = .done(receipt(runner.plan))
    }

    @MainActor
    static func model(_ state: String) -> PlanCardModel {
        func card(_ plan: Plan, _ phase: PlanPhase) -> PlanCardModel {
            let runner = PlanRunner(plan: plan, signer: nil)
            runner.phase = phase
            return .demo(wish: plan.wish, stage: .plan(runner), rate: plan.wish.verb == .supply ? rate : nil,
                         script: { await play($0) }, doors: doors())
        }
        switch state.lowercased() {
        case "making":
            return .demo(wish: lendWish, stage: .making, doors: doors(never: true))
        case "ready2":
            return card(lend, .ready)
        case "confirming":
            return card(lend, .confirming)
        case "working":
            return card(lend, .working(step: 1, .waiting))
        case "done":
            return card(lend, .done(receipt(lend)))
        case "done1":
            return card(wrap, .done(receipt(wrap)))
        case "refused":
            return .demo(wish: lendWish, stage: .refused(.noWallet), doors: doors())
        case "refusedoffline":
            return .demo(wish: lendWish, stage: .refused(.offline), doors: doors())
        case "refusedclose":
            return .demo(wish: lendWish, stage: .refused(.noRecipe), doors: doors())
        case "failed":
            return card(lend, .failed(PlanFailure(
                step: 1, sentence: "Base did not confirm the lend in time.",
                money: "The approval went through and nothing else was sent. Your 50 USDC is still in your wallet.",
                hashes: [hashes[0]], canRetry: false)))
        case "failedretry":
            return card(wrap, .failed(PlanFailure(
                step: 0, sentence: "Face ID did not confirm it.", money: "Nothing was sent.", canRetry: true)))
        default:
            return card(wrap, .ready)
        }
    }
}

/// Opens the demo at launch, from inside `.answersPlan()`: the sheet, or (`-planDemoInline
/// YES`) the bare card on a plain screen.
struct PlanDemoPresenter: ViewModifier {
    @State private var sheet: PlanCardModel?
    @State private var page: PlanCardModel?
    @State private var realSheet: PlanRequest?
    @State private var realPage: PlanRequest?
    @State private var opened = false

    func body(content: Content) -> some View {
        content
            .sheet(item: $sheet) { PlanSheet(model: $0) }
            .fullScreenCover(item: $page) { PlanDemoPage(model: $0) }
            .sheet(item: $realSheet) { PlanSheet(wish: $0.wish) }
            .fullScreenCover(item: $realPage) { PlanDemoPage(wish: $0.wish) }
            .task {
                guard !opened else { return }
                opened = true
                if let state = PlanDemo.state {
                    let model = PlanDemo.model(state)
                    if PlanDemo.inline { page = model } else { sheet = model }
                } else if let wish = PlanDemo.wish {
                    if PlanDemo.inline { realPage = PlanRequest(wish: wish) } else { realSheet = PlanRequest(wish: wish) }
                }
            }
    }
}

/// A plain screen with the card in a column as wide as the conversation's.
private struct PlanDemoPage: View {
    var model: PlanCardModel?
    var wish: PlanWish?
    @State private var done: PlanReceipt?

    init(model: PlanCardModel) { self.model = model }
    init(wish: PlanWish) { self.wish = wish }

    var body: some View {
        VStack(spacing: 0) {
            if model != nil { PlanDemoBand() }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Group {
                        if let model {
                            PlanCard(model: model) { done = $0 }
                        } else if let wish {
                            PlanCard(wish: wish) { done = $0 }
                        }
                    }
                    .frame(maxWidth: 340)
                    if let done {
                        // What the place that holds the card was told.
                        Text("onDone: \(done.hashes.count)")
                            .font(.mono(.caption))
                            .foregroundStyle(Palette.label)
                            .accessibilityIdentifier("plan.demo.onDone")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            }
        }
        .background(Palette.background.ignoresSafeArea())
        .tint(Palette.violet)
    }
}
#endif
