import SwiftUI

// Squad ios-seamless, foundation. The apps a person has on, as one row of marks, for the
// prompt and the bar. Lane `apps` owns this file and makes it good; lane `ask` PLACES it
// and must not edit it. The signature below is the contract: change it only through
// `requests.md`.

struct AppStrip: View {
    /// The apps to show, in order (`AppPicks.read()` or `AppsStore.on`).
    let apps: [WalletApp]
    /// The app whose sentences are showing, if any: drawn as picked.
    var picked: WalletApp?
    /// A mark was pressed.
    var onPick: (WalletApp) -> Void
    /// The trailing "add" control was pressed (open `AppPicker`). Nil hides it.
    var onEdit: (() -> Void)?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(apps) { app in
                    Button { onPick(app) } label: { AppMark(app: app, size: 36) }
                        .accessibilityLabel(app.name)
                        .accessibilityIdentifier("app-strip-\(app.id)")
                        .accessibilityAddTraits(picked == app ? .isSelected : [])
                }
                if let onEdit {
                    Button(action: onEdit) {
                        Image(systemName: "plus")
                            .frame(width: 36, height: 36)
                            .background(Palette.surface)
                    }
                    .accessibilityLabel("Choose apps")
                    .accessibilityIdentifier("app-strip-edit")
                }
            }
        }
    }
}

/// Sentences an app offers before anything is known about the wallet: the site's own
/// starters (`lib/splash/sources.ts SOURCE_PREVIEWS`), kept on the phone so the prompt has
/// them with no network. Lane `apps` fills this in; lane `ask` reads it.
enum AppStarters {
    static func asks(for app: WalletApp) -> [AppAsk] { [] }
}
