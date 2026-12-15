import Foundation

// Squad ios-plan, lane guard. SEAT: foundation left it empty; lane guard fills it in.
// The live reads of Base a recipe asks for. `PlanChain.live` is what the card passes.

struct PlanChain: PlanChainReading {
    static let live = PlanChain()

    func ethBalance(_ owner: String) async throws -> Decimal { throw PlanRefusal.notBuilt }
    func balance(token: String, owner: String) async throws -> Decimal { throw PlanRefusal.notBuilt }
    func allowance(token: String, owner: String, spender: String) async throws -> Decimal { throw PlanRefusal.notBuilt }
    func call(to: String, data: String) async throws -> String { throw PlanRefusal.notBuilt }
}
