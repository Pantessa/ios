import Foundation

// Squad ios-plan (2026-12-15), foundation.
//
// One object for anything that moves money through an app: a PLAN.
//
//   a WISH   what the person asked, in the phone's own shape. Nothing is built yet.
//   a PLAN   the wish built into steps BY THE PHONE, each step read back by the phone.
//   a RUN    one confirmation (Face ID), then every step in order, each checked again.
//   a RECEIPT the words that started it and what was sent.
//
// The rule that makes it safe: THE PHONE BUILDS WHAT IT SIGNS. A recipe compiled into the
// app builds each transaction from the wish and the phone's own pinned addresses, then
// reads its own bytes back. A transaction the site built is never signed here: at most it
// is read into a wish (`PlanRecipe.wish(in:)`), and the phone builds its own from that.

/// What the person asked to do, before anything is built.
///
/// Made by the phone's own reader from typed words (lane say), by a row the phone composed
/// from what the wallet holds (lane moves), or read out of the site's answer through a
/// recipe (lane talk). Never taken from a link, an intent or any words from outside.
struct PlanWish: Equatable, Hashable, Sendable {
    enum Verb: String, Sendable, CaseIterable {
        /// Money leaves the wallet into an app, to earn.
        case supply
        /// Money comes back from an app to the wallet.
        case withdraw
        /// ETH to WETH.
        case wrap
        /// WETH to ETH.
        case unwrap
        /// A Base name (name.base.eth), paid for in ETH. `market` is the label, `amount`
        /// the whole years (added 2026-12-16, `NameRecipe`).
        case register
    }

    enum Amount: Equatable, Hashable, Sendable {
        /// Plain ASCII digits in the token's own units, as typed: "50", "0.004".
        case exact(String)
        /// Everything: all the wallet has of the token (supply, wrap, unwrap), or all it
        /// has in the app (withdraw). The recipe turns it into a number from the chain.
        case all
    }

    var verb: Verb
    /// Which app. An `AppCatalog` id ("morpho"), or `PlanWish.wrapped` for wrap and unwrap.
    var app: String
    /// The token the amount is in: "USDC", "ETH", "WETH". Uppercase.
    var token: String
    var amount: Amount
    /// Which market or vault inside the app, in the recipe's own ids. Nil: the recipe's
    /// own pick for this token.
    var market: String? = nil
    /// The sentence shown on the card and kept on the receipt. The person's own words when
    /// they typed them; the phone's composed sentence otherwise. Never the site's text.
    var words: String
    /// Base only in this run.
    var chainId: Int = WalletChain.base

    /// The `app` of a wrap or an unwrap: no company's app, the WETH contract itself.
    static let wrapped = "weth"
}

/// An amount of one token, somewhere.
struct PlanMoney: Equatable, Hashable, Sendable {
    /// "USDC"
    let symbol: String
    /// For a person: "50", "0.004". Rounded down, never overstated.
    let human: String
    /// The same amount in the token's smallest unit, plain digits.
    let atoms: String
    /// Where it is when it is not in the wallet: "in Morpho". Nil: in the wallet.
    var place: String? = nil

    /// "50 USDC", "50 USDC in Morpho"
    var line: String { "\(human) \(symbol)" + (place.map { " \($0)" } ?? "") }
}

/// What the phone read back out of ONE transaction it built. The card shows this, the
/// confirmation is bound to it, and the door reads the transaction again before each send.
struct PlanReading: Equatable, Hashable, Sendable {
    /// `swap`: ETH for a token the plan is short of, on Uniswap, in front of the steps
    /// the wish asked for (`FundRecipe`). Never the thing a wish asks for by itself.
    enum Kind: String, Sendable { case approve, supply, withdraw, wrap, unwrap, register, swap }
    let kind: Kind
    /// What leaves the wallet in this step. Nil for an approval (nothing moves yet).
    let leaves: PlanMoney?
    /// What the wallet has afterwards because of this step. Nil for an approval.
    let arrives: PlanMoney?
    /// The contract the transaction is sent to: lowercase, one of the phone's own pins.
    let contract: String
    /// The phone's own name for it: "Morpho on Base", "the WETH contract on Base".
    let contractName: String
    /// One plain line per check that passed, in the order a person cares:
    /// "Goes to Morpho on Base", "Only your wallet can take it back",
    /// "The approval is for exactly 50 USDC".
    let checks: [String]
}

/// One transaction of a plan: built by a recipe, read back by the same recipe.
struct PlanStep: Equatable, Sendable, Identifiable {
    /// 0, 1, 2 in the order they are sent.
    let id: Int
    /// The app this step goes through (`PlanWish.app`), for its tile.
    let app: String
    /// "Let Morpho take 50 USDC", "Lend 50 USDC"
    let title: String
    let tx: EvmTx
    let reading: PlanReading
}

/// A wish, built and read back. Everything on the card comes from here.
struct Plan: Equatable, Sendable {
    let wish: PlanWish
    /// The wallet that will sign: lowercase `0x` + 40 hex.
    let wallet: String
    let steps: [PlanStep]
    /// "Lend 50 USDC on Morpho". The card's one display line and what Face ID says.
    let line: String
    /// The plan as a whole: what leaves the wallet and what it has afterwards.
    let leaves: PlanMoney
    let arrives: PlanMoney

    /// Every byte that would be signed, in order, as one hash. The confirmation is bound
    /// to this: a plan that changed in any step after Face ID is a different plan.
    var digest: String {
        var text = wallet.lowercased()
        for step in steps {
            text += "|\(step.id)|\(step.tx.chainId)|\(step.tx.to.lowercased())|\(step.tx.value ?? "0")|\((step.tx.data ?? "0x").lowercased())"
        }
        return Keccak256.hex(Array(text.utf8))
    }
}

/// Why a plan was not made, or a step not signed. `code` is for tests and the lane files;
/// `sentence` is for a person: plain words, what is wrong and what to do.
struct PlanRefusal: Error, Equatable, Hashable, Sendable {
    let code: String
    let sentence: String

    /// No recipe in this version of the app takes the wish.
    static let noRecipe = PlanRefusal(code: "no-recipe", sentence: "This version of the app cannot do that itself yet.")
    /// The seat is still empty (foundation stub). No lane should ship this.
    static let notBuilt = PlanRefusal(code: "not-built", sentence: "This is not built yet.")
    static let noWallet = PlanRefusal(code: "no-wallet", sentence: "Log in to your wallet first.")
    static let offline = PlanRefusal(code: "offline", sentence: "The app could not read your wallet on Base just now. Check your connection, then try again.")
}

/// What the chain says now that a recipe needs to build a plan. Read by the recipe
/// (`PlanRecipe.facts`), passed back into `PlanRecipe.plan`. Amounts are atoms.
struct PlanFacts: Equatable, Sendable {
    /// Wei in the wallet (pays the network fee).
    var eth: Decimal = 0
    /// In the wallet, by token symbol.
    var balances: [String: Decimal] = [:]
    /// What a spender may already take: key `PlanFacts.allowanceKey(token:spender:)`.
    var allowances: [String: Decimal] = [:]
    /// What the wallet can take back from an app: key `PlanFacts.positionKey(app:market:token:)`.
    var positions: [String: Decimal] = [:]

    static func allowanceKey(token: String, spender: String) -> String { "\(token.uppercased())>\(spender.lowercased())" }
    static func positionKey(app: String, market: String?, token: String) -> String { "\(app):\(market ?? "-"):\(token.uppercased())" }
}

/// How far a run has got. One value at a time; the card draws exactly this.
enum PlanPhase: Equatable, Sendable {
    /// Built and read back. Waiting for the person.
    case ready
    /// Face ID (or the passcode) is on screen.
    case confirming
    /// Step `step` is in hand.
    case working(step: Int, PlanWork)
    case done(PlanReceipt)
    case failed(PlanFailure)
}

enum PlanWork: String, Equatable, Sendable {
    /// Reading the chain and checking the step again.
    case checking
    /// Handed to the wallet to sign and send.
    case sending
    /// Sent. Waiting for Base to include it.
    case waiting
}

/// What a finished plan leaves behind. Kept on the phone (`PlanLedger`), shown on the card
/// when it is done and in the wallet's activity.
struct PlanReceipt: Codable, Equatable, Sendable, Identifiable {
    var id: String { hashes.first ?? "\(date.timeIntervalSince1970)" }
    /// `PlanWish.words`
    let words: String
    /// `Plan.line`
    let line: String
    let app: String
    let wallet: String
    /// One transaction hash per step, in order.
    let hashes: [String]
    let date: Date
}

/// A run that stopped. Two sentences, as on the trade sheet: what happened, and where the
/// money is now.
struct PlanFailure: Equatable, Sendable {
    /// The step it stopped on.
    let step: Int
    let sentence: String
    /// "Nothing was sent." / "The approval went through and nothing else was sent. …"
    let money: String
    /// The hashes of the steps that did go through.
    var hashes: [String] = []
    /// May the person press sign again on this same card?
    var canRetry: Bool = false
}
