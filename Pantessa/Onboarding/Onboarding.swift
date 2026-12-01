import SwiftUI

/// What the first-run flows share: which flow is on screen, and the market a
/// link opened. Lives in `RootView`'s onboarding block.
@MainActor
@Observable
final class Onboarding {
    /// The flow on screen (A or B as a cover), nil when none.
    var showing: OnboardingFlow?
    /// The chart a market link opened, shown as a cover.
    var arrival: MarketLink?
    /// The quiet "keep it?" card, once the person has looked at the chart.
    var arrivalCardSymbol: String?

    /// What this launch was going to show, decided at start.
    private var planned: OnboardingFlow?
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        var requested: OnboardingFlow?
        #if DEBUG
        if DebugLaunch.resetOnboarding { OnboardingGate.reset(defaults) }
        requested = DebugLaunch.onboarding.flatMap(OnboardingFlow.init(rawValue:))
        #endif
        planned = OnboardingGate.flow(
            hasOnboarded: OnboardingGate.hasOnboarded(defaults),
            requested: requested,
            openedByLink: false
        )
        #if DEBUG
        if let symbol = DebugLaunch.arrive, let link = MarketLink(url: URL(string: "pantessa://t/\(symbol)")!) {
            arrive(link)
        }
        #endif
    }

    /// Called a moment after launch, so a link that opened the app cold
    /// (delivered just after the first frame) wins over flow A.
    func startPlanned() {
        guard arrival == nil, showing == nil, let planned, planned != .c else { return }
        showing = planned
    }

    /// A market link: the chart, at once, with no questions.
    func arrive(_ link: MarketLink) {
        let firstRun = OnboardingGate.flow(
            hasOnboarded: OnboardingGate.hasOnboarded(defaults),
            requested: nil,
            openedByLink: true
        ) == .c || planned == .c
        showing = nil
        planned = nil
        arrivalCardSymbol = nil
        arrival = link
        if firstRun { OnboardingGate.markDone(defaults) }
    }

    /// The person left the chart, or looked long enough: offer the card once.
    func offerCard(for symbol: String) {
        if arrivalCardSymbol == nil { arrivalCardSymbol = symbol }
    }

    func dismissCard() {
        arrivalCardSymbol = nil
    }

    /// Finished or skipped: never shown again on this iPhone.
    func finish() {
        OnboardingGate.markDone(defaults)
        planned = nil
        showing = nil
    }
}

/// The chart a link opened, full screen, with a close button. After a few
/// seconds of looking, one quiet card appears at the bottom.
struct ArrivalView: View {
    let link: MarketLink

    @Environment(Onboarding.self) private var onboarding
    @Environment(MarketsStore.self) private var markets
    @Environment(\.dismiss) private var dismiss

    @State private var cardShown = false
    /// The person closed the card with its own button: do not offer it again.
    @State private var answered = false

    private var market: Market {
        markets.catalog.market(link.symbol) ?? Market(symbol: link.symbol, name: link.symbol)
    }

    var body: some View {
        NavigationStack {
            // Lane extras: an `x/<handle>/<SYM>` link opens that account's
            // "Called it" record; a `t/<SYM>` link opens the chart.
            Group {
                switch link.destination {
                case .chart:
                    ChartScreen(market: market)
                case .record(let handle, let symbol):
                    CalledRecordScreen(handle: handle, symbol: symbol)
                }
            }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
                            .accessibilityLabel(link.handle == nil ? "Close chart" : "Close record")
                    }
                }
        }
        .safeAreaInset(edge: .bottom) {
            if cardShown {
                KeepCard(symbol: link.symbol, from: link.handle) {
                    answered = true
                    withAnimation(Motion.reduce ? nil : Motion.lock) { cardShown = false }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .transition(Motion.reduce ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .task {
            try? await Task.sleep(for: .seconds(4))
            withAnimation(Motion.reduce ? nil : Motion.drop) { cardShown = true }
            #if DEBUG
            // `-arriveLeave YES`: close the chart a moment later, to see the card on Markets.
            if UserDefaults.standard.bool(forKey: "arriveLeave") {
                try? await Task.sleep(for: .seconds(1))
                dismiss()
            }
            #endif
        }
        .onDisappear {
            // Left the chart before answering: the card waits on Markets.
            if !answered {
                onboarding.offerCard(for: link.symbol)
            }
        }
    }
}

/// "Keep ETH on your watchlist", and second, "See your links: connect".
struct KeepCard: View {
    let symbol: String
    var from: String? = nil
    let done: () -> Void

    @Environment(Onboarding.self) private var onboarding
    @Environment(MarketsStore.self) private var markets
    @Environment(Account.self) private var account
    @State private var connecting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(from.map { "From @\($0)" } ?? "Opened from a link")
                    .kitLabel()
                Spacer()
                Button {
                    onboarding.dismissCard()
                    done()
                } label: {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .foregroundStyle(Palette.muted)
                .accessibilityLabel("Not now")
                .padding(.vertical, -12)
                .padding(.trailing, -12)
            }

            if markets.isWatched(symbol) {
                Label("\(symbol) is on your watchlist", systemImage: "checkmark")
                    .font(.ui(.subheadline, weight: .semibold))
                    .foregroundStyle(Palette.up)
            } else {
                Button(action: keep) {
                    Text("Keep \(symbol) on your watchlist").frame(maxWidth: .infinity)
                }
                .buttonStyle(CutButtonStyle(.primary))
            }

            if !account.isConnected {
                Button("See your links: connect") {
                    connecting = true
                }
                .buttonStyle(CutButtonStyle(.quiet, flush: true))
            }
        }
        .cutCard()
        .accountFlow(isPresented: $connecting, reason: .links)
        #if DEBUG
        // Lane extras: `-arriveKeep YES` presses "Keep" as soon as the card shows.
        .task {
            if UserDefaults.standard.bool(forKey: "arriveKeep"), !markets.isWatched(symbol) { keep() }
        }
        #endif
    }

    private func keep() {
        markets.setWatchlist(KeepLinked.watchlist(keeping: symbol, current: markets.watched.map(\.symbol)))
        Haptics.success()
    }
}

/// `fullScreenCover(item:)` needs an Identifiable.
struct ArrivalItem: Identifiable {
    let link: MarketLink
    var id: String { link.symbol + (link.handle ?? "") }
}
