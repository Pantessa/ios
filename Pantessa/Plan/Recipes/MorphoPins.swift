import Foundation

// Squad ios-plan (2026-12-15), lane lend. The Morpho the phone trusts on Base, compiled in.
//
// Morpho Blue is ONE contract (the singleton). A market inside it is a tuple
// (loanToken, collateralToken, oracle, irm, lltv); its id is the keccak256 of the tuple's
// ABI encoding. The id never appears in a transaction: the tuple does, all five words.
//
// The site picks its market at run time ("the deepest curated market whose loan asset is
// the token", website lib/morpho-supply.ts `pickLendMarket`). The phone does not take a
// market from a server: it pins one per token, here, and builds only into these.
//
// Every pin was proved two ways on 2026-12-15:
//   (a) `idToMarketParams(id)` read with eth_call from two public Base nodes
//       (mainnet.base.org and base-rpc.publicnode.com) returned exactly this tuple;
//   (b) keccak256 of the ABI-encoded tuple equals the id. `PlanMorphoTests` does (b) again
//       with the app's own `Keccak256` on every run, so a typo here cannot ship.

/// One Morpho market the phone lends into.
struct MorphoMarket: Equatable, Sendable {
    /// `0x` + 64 hex, lowercase. keccak256(abi.encode(tuple)).
    let id: String
    /// The loan asset as the phone writes it: "USDC".
    let token: String
    let decimals: Int
    let loanToken: String
    /// What borrowers put up: "cbBTC".
    let collateral: String
    let collateralToken: String
    let oracle: String
    let irm: String
    /// Liquidation loan-to-value, 18 decimals, plain digits.
    let lltv: String
    /// The phone's own words for the market.
    let label: String
    /// Where the pick came from, and the day it was read.
    let source: String
    let read: String

    /// The tuple as it sits in calldata: five 32-byte words, lowercase, no prefix.
    var words: [String]? {
        guard let loan = PlanABI.word(address: loanToken),
              let collateral = PlanABI.word(address: collateralToken),
              let oracle = PlanABI.word(address: oracle),
              let irm = PlanABI.word(address: irm),
              let lltv = Atoms.parse(lltv).flatMap({ PlanABI.word(uint: $0) })
        else { return nil }
        return [loan, collateral, oracle, irm, lltv]
    }

    /// The id worked out from the tuple with the app's own Keccak-256. Equal to `id` for a
    /// pin that is written correctly.
    var computedId: String? {
        guard let words, let bytes = MorphoWide.bytes(hex: words.joined()) else { return nil }
        return "0x" + Keccak256.hex(bytes)
    }

    /// The id as one calldata word.
    var idWord: String { String(id.dropFirst(2)) }
}

enum MorphoPins {
    /// `PlanWish.app`.
    static let app = "morpho"
    static let name = "Morpho on Base"
    /// Where money is when it is lent: `PlanMoney.place`.
    static let place = "in Morpho"

    /// Morpho Blue. The same address on Ethereum and Base (website lib/morpho-supply.ts:587,
    /// `MORPHO_SINGLETON`). Every supply and withdraw goes here; every approval names it.
    static let singleton = "0xbbbbbbbbbb9cc5e90e3b3af64bdaf62c37eeffcb"

    // Selectors. Each is the first four bytes of keccak256 of the signature beside it;
    // `PlanMorphoTests` derives every one again with `Keccak256` and checks the first two
    // against the site's pins (`MORPHO_OP_SELECTORS`: lend a99aad89, withdraw 5c2bea49).
    static let supplySignature = "supply((address,address,address,address,uint256),uint256,uint256,address,bytes)"
    static let supplySelector = "a99aad89"
    static let withdrawSignature = "withdraw((address,address,address,address,uint256),uint256,uint256,address,address)"
    static let withdrawSelector = "5c2bea49"
    // Reads.
    static let positionSignature = "position(bytes32,address)"
    static let positionSelector = "93c52062"
    static let marketSignature = "market(bytes32)"
    static let marketSelector = "5c60e39a"
    static let idToMarketParamsSignature = "idToMarketParams(bytes32)"
    static let idToMarketParamsSelector = "2c3c9157"
    /// On the market's own rate model (`MorphoMarket.irm`), not on the singleton.
    static let borrowRateViewSignature = "borrowRateView((address,address,address,address,uint256),(uint128,uint128,uint128,uint128,uint128,uint128))"
    static let borrowRateViewSelector = "8c00bf6b"

    /// Morpho's AdaptiveCurveIrm on Base. Both pinned markets use it.
    static let adaptiveCurveIrm = "0x46415998764c29ab2a25cbea6254146d50d22687"

    /// USDC, backed by cbBTC, 86%. The market the site picks for USDC on Base today: the
    /// first curated USDC row of its Morpho agent's `markets` answer (sorted by size),
    /// 1.08 billion dollars supplied when read.
    static let usdc = MorphoMarket(
        id: "0x9103c3b4e834476c9a62ea009ba2c884ee42e94e6e314a26f04d312434191836",
        token: "USDC",
        decimals: 6,
        loanToken: PinnedBase.usdc,
        collateral: "cbBTC",
        collateralToken: PinnedBase.cbbtc,
        oracle: "0x663becd10dae6c4a3dcd89f1d76c1174199639b9",
        irm: adaptiveCurveIrm,
        lltv: "860000000000000000",
        label: "USDC, backed by cbBTC",
        source: "the site's Morpho agent, `markets` for Base: first curated row whose loan asset is USDC; tuple from idToMarketParams on Base",
        read: "2026-12-15"
    )

    /// WETH, backed by cbETH, 94.5%. The first curated WETH row of the same answer,
    /// 5.5 million dollars supplied when read.
    static let weth = MorphoMarket(
        id: "0x84662b4f95b85d6b082b68d32cf71bb565b3f22f216a65509cc2ede7dccdfe8c",
        token: "WETH",
        decimals: 18,
        loanToken: PinnedBase.weth,
        collateral: "cbETH",
        collateralToken: "0x2ae3f1ec7f1f5012cfeab0185bfc7aa3cf0dec22",
        oracle: "0xb03855ad5afd6b8db8091dd5551cac4ed621d9e6",
        irm: adaptiveCurveIrm,
        lltv: "945000000000000000",
        label: "WETH, backed by cbETH",
        source: "the site's Morpho agent, `markets` for Base: first curated row whose loan asset is WETH; tuple from idToMarketParams on Base",
        read: "2026-12-15"
    )

    /// One market per token. The order is the order the phone offers them in.
    static let markets: [MorphoMarket] = [usdc, weth]

    static var tokens: [String] { markets.map(\.token) }

    /// The phone's pick for a token.
    static func market(token: String) -> MorphoMarket? {
        let symbol = token.uppercased()
        return markets.first { $0.token == symbol }
    }

    static func market(id: String?) -> MorphoMarket? {
        guard let id = id?.lowercased() else { return nil }
        return markets.first { $0.id == id }
    }

    /// The pinned market whose tuple is exactly these five calldata words.
    static func market(words: [String]) -> MorphoMarket? {
        markets.first { $0.words == words }
    }

    /// The first four bytes of keccak256 of a signature, as 8 hex.
    static func selector(of signature: String) -> String {
        String(Keccak256.hex(Array(signature.utf8)).prefix(8))
    }

    /// Atoms as a person writes them, exact: no rounding unless `places` cuts it (down).
    /// "50", "0.004", "50.25".
    static func human(_ atoms: Decimal, decimals: Int, places: Int? = nil) -> String {
        guard var digits = PlanABI.digits(atoms) else { return "0" }
        if digits.utf8.count <= decimals { digits = String(repeating: "0", count: decimals - digits.utf8.count + 1) + digits }
        let whole = String(digits.dropLast(decimals))
        var fraction = String(digits.suffix(decimals))
        if let places, fraction.utf8.count > places { fraction = String(fraction.prefix(places)) }
        while fraction.hasSuffix("0") { fraction.removeLast() }
        return fraction.isEmpty ? whole : whole + "." + fraction
    }
}
