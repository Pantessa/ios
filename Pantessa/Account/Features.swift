import Foundation

/// There is ONE app: every build, Debug and Release, has the wallet, Ask, Apps and Reach,
/// always on. Nothing here hides a screen. The one decision left is which wallet client
/// a launch may start, so that a simulator (agents, screenshots, every test) never starts
/// the real one by accident.
enum Features {
    /// May this launch start the real wallet client (Privy)? A Release build: always. A Debug
    /// build on a real iPhone: always. A Debug build in a simulator: only when launched
    /// with `-wallet YES` (the founder's scheme passes it). `AppWallet.shared` reads this,
    /// and answers `.switchedOff` before anything from Privy is made when it is false.
    static var realWalletClient: Bool {
        #if DEBUG && targetEnvironment(simulator)
        return UserDefaults.standard.object(forKey: "wallet") != nil && UserDefaults.standard.bool(forKey: "wallet")
        #else
        return true
        #endif
    }

    #if DEBUG
    /// The stand-in wallet this launch runs on (`PreviewWalletBackend`: it talks to nothing),
    /// or nil for the real client. `RootView.makeWalletSignIn()` is its one reader.
    static var walletStandIn: String? {
        walletStandIn(preview: DebugLaunch.walletPreview, realClient: realWalletClient)
    }

    /// `-walletPreview ready|mfa|signedout` picks a stand-in, in a simulator and on an
    /// iPhone. Without it: the real client where one may start, else the signed-out stand-in
    /// (a simulator launched with no `-wallet YES`). `-wallet NO` hides nothing.
    static func walletStandIn(preview: String?, realClient: Bool) -> String? {
        preview ?? (realClient ? nil : "signedout")
    }
    #endif
}
