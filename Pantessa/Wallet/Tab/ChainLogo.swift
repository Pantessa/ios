import SwiftUI

// Wallet tab (2026-12-01): the mark of the chain a balance is on. The art is the
// site's own set (website components/chain-marks.tsx), kept as vector files in
// `Assets.xcassets/Chains`. Each mark belongs to its chain's owner (see NOTICE);
// it is shown small, beside the chain's name, only to say where a balance is.

enum ChainArt {
    /// The asset for a chain id, or nil for a chain the app has no mark for.
    static func asset(_ chainId: Int) -> String? {
        switch chainId {
        case 1: return "chain-ethereum"
        case 8453: return "chain-base"
        case 42161: return "chain-arbitrum"
        case 10: return "chain-optimism"
        case 4663: return "chain-robinhood"
        case 5042: return "chain-arc"
        default: return nil
        }
    }
}

/// A chain's mark at `size` points. A chain with no mark shows a quiet tile, so
/// rows stay aligned and nothing is guessed.
struct ChainLogo: View {
    let chainId: Int
    var size: CGFloat = 14

    var body: some View {
        Group {
            if let asset = ChainArt.asset(chainId) {
                Image(asset)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            } else {
                Circle().fill(Palette.tileDim)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
