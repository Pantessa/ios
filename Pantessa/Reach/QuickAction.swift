#if DEBUG
import UIKit

// Squad ios-act, lane reach: "Ask" on the iPhone's own Home Screen. Press and hold the
// app icon and the menu has one line of ours: Ask. It opens the prompt, empty.
//
// It is set in code, never in Info.plist, and only while the wallet switch is on; with the
// switch off the list is emptied. A Release build compiles none of this file.

enum QuickAction {
    /// The one action's type. Anything else the system hands back is ignored.
    static let askType = "com.pantessa.app.ask"

    /// The Home Screen menu for this state of the switch.
    static func items(walletOn: Bool) -> [UIApplicationShortcutItem] {
        guard walletOn else { return [] }
        return [UIApplicationShortcutItem(
            type: askType,
            localizedTitle: "Ask",
            localizedSubtitle: "Type what you want to do",
            icon: UIApplicationShortcutIcon(systemImageName: "text.cursor")
        )]
    }

    /// What an action stands for: the blank prompt, and only with the switch on.
    static func request(forType type: String, walletOn: Bool) -> ReachRequest? {
        guard walletOn, type == askType else { return nil }
        return .ask(.blank)
    }

    /// iOS keeps the list between launches, so it is written every time, both ways.
    @MainActor static func refresh(_ application: UIApplication? = nil) {
        (application ?? UIApplication.shared).shortcutItems = items(walletOn: Features.wallet)
    }

    /// Leaves the action's request in the inbox. True when the action was ours and the switch is on.
    @MainActor @discardableResult
    static func handle(_ item: UIApplicationShortcutItem) -> Bool {
        guard let request = request(forType: item.type, walletOn: Features.wallet) else { return false }
        ReachInbox.shared.deliver(request)
        return true
    }
}

/// The app delegate exists only for the Home Screen action: it writes the menu at launch
/// and gives each scene a delegate that hears the press.
final class ReachAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        QuickAction.refresh(application)
        return true
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = ReachSceneDelegate.self
        return configuration
    }
}

final class ReachSceneDelegate: NSObject, UIWindowSceneDelegate {
    /// The press that launched the app.
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let item = connectionOptions.shortcutItem { QuickAction.handle(item) }
    }

    /// The press while the app was already running.
    func windowScene(
        _ windowScene: UIWindowScene,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(QuickAction.handle(shortcutItem))
    }

    /// The switch can change while the app is open (About, Debug): bring the menu in line
    /// as the app leaves the screen, which is when the Home Screen can next be seen.
    func sceneWillResignActive(_ scene: UIScene) {
        QuickAction.refresh()
    }
}
#endif
