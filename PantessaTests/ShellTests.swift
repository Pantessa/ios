import Foundation
import Testing
@testable import Pantessa

// Squad ios-seamless, lane shell: the frame's rules, with no view in them.

@MainActor
struct ShellTests {
    // MARK: Where a tab value puts a person

    @Test func marketsAndWalletAreTabsInTheBar() {
        #expect(Shell.page(for: .markets) == nil)
        #expect(Shell.page(for: .wallet) == nil)
    }

    @Test func linksAndAboutArePagesBehindTheMenu() {
        #expect(Shell.page(for: .links) == .links)
        #expect(Shell.page(for: .about) == .about)
    }

    @Test func aPageNamesTheTabValueThatOpensIt() {
        for page in [Shell.Page.links, .about] {
            #expect(Shell.page(for: page.tab) == page)
        }
    }

    /// The names other code and the launch arguments use have not changed.
    @Test func theTabNamesAreUnchanged() {
        #expect(RootView.Tab(rawValue: "markets") == .markets)
        #expect(RootView.Tab(rawValue: "wallet") == .wallet)
        #expect(RootView.Tab(rawValue: "links") == .links)
        #expect(RootView.Tab(rawValue: "about") == .about)
    }

    // MARK: The router

    @Test func theMenuStartsClosedAndOpens() {
        let router = AppRouter()
        #expect(router.menu == false)
        router.openMenu()
        #expect(router.menu)
    }

    @Test func askingForLinksStillSetsTheTab() {
        let router = AppRouter()
        router.tab = .links
        #expect(router.tab == .links)
        #expect(Shell.page(for: router.tab) == .links)
    }

    @Test func aChartRequestLeavesAPageForMarkets() {
        let router = AppRouter(tab: .about)
        router.openChart("eth")
        #expect(router.tab == .markets)
        #expect(Shell.page(for: router.tab) == nil)
    }

    // MARK: The menu's width

    @Test func theMenuLeavesAStripOfTheAppToPress() {
        for screen in [320.0, 375, 393, 402, 430, 440] as [CGFloat] {
            let width = Shell.menuWidth(screen: screen)
            #expect(width <= 320)
            #expect(width >= 240)
            #expect(screen - width >= 56, "a strip at least 56 points wide on a \(screen) point screen")
        }
    }

    // MARK: A drag

    @Test func aPullFollowsTheFinger() {
        #expect(Shell.pull(0, extent: 300) == 0)
        #expect(Shell.pull(-40, extent: 300) == 0)
        #expect(Shell.pull(150, extent: 300) == 0.5)
        #expect(Shell.pull(300, extent: 300) == 1)
        #expect(Shell.pull(10, extent: 0) == 0)
    }

    @Test func aPullPastTheEndResists() {
        let a = Shell.pull(330, extent: 300)
        let b = Shell.pull(900, extent: 300)
        #expect(a > 1)
        #expect(a < 1.02)
        #expect(b <= 1.06)
        #expect(b >= a)
    }

    @Test func aSlowDragSettlesWhereItStopped() {
        #expect(Shell.settles(progress: 0.6, velocity: 0, extent: 300))
        #expect(!Shell.settles(progress: 0.4, velocity: 0, extent: 300))
    }

    @Test func aFlickDecidesByItsDirection() {
        #expect(Shell.settles(progress: 0.1, velocity: 900, extent: 300))
        #expect(!Shell.settles(progress: 0.9, velocity: -900, extent: 300))
    }

    @Test func aGentlePushCarriesALittle() {
        // 0.42 of the way with 200 points a second: it coasts past half.
        #expect(Shell.settles(progress: 0.42, velocity: 200, extent: 300))
        #expect(!Shell.settles(progress: 0.2, velocity: 200, extent: 300))
    }

    // MARK: Motion

    @Test func reduceMotionFadesInsteadOfSliding() {
        #expect(Shell.motion(reduce: true) == Shell.fade)
        #expect(Shell.motion(reduce: false) == Shell.settle)
    }

    // MARK: The head

    @Test func whoIsTheHandleWithTheShortAddress() {
        let who = Shell.who(handle: "sample", address: "0x8f3a41c07d2be95a66f01c2d94e7b35a0c1d2e4f")
        #expect(who?.name == "sample")
        #expect(who?.detail == "0x8f3a…2e4f")
    }

    @Test func whoIsTheShortAddressWithoutAHandle() {
        let who = Shell.who(handle: nil, address: "0x8f3a41c07d2be95a66f01c2d94e7b35a0c1d2e4f")
        #expect(who?.name == "0x8f3a…2e4f")
        #expect(who?.detail == nil)
        #expect(Shell.who(handle: "  ", address: "0x8f3a41c07d2be95a66f01c2d94e7b35a0c1d2e4f")?.name == "0x8f3a…2e4f")
    }

    @Test func nobodyIsNobody() {
        #expect(Shell.who(handle: nil, address: nil) == nil)
    }

    @Test func theVersionHasABuildInBrackets() {
        #expect(Shell.version.contains("("))
        #expect(Shell.version.hasSuffix(")"))
    }

    // MARK: What the pages tell the frame

    @Test func aPageStartsAtItsRoot() {
        let state = ShellState()
        #expect(state.pageDepth == 0)
        #expect(state.attentionSeen == 0)
    }
}
