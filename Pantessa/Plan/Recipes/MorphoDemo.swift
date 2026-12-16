#if DEBUG
import Foundation

// Squad ios-plan (2026-12-15), lane lend. Debug builds only: absent from Release.
//
// A stand-in wallet (`Features.walletStandIn`) talks to nothing, so it has nothing in
// Morpho. To see a withdraw in a simulator, launch with
//
//   -planPosition sample
//
// and the stand-in has 50.25 USDC in the pinned USDC market. Nothing is read from the
// chain for a stand-in and nothing here is ever signed with a real key.

enum MorphoDemo {
    /// `-planPosition sample`
    static var argument: String? { UserDefaults.standard.string(forKey: "planPosition")?.lowercased() }

    /// The sample position, in atoms of USDC: 50.25.
    static let sampleAtoms: Decimal = 50_250_000

    /// What each pinned market held when the pins were read (2026-12-15), so the stand-in's
    /// numbers have the shape of real ones: supplied, supply shares, lent out, borrow
    /// shares, last update, fee.
    private static let totals: [String: [String]] = [
        "USDC": ["1083257298670726", "968555827242816631433", "980564753423238", "864470795882747604776", "1797361760", "0"],
        "WETH": ["3924071952986812548762", "3723780003494726678398912161", "3507766279775338646181", "3305673067933169035639520049", "1797361738", "0"],
    ]

    /// What each market earned a year when the pins were read, for the stand-in's card:
    /// 5.2% for USDC, 1.84% for WETH. A sample, as the stand-in's balances are.
    static func rate(_ market: MorphoMarket) -> Double? {
        ["USDC": 0.052, "WETH": 0.0184][market.token]
    }

    /// The stand-in's position in a market: the sample in the USDC market when asked for,
    /// nothing otherwise.
    static func state(_ market: MorphoMarket, argument: String?) -> MorphoState {
        let totals = (self.totals[market.token] ?? ["1", "1000000", "0", "0", "1", "0"])
            .map { Atoms.parse($0).flatMap { MorphoWide(atoms: $0) } ?? .zero }
        var state = MorphoState(supplyShares: .zero, totals: totals)
        if argument == "sample", market.token == "USDC", let assets = MorphoWide(atoms: sampleAtoms) {
            // The fewest shares worth the whole sample, as a withdraw of assets counts them.
            state.supplyShares = MorphoShares.toSharesUp(assets, totalAssets: state.totalSupplyAssets, totalShares: state.totalSupplyShares)
        }
        return state
    }
}
#endif
