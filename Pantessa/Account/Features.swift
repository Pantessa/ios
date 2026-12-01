import Foundation

/// The switches for work that is not ready to ship. Everything that can sign
/// or send sits behind `wallet`, and `wallet` is OFF: in a Release build it is
/// the constant `false`, so nothing behind it is reachable there.
enum Features {
    #if DEBUG
    /// The About screen's "Wallet (in development)" toggle writes this key.
    static let walletKey = "features.wallet"

    /// On only with the launch argument `-wallet YES`, or the debug toggle in About.
    static var wallet: Bool {
        let defaults = UserDefaults.standard
        return defaults.bool(forKey: "wallet") || defaults.bool(forKey: walletKey)
    }

    static func setWallet(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: walletKey)
    }
    #else
    static let wallet = false
    #endif
}
