import Foundation
import Observation

// Squad ios-plan, lane moves. What the screens ask: the moves for a holding and for an
// app, and the finished plans for the activity list. It READS: the wallet's view (the
// Wallet tab's own store), the recipes' offers, and, through a recipe, whether the wallet
// has something to take back from an app. Nothing here signs or sends.

@MainActor @Observable
final class MovesStore {
    /// The app's one. A Debug build with `-movesDemo YES` gets the demo's offers, position
    /// and receipt (`MovesDemo`), and talks to nothing.
    static let shared: MovesStore = {
        #if DEBUG
        if MovesDemo.on {
            return MovesStore(offers: MovesDemo.offers, positions: { _, _ in MovesDemo.positions }, receipts: MovesDemo.receipts)
        }
        // A stand-in wallet talks to nothing and has a made-up address, so nothing is asked
        // for it. Unless the launch gave it a position (`-planPosition`, lane lend): then the
        // recipe is asked, and it answers a stand-in itself, from no network.
        if Features.walletStandIn != nil, UserDefaults.standard.string(forKey: "planPosition") == nil {
            return MovesStore(positions: { _, _ in [] })
        }
        #endif
        return MovesStore()
    }()

    /// What the phone can do itself. Read once: the recipes are compiled in.
    let offers: [PlanOffer]
    /// What the wallet in `wallet` can take back from apps.
    private(set) var positions: [MovesPosition] = []
    private(set) var wallet: String?

    /// The app's one read of the wallet (`WalletStore.forApp`), so the prompt's strip can
    /// lead with a move without being handed the wallet. Weak: the app owns it.
    @ObservationIgnored weak var walletStore: WalletStore?

    /// A read newer than this is not repeated.
    static let restFor: TimeInterval = 30

    @ObservationIgnored private let readPositions: @Sendable (String, [PlanOffer]) async -> [MovesPosition]
    @ObservationIgnored private let readReceipts: @Sendable (String) -> [PlanReceipt]
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var read: Date?

    init(offers: [PlanOffer] = PlanRecipes.offers,
         positions: @escaping @Sendable (String, [PlanOffer]) async -> [MovesPosition] = { wallet, offers in
             await MovesPositions.read(wallet: wallet, offers: offers)
         },
         receipts: @escaping @Sendable (String) -> [PlanReceipt] = { PlanLedger.receipts(for: $0) },
         now: @escaping () -> Date = Date.init) {
        self.offers = offers
        self.readPositions = positions
        self.readReceipts = receipts
        self.now = now
    }

    /// Reads what the wallet has in the apps a recipe can take back from. With no such
    /// recipe nothing is read at all. Called by the Apps screens only, when a person opens
    /// or pulls them: each read shows the wallet's address to the Base nodes (security N10),
    /// so it is not made from the Wallet tab at rest.
    func load(_ address: String, fresh: Bool = false) async {
        if wallet?.lowercased() != address.lowercased() {
            // Another wallet: never one wallet's position under another's address.
            positions = []
            read = nil
            wallet = address
        } else if !fresh, let read, now().timeIntervalSince(read) < Self.restFor {
            return
        }
        guard offers.contains(where: { $0.verb == .withdraw }) else { return }
        let found = await readPositions(address, offers)
        guard wallet?.lowercased() == address.lowercased() else { return }
        positions = found
        read = now()
    }

    /// What this wallet can take back from apps. Another wallet's is never given.
    func positions(for address: String?) -> [MovesPosition] {
        guard let address, wallet?.lowercased() == address.lowercased() else { return [] }
        return positions
    }

    /// The moves for one holding's page.
    func moves(forHolding id: String, in view: WalletView?, address: String?) -> [Move] {
        guard !offers.isEmpty, let view, let holding = Moves.holdings(in: view).first(where: { $0.id == id }) else { return [] }
        return Moves.forHolding(holding, offers: offers)
    }

    /// The moves for one app's page.
    func moves(forApp app: String, in view: WalletView?, address: String?) -> [Move] {
        guard !offers.isEmpty else { return [] }
        // Holdings only from the view of THIS wallet.
        let holdings = view.flatMap { $0.address.lowercased() == address?.lowercased() ? Moves.holdings(in: $0) : nil } ?? []
        return Moves.forApp(app, holdings: holdings, positions: positions(for: address), offers: offers)
    }

    /// The moves that lead an app's sentences in the prompt's strip: for the wallet the
    /// app is reading now. Nothing until that wallet has been read.
    func moves(leading app: String) -> [Move] {
        guard let view = walletStore?.view else { return [] }
        return moves(forApp: app, in: view, address: view.address)
    }

    /// Apps this wallet has money in that are switched off: the Apps screen lists them too.
    func appsHeld(for address: String?, on: [WalletApp]) -> [WalletApp] {
        Moves.appsHeld(positions(for: address), on: on, offers: offers)
    }

    /// The finished plans of one wallet, for its activity.
    func receipts(for address: String) -> [PlanReceipt] { readReceipts(address) }
}

/// Whether a wallet has something in an app, asked of the recipe that can take it back
/// (`PlanRecipe.facts`): a fact read from Base, never the site's word for it.
enum MovesPositions {
    static func read(wallet: String, offers: [PlanOffer],
                     recipe: @Sendable (PlanWish) -> (any PlanRecipe)? = { PlanRecipes.recipe(for: $0) },
                     chain: PlanChainReading = PlanChain.live) async -> [MovesPosition] {
        guard let wallet = StrictASCII.address(wallet) else { return [] }
        var out: [MovesPosition] = []
        for offer in offers where offer.verb == .withdraw {
            for token in offer.tokens {
                let wish = PlanWords.wish(.withdraw, app: offer.app, token: token, amount: .all)
                guard let recipe = recipe(wish), let facts = try? await recipe.facts(for: wish, wallet: wallet, chain: chain) else { continue }
                if has(facts, app: offer.app, token: token) { out.append(MovesPosition(app: offer.app, token: token)) }
            }
        }
        return out
    }

    /// Is anything of `token` in `app` to take back? The recipe's own answer for its own
    /// pick of market (`market: nil`), in atoms. A recipe's other keys (shares, liquidity)
    /// are not a position.
    static func has(_ facts: PlanFacts, app: String, token: String) -> Bool {
        (facts.positions[PlanFacts.positionKey(app: app, market: nil, token: token)] ?? 0) > 0
    }
}
