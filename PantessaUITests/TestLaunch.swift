import XCTest

extension XCUIApplication {
    /// Arguments every UI test launches with, so a launch is the same every time:
    /// no first-run onboarding (the tile picker) and no launch mosaic over the
    /// first screen. Debug builds only read them (`DebugLaunch.swift`, `LaunchMosaic.swift`).
    static let testArguments = ["-onboarding", "off", "-skipLaunch", "YES"]

    /// Launches the app for a UI test: the shared arguments, then the test's own.
    func launchForTest(_ extra: [String] = []) {
        // Squad ios-seamless (2026-12-08): `-wallet YES` is the one argument that lets the
        // REAL Coinbase client start in a simulator. No test may pass it.
        if let i = extra.firstIndex(of: "-wallet"), i + 1 < extra.count, extra[i + 1] == "YES" {
            preconditionFailure("UI tests never launch with -wallet YES: it starts the real Coinbase client.")
        }
        launchArguments = Self.testArguments + extra
        launch()
    }
}
