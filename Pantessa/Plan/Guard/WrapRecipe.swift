import Foundation

// Squad ios-plan, lane guard. SEAT: foundation left it empty; lane guard fills it in.
// Wrap ETH to WETH and unwrap it, on the WETH contract on Base (`PinnedBase.weth`).

struct WrapRecipe: PlanRecipe {
    var offers: [PlanOffer] { [] }
    func facts(for wish: PlanWish, wallet: String, chain: PlanChainReading) async throws -> PlanFacts { PlanFacts() }
    func plan(for wish: PlanWish, wallet: String, facts: PlanFacts) throws -> Plan { throw PlanRefusal.notBuilt }
    func reading(of tx: EvmTx, wallet: String) -> PlanReading? { nil }
    func wish(in tx: EvmTx, wallet: String) -> PlanWish? { nil }
}
