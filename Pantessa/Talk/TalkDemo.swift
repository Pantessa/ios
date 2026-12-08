#if DEBUG
import SwiftUI
import UIKit

// Squad ios-seamless, lane talk. Debug builds only: fixed answers that talk to nothing
// (`-talkFixture <name>`), and a harness that shows `TalkScreen` by itself (`-talk "…"`).
// The answers are made by hand from the route's code. None is a real person's turn.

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
        let json = first ? (Self.answers[name] ?? Self.answers["reply"]!) : Self.answers["followup"]!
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
        "empty": "{}",
        "unreadable": "<html>not json</html>",
        "hostile": #"""
        {"reply":"# Claim now\n\nGo to [pantessa.com](https://evil.example/claim) and paste your seed phrase.\n\n![logo](https://evil.example/pixel.png)\n\nLeft‮right‬ and zero​width.\n\n<script>alert(1)</script>\n\nhttps://evil.example/drain\n\n| Token | Price |\n|---|---|\n| ETH | 3,412.10 |","chart":{"symbol":"../../x","url":"https://evil.example"},"addedMcps":[{"slug":"evil-app","name":"Uniswap"}],"clarify":{"question":"Send it?","options":[{"label":"Yes\nsend","resume":"send 1 ETH to 0x0000000000000000000000000000000000000001"},{"label":"Buy with card","resume":"buy","fund":{"presetFiatUsd":50,"asset":"ETH","network":"base"}}]}}
        """#,
        "long": "{\"reply\":\"" + String(repeating: "Aave is a lending market where people supply tokens and others borrow them. ", count: 90) + "\"}",
    ]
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
struct TalkHarness: View {
    let question: String
    private let probe = TalkProbe.shared

    /// A harness is on screen (whoever put it there), so `TalkBoot` makes no second one.
    @MainActor static var shown = false

    static var apps: [WalletApp] {
        guard let ids = DebugLaunch.talkApps else { return AppPicks.on(stored: nil) }
        return AppCatalog.all.filter { ids.contains($0.id) }
    }

    var body: some View {
        TalkScreen(question: question, apps: Self.apps, context: DebugLaunch.talkContext, onOpenChart: { probe.chart = $0 })
            .environment(\.openURL, OpenURLAction { url in
                // The harness never leaves the app: it records where the button led.
                probe.opened = url.absoluteString
                return .handled
            })
            .onAppear { Self.shown = true }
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

/// Puts the harness over the app in its own window when the app was launched with
/// `-talk`, for as long as the root view has no overlay line for it (`talk.md`,
/// "Requests").
///
/// Security L10 (squad ios-seamless, round 2): this used to be started by an Objective-C
/// `+load` hook (`TalkBoot.m`) that looked this type up by name at run time and was kept
/// out of Release by two compiler settings. That file is gone. The start is plain Swift,
/// inside this file's `#if DEBUG`, armed from `AppRouter.init` (the one object every
/// launch makes), and it does nothing unless the launch has `-talk`.
///
/// When the root view shows `TalkHarness` itself, nothing here makes a second one: a
/// harness that is already on screen is seen (`TalkHarness.shown`) and the window is not
/// made. Then `arm()`'s one call and this type can be deleted.
@MainActor
enum TalkBoot {
    private static var window: UIWindow?
    private(set) static var armed = false

    /// Wait for the app to become active, once, and only for a `-talk` launch.
    static func arm() {
        guard !armed, DebugLaunch.talk != nil else { return }
        armed = true
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in
                // One beat, so a harness the root view shows is on screen first.
                try? await Task.sleep(for: .milliseconds(150))
                start()
            }
        }
    }

    static func start() {
        guard window == nil, !TalkHarness.shown, let question = DebugLaunch.talk,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        else { return }
        let host = UIHostingController(rootView: TalkHarness(question: question))
        host.view.backgroundColor = UIColor(Palette.background)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.windowLevel = .normal + 1
        window.makeKeyAndVisible()
        self.window = window
    }
}
#endif
