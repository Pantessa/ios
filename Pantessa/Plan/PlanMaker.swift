import Foundation

// Squad ios-plan (2026-12-15), foundation. FROZEN: only the coordinator edits this file.
//
// The seats: what a recipe is, what reads the chain for it, the list of recipes, and the
// one function that turns a wish into a plan.

/// One thing a recipe can do: a verb, through one app, for these tokens.
struct PlanOffer: Equatable, Hashable, Sendable {
    let verb: PlanWish.Verb
    let app: String
    /// Uppercase symbols.
    let tokens: [String]

    func takes(_ wish: PlanWish) -> Bool {
        wish.verb == verb && wish.app == app && tokens.contains(wish.token.uppercased()) && wish.chainId == WalletChain.base
    }
}

/// Reads of Base a recipe needs. The live one is `PlanChain` (lane guard); tests pass a fake.
/// Every answer is a plain fact about the chain: nothing here signs or sends.
protocol PlanChainReading: Sendable {
    /// Wei.
    func ethBalance(_ owner: String) async throws -> Decimal
    /// Atoms of an ERC-20.
    func balance(token: String, owner: String) async throws -> Decimal
    /// Atoms `spender` may take of `owner`'s token.
    func allowance(token: String, owner: String, spender: String) async throws -> Decimal
    /// `eth_call` with no `from`: the returned bytes as `0x` hex.
    func call(to: String, data: String) async throws -> String
}

/// An app action the phone can build and check by itself. One per app (or per contract).
///
/// The contract of a recipe, which the security lane reads first:
/// - every address it uses is compiled in (its own pins), never taken from a server;
/// - `plan` BUILDS each transaction, then reads it back with `reading(of:wallet:)`, and
///   refuses (`PlanRefusal`) if the read-back is not what the wish said;
/// - `reading(of:wallet:)` is pure and strict: one byte it does not understand and the
///   answer is nil. It is what the door runs again before every send;
/// - an approval is for exactly the amount of the step after it, to the recipe's own
///   pinned spender, and is left out when the chain already allows enough.
protocol PlanRecipe: Sendable {
    /// What it can do. `PlanMaker` picks the recipe whose offer takes a wish.
    var offers: [PlanOffer] { get }

    /// Read what the chain says now for this wish (balances, allowance, position).
    func facts(for wish: PlanWish, wallet: String, chain: PlanChainReading) async throws -> PlanFacts

    /// Build the steps and read each back. Pure. Throws `PlanRefusal`.
    func plan(for wish: PlanWish, wallet: String, facts: PlanFacts) throws -> Plan

    /// Read one transaction as this recipe's own. Pure. Nil: not this recipe's, or not
    /// exactly the shape it builds. The door (`SendGuard`) runs this before every send.
    func reading(of tx: EvmTx, wallet: String) -> PlanReading?

    /// Read a transaction somebody else built (the site's answer) as a WISH. Pure. Nil:
    /// not this recipe's. The transaction itself is never signed: the phone builds its own
    /// from the wish. An approval reads as nil (the phone decides its own approvals).
    func wish(in tx: EvmTx, wallet: String) -> PlanWish?

    /// What the wish earns a year, as a fraction (0.041), when the recipe can read it from
    /// the chain itself. Nil: not known, and nothing is shown.
    func rate(for wish: PlanWish, chain: PlanChainReading) async -> Double?
}

extension PlanRecipe {
    func takes(_ wish: PlanWish) -> Bool { offers.contains { $0.takes(wish) } }
    func rate(for wish: PlanWish, chain: PlanChainReading) async -> Double? { nil }
}

/// Every recipe in this version of the app. FROZEN list: a lane fills in its own recipe's
/// file and never edits this one.
enum PlanRecipes {
    static let all: [any PlanRecipe] = [
        WrapRecipe(),   // lane guard:  Plan/Guard/WrapRecipe.swift
        MorphoRecipe(), // lane lend:   Plan/Recipes/MorphoRecipe.swift
        NameRecipe(),   // 2026-12-16:  Plan/Recipes/NameRecipe.swift
    ]

    static func recipe(for wish: PlanWish) -> (any PlanRecipe)? { all.first { $0.takes(wish) } }

    /// Every offer of every recipe: what the phone can do itself.
    static var offers: [PlanOffer] { all.flatMap(\.offers) }

    /// The door's read: the one recipe that reads this transaction as its own.
    /// Nil when none does, or when two do (which would be a bug, and is refused).
    static func reading(of tx: EvmTx, wallet: String) -> PlanReading? {
        let readings = all.compactMap { $0.reading(of: tx, wallet: wallet) }
        return readings.count == 1 ? readings[0] : nil
    }

    /// A transaction somebody else built, as a wish. Nil unless exactly one recipe reads it.
    static func wish(in tx: EvmTx, wallet: String) -> PlanWish? {
        let wishes = all.compactMap { $0.wish(in: tx, wallet: wallet) }
        return wishes.count == 1 ? wishes[0] : nil
    }

    /// The same wish through every other app that can do it (same verb, token and amount).
    /// For a card that lets a person choose where the money goes.
    static func alternatives(to wish: PlanWish) -> [PlanWish] {
        offers.compactMap { offer in
            guard offer.verb == wish.verb, offer.app != wish.app, offer.tokens.contains(wish.token.uppercased()) else { return nil }
            var other = wish
            other.app = offer.app
            other.market = nil
            return other
        }
    }
}

/// A wish into a plan. The one way a plan is made.
enum PlanMaker {
    static func make(_ wish: PlanWish, wallet: String?, chain: PlanChainReading) async -> Result<Plan, PlanRefusal> {
        guard let wallet = StrictASCII.address(wallet) else { return .failure(.noWallet) }
        guard let recipe = PlanRecipes.recipe(for: wish) else { return .failure(.noRecipe) }
        do {
            let facts = try await recipe.facts(for: wish, wallet: wallet, chain: chain)
            let plan = try recipe.plan(for: wish, wallet: wallet, facts: facts)
            // The maker's own floor, whatever a recipe did: a plan has steps, every step is
            // on Base, and every step reads back through the registry as what the plan says.
            guard !plan.steps.isEmpty, plan.wallet == wallet else { return .failure(.noRecipe) }
            for step in plan.steps {
                guard step.tx.chainId == WalletChain.base,
                      PlanRecipes.reading(of: step.tx, wallet: wallet) == step.reading
                else { return .failure(PlanRefusal(code: "read-back", sentence: "The app built a step that did not read back as what you asked, so it will not sign it.")) }
            }
            return .success(plan)
        } catch let refusal as PlanRefusal {
            return .failure(refusal)
        } catch {
            return .failure(.offline)
        }
    }
}
