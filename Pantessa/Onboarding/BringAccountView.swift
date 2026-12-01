import SwiftUI

/// Flow B (debug only, `-onboarding b`): the account flow as the whole first run.
/// It builds no sign-in of its own: it hosts `AccountFlow`.
struct BringAccountView: View {
    let finish: () -> Void

    @Environment(Account.self) private var account

    var body: some View {
        NavigationStack {
            AccountFlow(reason: .manual)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Skip") { finish() }
                    }
                }
        }
        // Connected by any path: done, and Markets shows the account's list.
        .onChange(of: account.isConnected, initial: true) {
            if account.isConnected {
                Haptics.success()
                finish()
            }
        }
    }
}
