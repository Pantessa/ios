import UIKit

// Squad ios-plan (2026-12-15), lane run. security.md M1, fix 3.
//
// One confirmation covers several steps, so there must be somebody there for each of them.
// A phone that is locked while step one waits for Base can come back forty minutes later,
// with the app on screen again and the receipt in: without this, step two would then be
// signed with nobody looking. So the runner asks, before it asks the door for any step:
// has the app left the screen since the button was held? If it has, no NEW step is asked
// for. A step already handed to the wallet still finishes and is still waited for.
//
// "Left the screen" is the app going to the background (the phone locked, another app in
// front). It is not the app being inactive for a moment: Face ID itself does that, and so
// does a notification pulled down. Asking only "is the app active now?" would miss the case
// above, where it is active again by the time the receipt comes: the watch remembers.

/// Has the app left the screen since `start()`? Behind a protocol so tests say so themselves.
@MainActor
protocol PlanPresence: AnyObject {
    /// The button was held: watch from now.
    func start()
    /// The run has an outcome: stop watching.
    func stop()
    /// True once the app has gone to the background since `start()`, and for good.
    var away: Bool { get }
}

/// The app's own: `UIApplication.didEnterBackgroundNotification`, and the state now.
@MainActor
final class AppPresence: PlanPresence {
    private let center: NotificationCenter
    private let inBackground: @MainActor () -> Bool
    private var token: NSObjectProtocol?
    private var went = false

    init(center: NotificationCenter = .default,
         inBackground: @escaping @MainActor () -> Bool = { UIApplication.shared.applicationState == .background }) {
        self.center = center
        self.inBackground = inBackground
    }

    func start() {
        stop()
        went = false
        // Delivered where it is posted (the main thread, by UIKit), so the mark is made
        // before anything else runs.
        token = center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.went = true }
        }
    }

    func stop() {
        if let token { center.removeObserver(token) }
        token = nil
    }

    var away: Bool { went || inBackground() }
}
