#if DEBUG
import Foundation

// Squad ios-plan, lane moves. `-movesDemo YES` (Debug only): the stand-in wallet gets a
// holding and a position that produce moves, and one finished plan in its activity, so
// every screen can be seen in a simulator before a recipe lands. The demo passes its own
// offers; nothing is read from the network and nothing is signed. Absent from Release.

enum MovesDemo {
    static var on: Bool { UserDefaults.standard.bool(forKey: "movesDemo") }

    static let offers: [PlanOffer] = [
        PlanOffer(verb: .supply, app: "morpho", tokens: ["USDC"]),
        PlanOffer(verb: .withdraw, app: "morpho", tokens: ["USDC"]),
        PlanOffer(verb: .wrap, app: PlanWish.wrapped, tokens: ["ETH"]),
        PlanOffer(verb: .unwrap, app: PlanWish.wrapped, tokens: ["WETH"]),
    ]

    static let positions = [MovesPosition(app: "morpho", token: "USDC")]

    /// The hash of the demo plan's one transaction. The sample activity lists the same
    /// hash as a plain transfer, so the list shows that the two become one row.
    static let hash = "0x" + String(repeating: "5e", count: 32)
    /// 2026-11-20, between the sample's transfers.
    static let time = 1_795_118_000

    static let receipts: @Sendable (String) -> [PlanReceipt] = { wallet in
        [PlanReceipt(words: "put 50 usdc to work on morpho", line: "Lend 50 USDC on Morpho", app: "morpho", wallet: wallet,
                     hashes: [hash], date: Date(timeIntervalSince1970: TimeInterval(time)))]
    }

    /// What the demo adds to the sample wallet on Base: more USDC (so the amount shows its
    /// rounding down) and some WETH.
    static let usdc = "120.537"
    static let weth = "0.05"
}
#endif
