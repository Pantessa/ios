import Foundation

// Squad ios-plan, lane lend. SEAT: foundation left it empty; lane lend fills it in.
// Lend on Morpho on Base and take it back, in the markets the phone pins itself.

struct MorphoRecipe: PlanRecipe {
    var offers: [PlanOffer] { [] }
    func facts(for wish: PlanWish, wallet: String, chain: PlanChainReading) async throws -> PlanFacts { PlanFacts() }
    func plan(for wish: PlanWish, wallet: String, facts: PlanFacts) throws -> Plan { throw PlanRefusal.notBuilt }
    func reading(of tx: EvmTx, wallet: String) -> PlanReading? { nil }
    func wish(in tx: EvmTx, wallet: String) -> PlanWish? { nil }
}
