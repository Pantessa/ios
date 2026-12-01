import XCTest

extension XCUIApplication {
    /// Arguments every UI test launches with, so a launch is the same every time:
    /// no first-run onboarding (the tile picker) and no launch mosaic over the
    /// first screen. Debug builds only read them (`DebugLaunch.swift`, `LaunchMosaic.swift`).
    static let testArguments = ["-onboarding", "off", "-skipLaunch", "YES"]

    /// Launches the app for a UI test: the shared arguments, then the test's own.
    func launchForTest(_ extra: [String] = []) {
        launchArguments = Self.testArguments + extra
        launch()
    }
}
