import Foundation

/// The switches for work that is not ready to ship. Everything that can sign
/// or send sits behind `wallet`. In a Release build it is the constant `false`,
/// so nothing behind it is reachable there. In Debug it is off in a simulator
/// and on, by default, on a real iPhone.
enum Features {
    #if DEBUG
    /// The About screen's "Wallet (in development)" toggle writes this key.
    static let walletKey = "features.wallet"

    /// What the switch is when nobody has set it. A Debug build on a real iPhone is
    /// the founder's own test build, so the wallet is on there with no flag. In a
    /// simulator (agents, screenshots, every test) it stays off, so no run there
    /// creates a Coinbase client unless it asks to.
    static var walletDefault: Bool {
        #if targetEnvironment(simulator)
        false
        #else
        true
        #endif
    }

    /// The launch argument `-wallet YES|NO` wins for that launch; then the debug
    /// toggle in About; then `walletDefault`.
    static var wallet: Bool {
        wallet(in: .standard, fallback: walletDefault)
    }

    static func wallet(in defaults: UserDefaults, fallback: Bool) -> Bool {
        if defaults.object(forKey: "wallet") != nil { return defaults.bool(forKey: "wallet") }
        if defaults.object(forKey: walletKey) != nil { return defaults.bool(forKey: walletKey) }
        return fallback
    }

    static func setWallet(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: walletKey)
    }
    #else
    static let wallet = false
    #endif
}
