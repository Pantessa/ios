import Foundation
import Testing
@testable import Pantessa

struct OnboardingStepsTests {
    typealias S = OnboardingSteps
    typealias Step = OnboardingSteps.Step

    private func fresh() -> (UserDefaults, String) {
        let name = "steps-tests-\(UUID().uuidString)"
        return (UserDefaults(suiteName: name)!, name)
    }

    // MARK: Which steps exist

    @Test func notConnectedGetsAllFourWhileThePickIsAhead() {
        #expect(S.steps(connected: false, pickedAny: false) == [.welcome, .pick, .account, .done])
        #expect(S.steps(connected: false, pickedAny: false, current: .pick) == [.welcome, .pick, .account, .done])
    }

    @Test func connectedSkipsTheAccountStep() {
        #expect(S.steps(connected: true, pickedAny: false) == [.welcome, .pick, .done])
        #expect(S.steps(connected: true, pickedAny: true, current: .done) == [.welcome, .pick, .done])
    }

    @Test func skippingEverythingDropsTheLastStep() {
        // Past step 2 with nothing picked and no account: no "You're set".
        #expect(S.steps(connected: false, pickedAny: false, current: .account) == [.welcome, .pick, .account])
        #expect(S.steps(connected: false, pickedAny: true, current: .account) == [.welcome, .pick, .account, .done])
    }

    @Test func theAccountStepStaysOnceSeen() {
        #expect(S.steps(connected: true, pickedAny: false, current: .done, sawAccount: true) == [.welcome, .pick, .account, .done])
    }

    @Test func positionCountsOnlyShownSteps() {
        var s = S(current: .pick, connected: true)
        #expect(s.position.index == 2 && s.position.count == 3)
        #expect(s.spokenPosition == "Step 2 of 3")
        s.connected = false
        #expect(s.spokenPosition == "Step 2 of 4")
    }

    // MARK: Moving

    @Test func nextWalksEveryStepThenFinishes() {
        var s = S()
        s.picked = ["ETH"]
        #expect(s.next() == .moved && s.current == .pick)
        #expect(s.next() == .moved && s.current == .account)
        #expect(s.sawAccount)
        #expect(s.next() == .moved && s.current == .done)
        #expect(s.next() == .finished)
    }

    @Test func skipAllTheWayEndsAfterTheAccountStep() {
        var s = S()
        #expect(s.skip() == .moved && s.current == .pick)
        s.toggle("BTC")
        #expect(s.skip() == .moved && s.current == .account)
        #expect(s.picked.isEmpty, "skipping step 2 drops the picks: the starter list stays")
        #expect(s.skip() == .finished, "nothing picked, no account: no step 4")
    }

    @Test func notNowWithPicksShowsTheLastStep() {
        var s = S(current: .account, picked: ["SOL", "AAPL"], sawAccount: true)
        #expect(s.skip() == .moved && s.current == .done)
    }

    @Test func connectedGoesFromPickStraightToDone() {
        var s = S(current: .pick, connected: true)
        #expect(s.next() == .moved && s.current == .done)
        #expect(s.next() == .finished)
    }

    @Test func connectingOnTheAccountStepAdvancesByItself() {
        var s = S(current: .account, sawAccount: true)
        #expect(s.setConnected(true) == .moved)
        #expect(s.current == .done)
        #expect(s.steps == [.welcome, .pick, .account, .done])
        // A connection elsewhere changes nothing on other steps.
        var t = S(current: .pick)
        #expect(t.setConnected(true) == nil && t.current == .pick)
    }

    @Test func backStepsThroughShownStepsOnly() {
        var s = S(current: .done, picked: ["ETH"], connected: true)
        s.back()
        #expect(s.current == .pick, "connected: no account step to go back to")
        s.back()
        #expect(s.current == .welcome)
        s.back()
        #expect(s.current == .welcome)
    }

    @Test func haveAnAccountJumpsToStepThree() {
        var s = S()
        s.jumpToAccount()
        #expect(s.current == .account && s.sawAccount)
        #expect(s.path == [.pick, .account])
        s.back()
        #expect(s.current == .pick)
        var connected = S(connected: true)
        connected.jumpToAccount()
        #expect(connected.current == .welcome)
    }

    @Test func theSystemPopOnlyGoesBack() {
        var s = S(current: .account, sawAccount: true)
        s.popped(to: .pick)
        #expect(s.current == .pick)
        s.popped(to: .done)
        #expect(s.current == .pick)
    }

    @Test func pathIsEveryShownStepUpToTheCurrent() {
        #expect(S().path == [])
        #expect(S(current: .done, picked: ["X"]).path == [.pick, .account, .done])
        #expect(S(current: .done, picked: ["X"], connected: true).path == [.pick, .done])
    }

    // MARK: Resume and the done flag

    @Test func aRelaunchResumesAtTheSameStepWithThePicks() {
        let (defaults, name) = fresh()
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(S.load(defaults) == S())
        let s = S(current: .account, picked: ["ETH", "SOL"], sawAccount: true)
        s.save(defaults)
        let back = S.load(defaults)
        #expect(back.current == .account)
        #expect(back.picked == ["ETH", "SOL"])
    }

    @Test func aRelaunchAfterConnectingElsewhereMovesOn() {
        var s = S(current: .account, picked: [], sawAccount: true)
        s.connected = true
        #expect(s.normalize() == .moved)
        #expect(s.current == .done)
        // A step that still exists stays put.
        var t = S(current: .pick)
        #expect(t.normalize() == nil && t.current == .pick)
    }

    @Test func finishingSetsTheDoneFlagAndClearsTheStep() {
        let (defaults, name) = fresh()
        defer { defaults.removePersistentDomain(forName: name) }
        S(current: .pick, picked: ["BTC"]).save(defaults)
        S.finish(defaults)
        #expect(OnboardingGate.hasOnboarded(defaults))
        #expect(S.load(defaults) == S())
        // A returning person, including one who finished the older flows, gets nothing.
        #expect(OnboardingGate.flow(hasOnboarded: true, requested: nil, openedByLink: false) == nil)
    }

    @Test func resetClearsTheSavedStepToo() {
        let (defaults, name) = fresh()
        defer { defaults.removePersistentDomain(forName: name) }
        S(current: .done, picked: ["BTC"]).save(defaults)
        OnboardingGate.markDone(defaults)
        OnboardingGate.reset(defaults)
        #expect(!OnboardingGate.hasOnboarded(defaults))
        #expect(S.load(defaults) == S())
    }
}
