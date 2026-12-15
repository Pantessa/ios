import Foundation
import Observation
import UIKit

// Squad ios-act (2026-12-01): the one way any screen asks for another. A screen never
// reaches into a different tab's state; it calls the router, and the screen that owns the
// destination watches its request and clears it once shown.
//
// Nothing here signs, sends or opens a link by itself: a request only puts a person in
// front of a screen. The Ask request carries words to TYPE into the prompt, never to run.

/// Where an Ask was opened from, so the prompt can suggest sentences that fit.
enum AskContext: Equatable, Sendable {
    /// A market's chart: the symbol and the last price the screen showed, if any.
    case market(symbol: String, price: Double?)
    /// One holding on the Wallet tab.
    case holding(symbol: String, chainId: Int)
}

/// "Open the prompt": `text` is typed into the field (empty for a blank prompt).
struct AskRequest: Equatable, Identifiable, Sendable {
    let id = UUID()
    var text: String
    var context: AskContext?
    /// The words did not come from this person's own taps in the app: a link, the Home
    /// Screen action, an intent. The prompt says so until the person edits them.
    var fromOutside = false
    /// Squad ios-seamless: the person typed these words in the app's own bar and pressed
    /// Return, so the prompt runs them as if Go were pressed. Never true for words from
    /// outside: `AppRouter.openAsk` refuses the pair.
    var submit = false
}

/// "Open this plan": see `AppRouter.openPlan`.
struct PlanRequest: Equatable, Identifiable, Sendable {
    let id = UUID()
    let wish: PlanWish
}

/// A place on the Wallet tab.
enum WalletPlace: Equatable, Sendable {
    case receive
    case activity
    /// The apps this wallet uses (Aave, CoW Swap, Uniswap and the rest).
    case apps
    /// The send sheet, on a token if one is named ("ETH" or "USDC").
    case send(symbol: String?)
    /// One holding's own page: `WalletHoldingRow.id`.
    case holding(id: String)
}

@MainActor @Observable
final class AppRouter {
    /// The tab on screen. `RootView` binds its `TabView` to this.
    var tab: RootView.Tab
    /// A market to open on Markets, by symbol. Markets shows it and sets this back to nil.
    var chart: String?
    /// The Ask prompt should open. The Ask icon on screen opens it and sets this back to nil.
    var ask: AskRequest?
    /// A place on the Wallet tab to open. The tab opens it and sets this back to nil.
    var wallet: WalletPlace?
    /// Squad ios-seamless: the left menu (account, Links, About) is open. `MenuButton`
    /// sets it; the shell that draws the menu binds to it.
    var menu = false
    /// Squad ios-plan: a plan should open as a sheet. `.answersPlan()` on the root presents
    /// it and sets this back to nil when the sheet closes.
    var plan: PlanRequest?

    init(tab: RootView.Tab = .markets) {
        self.tab = tab
    }

    /// Markets, on that market's chart.
    func openChart(_ symbol: String) {
        let cleaned = symbol.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleaned.isEmpty else { return }
        chart = cleaned
        tab = .markets
    }

    /// The Ask prompt, with `text` typed in.
    /// `submit` runs the words as if Go were pressed; it is dropped for words from outside.
    func openAsk(_ text: String = "", context: AskContext? = nil, fromOutside: Bool = false, submit: Bool = false) {
        ask = AskRequest(text: text, context: context, fromOutside: fromOutside, submit: submit && !fromOutside)
    }

    /// The left menu.
    func openMenu() { menu = true }

    /// A plan, as a sheet over whatever is on screen. The wish is the phone's own: made by
    /// its reader, by a row it composed, or read through a recipe. Never words from outside.
    ///
    /// Security L4 (squad ios-plan): while a send is in flight (`WalletTraffic.isBusy`: a
    /// plan, a swap or a send that has not seen its outcome) a request is dropped. A new
    /// request would close the running plan's sheet and open another over a run nobody
    /// could then see.
    func openPlan(_ wish: PlanWish) {
        guard Self.planMayOpen(busy: WalletTraffic.isBusy) else { return }
        plan = PlanRequest(wish: wish)
    }

    nonisolated static func planMayOpen(busy: Bool) -> Bool { !busy }

    /// The Wallet tab, at a place on it.
    func openWallet(_ place: WalletPlace? = nil) {
        wallet = place
        tab = .wallet
    }

    // MARK: A page asked for while a sheet is up (security L3, squad ios-seamless)

    /// May a page (Links, About) slide in over the app right now? Not while a sheet or a
    /// cover is up: a link followed from outside (`pantessa://pair?code=…`) would move the
    /// screen under a trade or send on its review, and the person would close the sheet
    /// onto a screen somebody else chose. Pass `Presented.anything`.
    nonisolated static func pageMayOpen(sheetUp: Bool) -> Bool { !sheetUp }

    /// What `tab` goes back to when a page was refused: the page already open, if there
    /// is one, else the tab in the bar. So a refused request changes nothing on screen.
    nonisolated static func tabToKeep(page: RootView.Tab?, bar: RootView.Tab) -> RootView.Tab { page ?? bar }
}

/// Is a sheet or a full-screen cover up over the app right now?
@MainActor
enum Presented {
    /// True while anything is presented over the app's root (a trade or send sheet, the
    /// prompt, the account flow). Security N2: a request to open a chart replaces Markets'
    /// page stack, which would take a chart away from under its own trade sheet with a
    /// swap in flight; whoever consumes such a request drops it while this is true.
    static var anything: Bool {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .contains { $0.isKeyWindow && $0.rootViewController?.presentedViewController != nil }
    }
}
