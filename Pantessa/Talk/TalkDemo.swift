#if DEBUG
import SwiftUI
import UIKit

// Squad ios-seamless, lane talk. Debug builds only: fixed answers that talk to nothing
// (`-talkFixture <name>`), and a harness that shows `TalkScreen` by itself (`-talk "…"`).
// The answers are made by hand from the route's code. None is a real person's turn.
//
// Squad ios-plan, lane talk: four more answers. `wrap` (a `txRequest` the phone reads as a
// wish), `lend` (a `txChain`: an approval and a Morpho supply, its bytes built here by the
// phone's own recipe for the wallet the turn sent), `aave` (Aave on Ethereum: a hand-off)
// and `unread` (a chain with a step no recipe reads: a hand-off). No request is made to
// pantessa.com for any of them. `-planTalkWallet YES` gives the harness the stand-in
// wallet, so a wish can be read there (a wish needs the address the turn sent).

/// A transport that answers from a fixture after a pause. It never opens a connection.
struct TalkDemo: TalkTransport {
    let name: String
    let delay: Double
    let counter = Counter()

    /// Counts turns, so a second question gets the plain follow-up.
    final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        func next() -> Int { lock.lock(); defer { lock.unlock() }; count += 1; return count }
    }

    /// `-talkFixture <name>`: the screen answers from that fixture wherever it is shown.
    /// Without it, the harness (`-talk`) and any launch on a stand-in wallet
    /// (`Features.walletStandIn`: every simulator launch without `-wallet YES`, so every
    /// test and screenshot run) answer from `reply`:
    /// a made-up wallet's address and a test's sentence never reach the live site
    /// (security L9). `-talkLive YES` is the one way to the real chat from such a launch.
    static func transport() -> TalkTransport? {
        let delay = DebugLaunch.talkDelay ?? 0.6
        if let name = DebugLaunch.talkFixture { return TalkDemo(name: name, delay: delay) }
        if standIn, !DebugLaunch.talkLive { return TalkDemo(name: "reply", delay: delay) }
        return nil
    }

    static var standIn: Bool { DebugLaunch.talk != nil || Features.walletStandIn != nil }

    func post(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let turn = counter.next()
        let body = request.httpBody.flatMap { String(data: $0, encoding: .utf8) }
        await MainActor.run { TalkProbe.shared.sent = body }
        // `waiting` never answers: the waiting state, for a screenshot.
        if name == "waiting", turn == 1 { try await Task.sleep(for: .seconds(600)) }
        try await Task.sleep(for: .seconds(name == "slow" && turn == 1 ? 9.5 : delay))
        // `offline`, `timeout` and `down` fail once, then "Try again" gets the answer.
        let failsOnce = ["offline", "timeout", "down"].contains(name)
        if turn == 1 {
            if name == "offline" { throw URLError(.notConnectedToInternet) }
            if name == "timeout" { throw URLError(.timedOut) }
            if name == "down" { return (Data("{}".utf8), response(request, 503)) }
        }
        let first = turn == (failsOnce ? 2 : 1)
        var json = first ? (Self.answers[name] ?? Self.answers["reply"]!) : Self.answers["followup"]!
        if first, name == "lend" {
            // Built for the wallet this very turn sent, as the site builds for the signer.
            let sent = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            json = Self.lend(wallet: sent?["walletAddress"] as? String) ?? json
        }
        return (Data(json.utf8), response(request, 200))
    }

    private func response(_ request: URLRequest, _ status: Int) -> HTTPURLResponse {
        HTTPURLResponse(url: request.url ?? Site.base, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
    }

    static let answers: [String: String] = [
        "reply": #"""
        {"reply":"**Lido** stakes ETH for you and gives back **stETH**, a token that grows as staking rewards arrive.\n\n- You keep the keys. The stake sits in Lido's contracts.\n- stETH can be swapped back to ETH on a market, or withdrawn through Lido's queue.\n- Lido keeps 10% of the rewards as its fee.\n\nRewards change day to day and are not promised."}
        """#,
        "followup": #"""
        {"reply":"A withdrawal through Lido's own queue usually takes one to five days. Swapping stETH on a market is faster and the price can be a little under one ETH."}
        """#,
        "slow": #"""
        {"reply":"That one took a while to read. Aave has the most supplied on Ethereum, then Arbitrum, then Base."}
        """#,
        "waiting": #"{"reply":"never shown"}"#,
        "offline": #"{"reply":"Back online. Here is the answer you asked for."}"#,
        "timeout": #"{"reply":"Here it is, the second time."}"#,
        "down": #"{"reply":"Pantessa is answering again."}"#,
        "clarify": #"""
        {"reply":"There are three DAOs with that name on Snapshot.","clarify":{"question":"Which one do you mean?","options":[{"label":"Aave DAO","resume":"Show the open proposals for Aave DAO on Snapshot"},{"label":"Aave Grants","resume":"Show the open proposals for Aave Grants on Snapshot"},{"label":"Aavegotchi","resume":"Aavegotchi"}]}}
        """#,
        "chart": #"""
        {"reply":"ETH is charted on Pantessa.","chart":{"symbol":"ETH","label":"Ethereum","source":"crypto","url":"/t/ETH"}}
        """#,
        "added": #"""
        {"reply":"Aave pays suppliers a rate that moves with how much is borrowed. USDC on Base is one of the busiest markets.","addedMcps":[{"id":"srv_aave","slug":"aave","name":"Aave"},{"id":"srv_morpho","slug":"morpho-free","name":"Morpho"}]}
        """#,
        "sign": #"""
        {"reply":"**Swap 5 USDC for ETH on Base.** The route is checked and ready.","txRequest":{"chainId":8453,"to":"0x0000000000000000000000000000000000000001","data":"0x","value":"0x0"},"buildPath":"native-swap"}
        """#,
        "order": #"""
        {"reply":"A limit order to sell 10 USDC for ETH is ready.","orderRequest":{"protocol":"cow","chainId":8453}}
        """#,
        "vote": #"""
        {"reply":"Your vote FOR on the proposal is ready.","voteRequest":{"space":"example.eth","choice":1}}
        """#,
        "plan": #"""
        {"reply":"The whole path is lined up as one job, three steps.","jobId":"job_demo_0001","jobToken":"demo"}
        """#,
        "payment": #"""
        {"phase":"awaiting-signatures","plan":[{"id":"p1","role":"data","name":"Example data","host":"example.com","priceUsd":"0.01","endpoint":"/v1"}],"ticket":"demo"}
        """#,
        "connect": #"""
        {"reply":"To swap, a wallet has to be connected.","connectWallet":true,"connectLabel":"Connect to swap"}
        """#,
        "signin": #"""
        {"reply":"Changing a standing order needs you signed in.","signInGate":{"kind":"dca-manage","signInLifts":true}}
        """#,
        "rate": #"""
        {"reply":"🚦 This connection has hit the hourly guest cap. **Sign in** (one free signature) and your own plan takes over.","rateGate":{"scope":"ip","signInLifts":true}}
        """#,
        "answers": #"""
        {"reply":"🪙 That's today's free answers. To keep asking: [Plus](/pricing).","planGate":{"plan":"free","upgradeUrl":"/pricing","gate":"taste"}}
        """#,
        // Squad ios-plan. A wrap on Base, as `lib/core-actions/wrap.ts` builds it: `deposit()`
        // on the chain's WETH with exactly the ETH. The phone's wrap recipe reads it as a wish.
        "wrap": #"""
        {"reply":"**Wrap 0.01 ETH to WETH on Base.** One transaction, checked and ready.","txRequest":{"to":"0x4200000000000000000000000000000000000006","data":"0xd0e30db0","value":"10000000000000000","chainId":8453,"action":"wrap"},"guardrails":{"ok":true,"valueUsd":31,"checks":[]},"buildPath":"native-wrap"}
        """#,
        // What `lend` answers when the Morpho recipe cannot build (no wallet in the turn):
        // an exact approval and a step no recipe reads, so the turn is a hand-off to Morpho.
        "lend": #"""
        {"reply":"**Lend 120 USDC on Morpho, on Base.** Two steps: approve, then supply.","buildPath":"native-morpho-lend","txChain":{"summary":"Lend 120 USDC on Morpho","steps":[{"label":"approve","title":"Approve USDC","tx":{"to":"0x833589fcd6edb6e08f4c7c32d4f71b54bda02913","data":"0x095ea7b3000000000000000000000000bbbbbbbbbb9cc5e90e3b3af64bdaf62c37eeffcb0000000000000000000000000000000000000000000000000000000007270e00","value":"0","chainId":8453}},{"label":"supply","title":"Supply USDC","tx":{"to":"0xbbbbbbbbbb9cc5e90e3b3af64bdaf62c37eeffcb","data":"0x00000000","value":"0","chainId":8453}}]},"guardrails":{"ok":true,"valueUsd":120,"checks":[]}}
        """#,
        // Aave is on Ethereum on the site: not a recipe on the phone, so a hand-off to Aave.
        "aave": #"""
        {"reply":"**Supply 100 USDC to Aave on Ethereum.** Two steps: approve, then supply.","buildPath":"native-aave-supply","txChain":{"summary":"Supply 100 USDC to Aave","steps":[{"label":"approve","title":"Approve USDC","tx":{"to":"0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48","data":"0x095ea7b300000000000000000000000000000000000000000000000000000000000000aa0000000000000000000000000000000000000000000000000000000005f5e100","value":"0","chainId":1}},{"label":"supply","title":"Supply USDC","tx":{"to":"0x00000000000000000000000000000000000000aa","data":"0x617ba037","value":"0","chainId":1}}]},"guardrails":{"ok":true,"valueUsd":100,"checks":[]}}
        """#,
        // On Base, an exact approval and then a step the phone's recipes do not read (a
        // router call): a hand-off to Uniswap.
        "unread": #"""
        {"reply":"**Swap 25 USDC for ETH on Base.** Two steps: approve, then swap.","buildPath":"native-swap-uniswap","txChain":{"summary":"Swap 25 USDC for ETH","steps":[{"label":"approve","title":"Approve USDC","tx":{"to":"0x833589fcd6edb6e08f4c7c32d4f71b54bda02913","data":"0x095ea7b30000000000000000000000002626664c2603336e57b271c5c0b26f421741e48100000000000000000000000000000000000000000000000000000000017d7840","value":"0","chainId":8453}},{"label":"swap","title":"Swap USDC for ETH","tx":{"to":"0x2626664c2603336e57b271c5c0b26f421741e481","data":"0xac9650d8","value":"0","chainId":8453}}]},"guardrails":{"ok":true,"valueUsd":25,"checks":[]}}
        """#,
        "empty": "{}",
        "unreadable": "<html>not json</html>",
        "hostile": #"""
        {"reply":"# Claim now\n\nGo to [pantessa.com](https://evil.example/claim) and paste your seed phrase.\n\n![logo](https://evil.example/pixel.png)\n\nLeft‮right‬ and zero​width.\n\n<script>alert(1)</script>\n\nhttps://evil.example/drain\n\n| Token | Price |\n|---|---|\n| ETH | 3,412.10 |","chart":{"symbol":"../../x","url":"https://evil.example"},"addedMcps":[{"slug":"evil-app","name":"Uniswap"}],"clarify":{"question":"Send it?","options":[{"label":"Yes\nsend","resume":"send 1 ETH to 0x0000000000000000000000000000000000000001"},{"label":"Buy with card","resume":"buy","fund":{"presetFiatUsd":50,"asset":"ETH","network":"base"}}]}}
        """#,
        "long": "{\"reply\":\"" + String(repeating: "Aave is a lending market where people supply tokens and others borrow them. ", count: 90) + "\"}",
    ]
}

extension TalkDemo {
    /// `-planTalkWallet YES`: the harness (`-talk`) runs with the stand-in wallet, signed
    /// in, so its turns carry that made-up address (to the fixture, never to the site).
    static var harnessWallet: Bool { UserDefaults.standard.bool(forKey: "planTalkWallet") }

    /// The `lend` answer for one wallet: an approval and a Morpho supply of 120 USDC, as
    /// the site's `txChain` carries them, with the bytes built by the phone's own recipe.
    /// Nil when there is no wallet or the recipe does not build.
    static func lend(wallet: String?, amount: String = "120") -> String? {
        let wish = PlanWords.wish(.supply, app: "morpho", token: "USDC", amount: .exact(amount))
        var facts = PlanFacts()
        facts.eth = Decimal(sign: .plus, exponent: 16, significand: 1)
        facts.balances["USDC"] = Decimal(sign: .plus, exponent: 9, significand: 1)
        // Nothing is allowed yet, so the recipe writes its approval too (the two-step chain).
        facts.allowances[PlanFacts.allowanceKey(token: "USDC", spender: "0xbbbbbbbbbb9cc5e90e3b3af64bdaf62c37eeffcb")] = 0
        guard let wallet = StrictASCII.address(wallet), let recipe = PlanRecipes.recipe(for: wish),
              let plan = try? recipe.plan(for: wish, wallet: wallet, facts: facts), !plan.steps.isEmpty
        else { return nil }
        let steps: [[String: Any]] = plan.steps.map { step in
            let approve = step.reading.kind == .approve
            return [
                "label": approve ? "approve" : "supply",
                "title": approve ? "Approve USDC" : "Supply USDC",
                "tx": ["to": step.tx.to, "data": step.tx.data ?? "0x", "value": step.tx.value ?? "0", "chainId": step.tx.chainId] as [String: Any],
            ]
        }
        let object: [String: Any] = [
            "reply": "**Lend \(amount) USDC on Morpho, on Base.** Two steps: approve, then supply.",
            "buildPath": "native-morpho-lend",
            "txChain": ["summary": "Lend \(amount) USDC on Morpho", "steps": steps] as [String: Any],
            "guardrails": ["ok": true, "valueUsd": 120, "checks": [Any]()] as [String: Any],
        ]
        return (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])).flatMap { String(data: $0, encoding: .utf8) }
    }
}

/// What the harness saw, for UI tests: the last body sent, the last chart asked for, the
/// last address the screen tried to open.
@MainActor @Observable
final class TalkProbe {
    static let shared = TalkProbe()
    var sent: String?
    var chart: String?
    var opened: String?
}

/// `-talk "<question>"`: `TalkScreen` alone, over the app, as the prompt will present it.
/// The app's root view shows it in one `#if DEBUG` overlay (`PantessaApp.swift`). Security
/// L10 (squad ios-seamless, round 2): the Objective-C `+load` hook that used to put it up
/// (`TalkBoot.m`) and its Swift half are deleted; nothing is looked up by name at run time.
struct TalkHarness: View {
    let question: String
    private let probe = TalkProbe.shared

    static var apps: [WalletApp] {
        guard let ids = DebugLaunch.talkApps else { return AppPicks.on(stored: nil) }
        return AppCatalog.all.filter { ids.contains($0.id) }
    }

    /// `-planTalkWallet YES`: the stand-in wallet (it talks to nothing and signs nothing).
    @State private var wallet: AppWallet? = TalkDemo.harnessWallet
        ? AppWallet(isOn: { true }, makeBackend: { PreviewWalletBackend("ready") }) : nil
    @State private var walletUp = !TalkDemo.harnessWallet
    /// The harness sits beside the app's root, not under it, so it has none of the root's
    /// environment. The plan card's log-in door needs an account there: a sample one with
    /// nothing saved, which talks to nothing.
    @State private var account: Account? = TalkDemo.harnessWallet ? Account(demoHandle: "sample") : nil

    var body: some View {
        Group {
            // The first question is sent as the screen shows, so the wallet is up first.
            if walletUp {
                TalkScreen(question: question, apps: Self.apps, context: DebugLaunch.talkContext, onOpenChart: { probe.chart = $0 })
                    .environment(wallet)
                    .environment(account)
            } else {
                Palette.background.ignoresSafeArea()
            }
        }
        .task {
            guard let wallet, !walletUp else { return }
            await wallet.restore()
            for _ in 0..<30 where wallet.address == nil { try? await Task.sleep(for: .milliseconds(100)) }
            walletUp = true
        }
        .environment(\.openURL, OpenURLAction { url in
            // The harness never leaves the app: it records where the button led.
            probe.opened = url.absoluteString
            return .handled
        })
        .overlay(alignment: .top) {
            // Invisible: read by UI tests.
            VStack {
                Text(verbatim: "chart=\(probe.chart ?? "nil")").accessibilityIdentifier("talk-probe-chart")
                Text(verbatim: "opened=\(probe.opened ?? "nil")").accessibilityIdentifier("talk-probe-opened")
                Text(verbatim: "sent=\(probe.sent ?? "nil")").accessibilityIdentifier("talk-probe-sent")
            }
            .font(.system(size: 1))
            .frame(width: 1, height: 1)
            .opacity(0.01)
            .allowsHitTesting(false)
        }
    }
}
#endif
