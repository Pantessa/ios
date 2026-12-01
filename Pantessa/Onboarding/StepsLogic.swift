import Foundation

/// The stepped first run (the default since 2026-11-30): welcome, pick what you
/// follow, your account, you're set. Pure and Codable, so it is unit-tested and
/// survives the app being killed mid-flow. The views only call these methods.
struct OnboardingSteps: Codable, Equatable {
    enum Step: Int, Codable, CaseIterable, Comparable {
        case welcome = 1, pick, account, done

        static func < (a: Step, b: Step) -> Bool { a.rawValue < b.rawValue }
    }

    /// What a move led to.
    enum Outcome: Equatable {
        case moved
        /// No step left: set the done flag and open Markets.
        case finished
    }

    var current: Step = .welcome
    /// Market symbols picked on step 2, in the order they were picked.
    var picked: [String] = []
    /// Step 3 was on screen once: it stays in the list (and the indicator) even
    /// after the phone connects there, so the indicator never shrinks under a finger.
    var sawAccount = false
    /// Whether this iPhone is connected. The view keeps it current.
    var connected = false

    /// Which steps exist.
    /// - Step 3 only while the phone is not connected (or once it was shown).
    /// - Step 4 unless the person skipped everything: nothing picked once past
    ///   step 2, and no account. While step 2 is still ahead it counts, so the
    ///   indicator does not grow and shrink while someone picks.
    static func steps(connected: Bool, pickedAny: Bool, current: Step = .welcome, sawAccount: Bool = false) -> [Step] {
        var list: [Step] = [.welcome, .pick]
        if !connected || sawAccount { list.append(.account) }
        if connected || pickedAny || current <= .pick { list.append(.done) }
        return list
    }

    var steps: [Step] {
        Self.steps(connected: connected, pickedAny: !picked.isEmpty, current: current, sawAccount: sawAccount)
    }

    /// 1-based position and count, for "Step 2 of 4".
    var position: (index: Int, count: Int) {
        let list = steps
        return ((list.firstIndex(of: current) ?? 0) + 1, list.count)
    }

    var spokenPosition: String {
        let p = position
        return "Step \(p.index) of \(p.count)"
    }

    /// The steps behind the current one, for the navigation stack (welcome is its root).
    var path: [Step] {
        steps.filter { $0 != .welcome && $0 <= current }
    }

    /// "Get started", "Continue", "Open Markets".
    @discardableResult
    mutating func next() -> Outcome {
        let list = steps
        guard let index = list.firstIndex(of: current), index + 1 < list.count else {
            return .finished
        }
        move(to: list[index + 1])
        return .moved
    }

    /// "Skip" (top right) and "Not now": leave this step without acting on it.
    /// Skipping step 2 drops the picks, so the starter watchlist stays.
    @discardableResult
    mutating func skip() -> Outcome {
        if current == .pick { picked = [] }
        return next()
    }

    /// Back one step; nothing before the welcome.
    mutating func back() {
        let list = steps
        guard let index = list.firstIndex(of: current), index > 0 else { return }
        current = list[index - 1]
    }

    /// "I already have an account" on the welcome: straight to step 3 when it exists.
    mutating func jumpToAccount() {
        guard steps.contains(.account) else { return }
        move(to: .account)
    }

    /// The system navigation (edge swipe, back button) popped to this step.
    mutating func popped(to step: Step) {
        guard step < current, steps.contains(step) else { return }
        current = step
    }

    /// The phone's connection changed. Connecting on step 3 moves on by itself.
    @discardableResult
    mutating func setConnected(_ value: Bool) -> Outcome? {
        let was = connected
        connected = value
        if value && !was && current == .account { return next() }
        if !steps.contains(current) { return normalize() }
        return nil
    }

    /// After a relaunch: the saved step may no longer exist (the phone connected
    /// meanwhile). Stay if it does, else go to the next one that does.
    @discardableResult
    mutating func normalize() -> Outcome? {
        if current == .account && connected { return next() }
        let list = steps
        if list.contains(current) { return nil }
        if let later = list.first(where: { $0 > current }) {
            current = later
            return .moved
        }
        return .finished
    }

    /// Picking or un-picking a tile on step 2.
    mutating func toggle(_ symbol: String) {
        picked = StarterTiles.toggle(symbol, in: picked)
    }

    private mutating func move(to step: Step) {
        current = step
        if step == .account { sawAccount = true }
    }

    // MARK: Resume

    static let storageKey = "onboarding.steps.v1"

    /// The saved state, or a fresh one. `connected` is filled in by the caller.
    static func load(_ defaults: UserDefaults = .standard) -> OnboardingSteps {
        guard let data = defaults.data(forKey: storageKey),
              let saved = try? JSONDecoder().decode(OnboardingSteps.self, from: data)
        else { return OnboardingSteps() }
        return saved
    }

    func save(_ defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }

    static func clear(_ defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: storageKey)
    }

    /// Finished or skipped: the existing done flag (so a returning person, and
    /// anyone who finished the older flows, never sees it again), and no saved step.
    static func finish(_ defaults: UserDefaults = .standard) {
        OnboardingGate.markDone(defaults)
        clear(defaults)
    }
}
