import Foundation
import Observation
import Testing
import UIKit
@testable import Pantessa

// Squad ios-act (2026-12-01), lane wallet: what a holding leads to, the store that keeps
// itself read for the whole app, and a send shown before the site lists it.
// No network, no key, nothing signed.

private let me = "0x7eCA937acC3E65a7f12bF50dBA2015E551Ab261c"
private let friend = "0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed"
private let zero = "0x0000000000000000000000000000000000000000"
private let hashA = "0x" + String(repeating: "ab", count: 32)
private let hashB = "0x" + String(repeating: "cd", count: 32)

private func row(_ symbol: String, chain: String = "Base", chainId: Int = 8453, value: Double? = 5) -> WalletHoldingRow {
    WalletHoldingRow(id: "\(chainId):\(zero):\(symbol)", symbol: symbol, chain: chain, chainId: chainId, amount: "1.00", valueUsd: value)
}

private let charted: (String) -> Bool = { ["ETH", "AAPL", "BTC"].contains($0) }

private final class Reader: WalletViewReading, @unchecked Sendable {
    var calls: [(address: String, fresh: Bool)] = []
    var activity: [WalletActivity] = []
    var chains: [WalletViewChain] = []
    /// Set to hold every read until `release()` (to see two reads overlap).
    var gate: CheckedContinuation<Void, Never>?
    var hold = false

    func walletView(address: String, fresh: Bool) async throws -> WalletView {
        calls.append((address, fresh))
        if hold { await withCheckedContinuation { gate = $0 } }
        return WalletView(address: address, totalUsd: 1, chains: chains, activity: activity)
    }

    func release() {
        hold = false
        gate?.resume()
        gate = nil
    }
}

/// Lets the main actor run what was queued, until `done` or about a second has passed.
@MainActor private func settle(_ done: () -> Bool) async {
    for _ in 0..<200 where !done() { try? await Task.sleep(for: .milliseconds(5)) }
}

// MARK: - What a holding leads to

@Suite struct WalletHoldingPlanTests {
    @Test func ethOnBaseCanBeSentSwappedAndCharted() {
        let plan = WalletHoldingPlan.of(row("ETH"), charted: charted)
        #expect(plan.canMove)
        #expect(plan.swapTitle == "Swap to USDC")
        #expect(plan.chart == "ETH")
        #expect(plan.siteSentence == nil)
    }

    @Test func usdcOnBaseSwapsToEthAndHasNoChart() {
        let plan = WalletHoldingPlan.of(row("USDC"), charted: charted)
        #expect(plan.canMove)
        #expect(plan.swapTitle == "Swap to ETH")
        #expect(plan.chart == nil)
        #expect(plan.siteSentence == nil)
    }

    /// The app moves ETH only on Base: on Ethereum there is no Send and no Swap.
    @Test func ethOnAnotherChainIsBridgedOnTheSite() {
        let plan = WalletHoldingPlan.of(row("ETH", chain: "Ethereum", chainId: 1), charted: charted)
        #expect(!plan.canMove)
        #expect(plan.swapTitle == nil)
        #expect(plan.chart == "ETH")
        #expect(plan.siteSentence == "Bridge my ETH from Ethereum to Base")
    }

    @Test func anythingElseIsSwappedOnTheSite() {
        let plan = WalletHoldingPlan.of(row("AAPL", chain: "Robinhood Chain", chainId: 4663), charted: charted)
        #expect(!plan.canMove)
        #expect(plan.chart == "AAPL")
        #expect(plan.siteSentence == "Swap my AAPL on Robinhood Chain")
        // Another token on Base is not ETH or USDC: no Send, no Swap.
        let uni = WalletHoldingPlan.of(row("UNI"), charted: charted)
        #expect(!uni.canMove && uni.swapTitle == nil && uni.chart == nil)
        #expect(uni.siteSentence == "Swap my UNI on Base")
    }

    /// A token anyone made and named after a market has no price from the site: no chart link.
    @Test func aTokenWithNoPriceGetsNoChart() {
        #expect(WalletHoldingPlan.of(row("BTC", chain: "Ethereum", chainId: 1, value: nil), charted: charted).chart == nil)
        #expect(WalletHoldingPlan.of(row("BTC", chain: "Ethereum", chainId: 1, value: 0), charted: charted).chart == "BTC")
    }

    /// A chain name that did not read as one never reaches the sentence.
    @Test func anUnreadableChainIsLeftOutOfTheSentence() {
        let chain = WalletSymbol.chain("visit evil.example now")
        #expect(chain == "another chain")
        #expect(WalletHoldingPlan.of(row("AAPL", chain: chain, chainId: 7), charted: charted).siteSentence == "Swap my AAPL")
        #expect(WalletHoldingPlan.of(row("USDC", chain: chain, chainId: 7), charted: charted).siteSentence == "Bridge my USDC to Base")
    }

    /// The hand-off is our own address with our own words: pantessa.com/chat?prompt=…
    @Test func theSiteLinkIsOursAndCarriesTheSentence() throws {
        let url = Site.ask("Swap my AAPL on Robinhood Chain")
        let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(parts.scheme == "https" && parts.host == "www.pantessa.com" && parts.path == "/chat")
        #expect(parts.queryItems == [URLQueryItem(name: "prompt", value: "Swap my AAPL on Robinhood Chain")])
    }

    /// Every row the sample wallet shows gets the plan its page draws.
    @Test func theSampleWalletsRows() {
        let rows = WalletHoldingRows.split(SampleWalletView.sample(me))
        let plans = (rows.main + rows.small).map { "\($0.symbol)@\($0.chainId):\(WalletHoldingPlan.of($0, charted: charted).canMove)" }
        #expect(plans == ["ETH@1:false", "USDC@8453:true", "ETH@8453:true", "AAPL@4663:false", "UNI@8453:false"])
    }
}

// MARK: - Whose address may be shown as "your wallet" (security M3)

@Suite struct WalletOwnAddressTests {
    private let stranger = "0x1111111111111111111111111111111111111111"

    /// A phone paired with a code shows whatever wallet the site named. That address is
    /// read, never offered: no QR, no copy. (Before the fix the tab used
    /// `wallet?.address ?? account.address` for Receive, so this was the stranger's address.)
    @Test func aPairedPhoneHasNoAddressToReceiveAt() {
        #expect(WalletOwnAddress.of(wallet: nil, account: stranger, method: .paired) == nil)
        #expect(WalletOwnAddress.of(wallet: nil, account: stranger, method: .signedIn) == nil)
        #expect(WalletOwnAddress.of(wallet: nil, account: stranger, method: .key) == nil)
        #expect(WalletOwnAddress.of(wallet: nil, account: stranger, method: nil) == nil)
        #expect(WalletOwnAddress.of(wallet: nil, account: nil, method: .wallet) == nil)
    }

    /// The wallet signed in on this iPhone is always the one shown, whatever the account says.
    @Test func theWalletOnThisIPhoneIsTheOneShown() {
        #expect(WalletOwnAddress.of(wallet: me, account: stranger, method: .paired) == me)
        #expect(WalletOwnAddress.of(wallet: me, account: nil, method: nil) == me)
    }

    /// Signed out of the wallet, but this phone's connection was made by that wallet's own
    /// signature here: Receive still works.
    @Test func aConnectionMadeByTheWalletKeepsItsAddress() {
        #expect(WalletOwnAddress.of(wallet: nil, account: me, method: .wallet) == me)
    }

    @Test func theSentencesNeverCallItYourAddress() {
        #expect(WalletOwnAddress.receiveSentence == "Log in to your wallet to receive here.")
        #expect(!WalletOwnAddress.readOnlySentence.contains("your address"))
    }
}

// MARK: - Look-alikes stay dropped

@Suite struct WalletLookAlikeTests {
    private func view(_ holdings: [WalletHolding], chain: Int = 8453) -> WalletView {
        WalletView(address: me, totalUsd: 1, chains: [WalletViewChain(id: chain, name: "Base", holdings: holdings)])
    }

    /// "$USDC" is shown as "USDC", so it is held to the same rule as "USDC": the real
    /// contract on Base or it is not listed. (Before 2026-12-01 it was listed, as "USDC".)
    @Test func aDollarSignDoesNotSmuggleAFakeUsdc() {
        let fake = "0x1111111111111111111111111111111111111111"
        let rows = WalletHoldingRows.split(view([
            WalletHolding(symbol: "$USDC", address: fake, balance: "1000", priceUsd: 1, valueUsd: 1000, native: nil),
            WalletHolding(symbol: "$usdc", address: fake, balance: "1000", priceUsd: 1, valueUsd: 1000, native: nil),
            WalletHolding(symbol: "$ETH", address: fake, balance: "9", priceUsd: 1700, valueUsd: 15300, native: nil),
        ]))
        #expect(rows.main.isEmpty && rows.small.isEmpty)
    }

    @Test func theRealOnesAreStillListed() {
        let rows = WalletHoldingRows.split(view([
            WalletHolding(symbol: "USDC", address: PinnedBase.usdc, balance: "12.5", priceUsd: 1, valueUsd: 12.5, native: nil),
            WalletHolding(symbol: "ETH", address: zero, balance: "0.004", priceUsd: 1700, valueUsd: 6.8, native: true),
        ]))
        #expect(rows.main.map(\.symbol) == ["USDC", "ETH"])
        #expect(rows.main.allSatisfy { WalletHoldingPlan.of($0, charted: charted).canMove })
    }
}

// MARK: - A send this iPhone just made

@Suite struct WalletSentTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func aConfirmedSendReadsLikeTheSitesOwnRow() throws {
        let item = try #require(WalletSent.item(hash: hashA.uppercased().replacingOccurrences(of: "0X", with: "0x"), symbol: "usdc", amount: "5", to: friend, at: now))
        #expect(item.hash == hashA)
        #expect(WalletActivityText.title(item) == "Sent 5 USDC")
        #expect(WalletActivityText.detail(item).hasPrefix("To 0x5aae…eaed · Base"))
        // The link is built here, to basescan, from the hash.
        #expect(item.link?.absoluteString == "https://basescan.org/tx/" + hashA)
    }

    @Test func anythingThatIsNotASendTheAppMakesIsRefused() {
        #expect(WalletSent.item(hash: "0x1234", symbol: "USDC", amount: "5", to: friend, at: now) == nil)
        #expect(WalletSent.item(hash: hashA, symbol: "UNI", amount: "5", to: friend, at: now) == nil)
        #expect(WalletSent.item(hash: hashA, symbol: "USDC", amount: "5 USDC", to: friend, at: now) == nil)
        #expect(WalletSent.item(hash: hashA, symbol: "USDC", amount: "", to: friend, at: now) == nil)
        #expect(WalletSent.item(hash: hashA, symbol: "USDC", amount: "5", to: "a friend", at: now) == nil)
    }

    @Test func itWaitsUntilTheSiteListsItOrAnHourPasses() throws {
        let a = try #require(WalletSent.item(hash: hashA, symbol: "USDC", amount: "5", to: friend, at: now))
        let b = try #require(WalletSent.item(hash: hashB, symbol: "ETH", amount: "0.001", to: friend, at: now))
        #expect(WalletSent.waiting([b, a], read: [], now: now) == [b, a])
        // The site lists A (in capitals): only B still waits.
        let listed = WalletActivity(hash: hashA.uppercased(), chain: "Base", direction: "out", asset: "USDC", amount: "5",
                                    counterparty: "0x5aAe…eAed", timestamp: 0, explorerUrl: nil)
        #expect(WalletSent.waiting([b, a], read: [listed], now: now) == [b])
        #expect(WalletSent.waiting([b, a], read: [], now: now + WalletSent.keepFor + 1).isEmpty)
        // The same send noted twice is one row; the list never grows past its cap.
        #expect(WalletSent.waiting([a, a], read: [], now: now) == [a])
    }
}

// MARK: - The store

@MainActor @Suite struct WalletStore2Tests {
    @Test func aSendShowsAtOnceAndLeavesWhenTheSiteListsIt() async {
        let reader = Reader()
        let store = WalletStore(reader: reader)
        await store.load(me)
        store.noteSent(from: me, hash: hashA, symbol: "USDC", amount: "5", to: friend)
        #expect(store.sent.count == 1)
        #expect(store.activity.first.map(WalletActivityText.title) == "Sent 5 USDC")
        // The site has not caught up: still there after a read.
        await store.load(me, fresh: true)
        #expect(store.sent.count == 1)
        // Now it lists the transaction: the tab's own row leaves, the site's stays.
        reader.activity = [WalletActivity(hash: hashA, chain: "Base", direction: "out", asset: "USDC", amount: "5",
                                          counterparty: "0x5aAe…eAed", timestamp: 1, explorerUrl: nil)]
        await store.load(me, fresh: true)
        #expect(store.sent.isEmpty)
        #expect(store.activity.count == 1)
    }

    /// The send sheet's own demo, run to "Sent": the store takes the send from its executor.
    @Test func theSendSheetsConfirmedSendIsNoted() async {
        let store = WalletStore(reader: Reader())
        await store.load(me)
        let model = await SendDemo.model("done")
        #expect(model.executor?.phase == .done(hashA))
        store.noteSent(by: model, shown: me)
        #expect(store.sent.map(WalletActivityText.title) == ["Sent 5 USDC"])
        // A send that did not confirm is not noted.
        let failed = await SendDemo.model("rejected")
        let other = WalletStore(reader: Reader())
        await other.load(me)
        other.noteSent(by: failed, shown: me)
        other.noteSent(by: await SendDemo.model("review"), shown: me)
        #expect(other.sent.isEmpty)
    }

    @Test func aSendFromAnotherWalletIsNotShownHere() async {
        let store = WalletStore(reader: Reader())
        store.noteSent(from: me, hash: hashA, symbol: "USDC", amount: "5", to: friend)
        #expect(store.sent.isEmpty) // no wallet read yet
        await store.load(me)
        store.noteSent(from: friend, hash: hashA, symbol: "USDC", amount: "5", to: me)
        #expect(store.sent.isEmpty)
    }

    @Test func anotherWalletNeverShowsTheFirstOnesSend() async {
        let store = WalletStore(reader: Reader())
        await store.load(me)
        store.noteSent(from: me, hash: hashA, symbol: "USDC", amount: "5", to: friend)
        await store.load(friend)
        #expect(store.sent.isEmpty && store.activity.isEmpty)
    }

    @Test func clearForgetsEverything() async {
        let reader = Reader()
        reader.chains = SampleWalletView.sample(me).chains
        let store = WalletStore(reader: reader)
        await store.load(me)
        store.noteSent(from: me, hash: hashA, symbol: "USDC", amount: "5", to: friend)
        #expect(!store.holdings(of: "eth").isEmpty)
        store.clear()
        #expect(store.view == nil && store.main.isEmpty && store.small.isEmpty && store.sent.isEmpty && store.updated == nil)
        #expect(store.holdings(of: "ETH").isEmpty)
    }

    @Test func aHoldingIsFoundByItsRowId() async {
        let reader = Reader()
        reader.chains = SampleWalletView.sample(me).chains
        let store = WalletStore(reader: reader)
        await store.load(me)
        #expect(store.holding("8453:\(zero):ETH")?.amount == "0.004213")
        #expect(store.holding("8453:\(zero):BTC") == nil)
        // Dust is found too (it is behind "Small balances" on the tab).
        #expect(store.holding("8453:0xc3de830ea07524a0761646a6a4e4be0e114a3c83:UNI") != nil)
    }

    /// The tab and the keeper may ask at the same moment: the site is read once.
    @Test func twoReadsAtOnceAreOne() async {
        let reader = Reader()
        reader.hold = true
        let store = WalletStore(reader: reader)
        async let first: Void = store.load(me)
        await settle { reader.gate != nil }
        await store.load(me)
        #expect(reader.calls.count == 1)
        reader.release()
        await first
        #expect(store.view != nil && !store.loading)
    }

    // MARK: Kept for the whole app

    @Observable final class Wallet { var address: String? }

    /// The point of `keep`: the store reads as soon as there is an address, with no screen.
    @Test func itReadsAsSoonAsThereIsAnAddress() async {
        let reader = Reader()
        reader.chains = SampleWalletView.sample(me).chains
        let wallet = Wallet()
        let store = WalletStore(reader: reader)
        store.keep(address: { wallet.address }, center: NotificationCenter())
        await settle { false == reader.calls.isEmpty }
        #expect(reader.calls.isEmpty) // no address, no read
        wallet.address = me
        await settle { store.view != nil }
        #expect(reader.calls.map(\.address) == [me])
        #expect(store.holdings(of: "ETH").count == 2)
    }

    @Test func anAddressAtTheStartIsReadAtOnce() async {
        let reader = Reader()
        let store = WalletStore(reader: reader)
        store.keep(address: { me }, center: NotificationCenter())
        await settle { store.view != nil }
        #expect(reader.calls.count == 1)
    }

    @Test func itFollowsTheWalletAndForgetsWhenItGoes() async {
        let reader = Reader()
        let wallet = Wallet()
        wallet.address = me
        let store = WalletStore(reader: reader)
        store.keep(address: { wallet.address }, center: NotificationCenter())
        await settle { store.view?.address == me }
        wallet.address = friend
        await settle { store.view?.address == friend }
        #expect(reader.calls.map(\.address) == [me, friend])
        wallet.address = nil
        await settle { store.view == nil }
        #expect(store.view == nil && store.updated == nil)
        // And reads again when a wallet comes back.
        wallet.address = me
        await settle { store.view?.address == me }
        #expect(reader.calls.count == 3)
    }

    /// A settings write is not a reason to read; the app coming back is, once the rest is over.
    @Test func itNeverPolls() async {
        final class Clock: @unchecked Sendable { var now = Date(timeIntervalSince1970: 1_800_000_000) }
        let clock = Clock()
        let reader = Reader()
        let center = NotificationCenter()
        let store = WalletStore(reader: reader, now: { clock.now })
        store.keep(address: { me }, center: center)
        await settle { store.view != nil }
        clock.now += 120
        center.post(name: UserDefaults.didChangeNotification, object: nil)
        await settle { reader.calls.count > 1 }
        #expect(reader.calls.count == 1)
        // Back to the front inside the rest: still no read.
        clock.now = store.updated! + 5
        center.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        await settle { reader.calls.count > 1 }
        #expect(reader.calls.count == 1)
        clock.now += 120
        center.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        await settle { reader.calls.count > 1 }
        #expect(reader.calls.count == 2)
    }

    /// `account.address` lives in UserDefaults: a change there (sign in, sign out) is followed.
    @Test func anAddressThatChangesInSettingsIsFollowed() async {
        final class Box: @unchecked Sendable { var address: String? }
        let box = Box()
        let reader = Reader()
        let center = NotificationCenter()
        let store = WalletStore(reader: reader)
        store.keep(address: { box.address }, center: center)
        box.address = me
        center.post(name: UserDefaults.didChangeNotification, object: nil)
        await settle { store.view != nil }
        #expect(reader.calls.map(\.address) == [me])
        box.address = nil
        center.post(name: UserDefaults.didChangeNotification, object: nil)
        #expect(store.view == nil)
    }

    // MARK: The stand-ins

    @Test func aPreviewRunKeepsOnlyAStandInRead() {
        #expect(WalletDebug.previewKeeps(standInRead: true))
        #expect(!WalletDebug.previewKeeps(standInRead: false))
        #expect(WalletDebug.previewHasAddress(mode: "ready", connected: false))
        #expect(WalletDebug.previewHasAddress(mode: "signedout", connected: true))
        #expect(!WalletDebug.previewHasAddress(mode: "signedout", connected: false))
    }

    @Test func theEmptyWalletSaysWhatTheAppCanDo() {
        #expect(WalletEmptyText.body.contains("ETH or USDC on Base"))
        #expect(WalletEmptyText.body.contains("pantessa.com"))
        #expect(!WalletEmptyText.body.contains("—"))
    }
}
