import SwiftUI

/// Flow A: no account. Tap the markets you want to follow; each one drops
/// into a small mosaic that becomes the watchlist. Groups are alphabetical:
/// nothing here is ranked or recommended.
struct PickTilesView: View {
    let finish: () -> Void

    @Environment(MarketsStore.self) private var markets
    @State private var picked: [String] = []
    /// Lane extras: after "Done", the picked tiles assemble once as the hand-off into Markets.
    @State private var handingOff = false

    var body: some View {
        NavigationStack {
            ScrollView {
                TilePicker(
                    title: "Pick what you want to follow",
                    subtitle: "Tap a tile to add it to your watchlist. Prices are live. No account needed.",
                    picked: $picked
                )
                .padding(20)
            }
            .background(Palette.background)
            .safeAreaInset(edge: .bottom) {
                TileTray(picked: picked) {
                    Button(action: done) {
                        Text(picked.isEmpty ? "Keep the starter list" : "Done")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(CutButtonStyle(.primary))
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Skip") { finish() }
                        .accessibilityLabel("Skip and keep the starter watchlist")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .overlay {
                if handingOff {
                    ZStack {
                        Palette.background.ignoresSafeArea()
                        PickedMosaic(count: picked.count)
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .transition(.opacity)
                }
            }
            #if DEBUG
            .task {
                if UserDefaults.standard.bool(forKey: "pickDone") {
                    try? await Task.sleep(for: .milliseconds(600 + 350 * DebugLaunch.pickTiles.count))
                    done()
                }
            }
            #endif
        }
    }

    private func done() {
        guard !handingOff else { return }
        if !picked.isEmpty { markets.setWatchlist(picked) }
        Haptics.success()
        // Lane extras: one short assembly of the picked tiles, then Markets.
        // Skipped with Reduce Motion, and when nothing was picked.
        guard !picked.isEmpty, !Motion.reduce else { return finish() }
        withAnimation(.easeOut(duration: 0.12)) { handingOff = true }
        Task {
            try? await Task.sleep(for: .seconds(Self.handOffTime))
            finish()
        }
    }

    /// Under a second in all: the tiles lock by ~0.6 s.
    static let handOffTime: Double = 0.7
}

/// The picker itself: a heading, the market tiles in alphabetical groups, the
/// quiet note. Shared by flow A and step 2 of the stepped first run.
struct TilePicker: View {
    let title: String
    let subtitle: String
    @Binding var picked: [String]
    /// Step 2 hands focus to its heading when it appears.
    var headingFocus: AccessibilityFocusState<Bool>.Binding? = nil
    /// "Step 2 of 4", read with the heading.
    var position: String? = nil

    @Environment(MarketsStore.self) private var markets
    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 10)]

    private var groups: [(title: String, markets: [Market])] {
        StarterTiles.markets(in: markets.catalog)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                heading
                Text(subtitle)
                    .font(.ui(.body))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ForEach(groups, id: \.title) { group in
                VStack(alignment: .leading, spacing: 10) {
                    Text(group.title).kitLabel()
                        .accessibilityAddTraits(.isHeader)
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(group.markets) { market in
                            PickTile(
                                market: market,
                                quote: markets.quotes[market.symbol],
                                picked: picked.contains(market.symbol)
                            ) { toggle(market.symbol) }
                        }
                    }
                }
            }

            Text("Prices can lag the market. Nothing here is investment advice.")
                .font(.ui(.footnote))
                .foregroundStyle(Palette.muted)
        }
        .task {
            // One read of prices for the tiles; the app's own polling takes over on Markets.
            await markets.refresh(groups.flatMap { $0.markets.map(\.symbol) })
        }
        #if DEBUG
        .task {
            for symbol in DebugLaunch.pickTiles where !picked.contains(symbol) {
                try? await Task.sleep(for: .milliseconds(350))
                toggle(symbol)
            }
        }
        #endif
    }

    @ViewBuilder
    private var heading: some View {
        let text = Text(title)
            .font(.display(28))
            .foregroundStyle(Palette.text)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .accessibilityValue(position ?? "")
        if let headingFocus {
            text.accessibilityFocused(headingFocus)
        } else {
            text
        }
    }

    private func toggle(_ symbol: String) {
        let adding = !picked.contains(symbol)
        withAnimation(Motion.reduce ? nil : Motion.drop) {
            picked = StarterTiles.toggle(symbol, in: picked)
        }
        if adding { Haptics.lock() } else { Haptics.tap() }
    }
}

/// The person's mosaic at the bottom of the picker: empty slots as hairline
/// squares, picked markets dropping in from above and locking into place,
/// then whatever buttons the caller puts under it.
struct TileTray<Actions: View>: View {
    let picked: [String]
    @ViewBuilder let actions: () -> Actions

    private static var traySlots: Int { 10 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(picked.isEmpty ? "Your watchlist" : "Your watchlist · \(picked.count)")
                    .kitLabel()
                Spacer()
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(picked.isEmpty ? "Your watchlist is empty" : "Your watchlist: \(picked.joined(separator: ", "))")

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 6) {
                ForEach(0..<max(Self.traySlots, picked.count), id: \.self) { index in
                    ZStack {
                        CutCorner(cut: 6)
                            .strokeBorder(Palette.line, lineWidth: 1)
                        if index < picked.count {
                            let symbol = picked[index]
                            TrayStone(symbol: symbol, index: index)
                                .id(symbol)
                                .transition(Motion.reduce
                                    ? .opacity
                                    : .asymmetric(insertion: .offset(y: -70).combined(with: .opacity), removal: .opacity))
                        }
                    }
                    .aspectRatio(2.0, contentMode: .fit)
                }
            }
            .accessibilityHidden(true)

            actions()
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 8)
        .background(Palette.background)
        .overlay(alignment: .top) { Rectangle().fill(Palette.line).frame(height: 0.5) }
    }
}

/// The picked tiles, in their tray colours, dropping into one block: the
/// hand-off of flow A and the summary of "You're set". Decorative.
struct PickedMosaic: View {
    let count: Int
    var maxSide: CGFloat = 44
    var maxWidth: CGFloat = 300

    var body: some View {
        let sweep = Palette.tileSweep
        let colours = (0..<max(count, 1)).map { sweep[$0 % sweep.count] }
        // One row, exactly one tile per pick (MosaicView fills its whole grid).
        let side = min(maxSide, maxWidth / CGFloat(max(count, 1)))
        MosaicView(columns: max(count, 1), rows: 1, palette: colours, assembled: true, seed: UInt64(count))
            .frame(width: CGFloat(max(count, 1)) * side, height: side)
            .accessibilityHidden(true)
    }
}

/// One stone in the tray, in a decorative tile colour (never near a price).
private struct TrayStone: View {
    let symbol: String
    let index: Int

    var body: some View {
        let sweep = Palette.tileSweep
        let colour = sweep.isEmpty ? Palette.violet : sweep[index % sweep.count]
        CutCorner(cut: 6)
            .fill(colour)
            .overlay(
                Text(symbol)
                    .font(.mono(.caption2, weight: .semibold))
                    .foregroundStyle(Color.black)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 3)
            )
    }
}

/// A market tile in the picker. Picked = violet edge and a check.
private struct PickTile: View {
    let market: Market
    let quote: Quote?
    let picked: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(market.symbol)
                        .font(.mono(.headline, weight: .semibold))
                        .foregroundStyle(Palette.text)
                    Spacer(minLength: 0)
                    Image(systemName: picked ? "checkmark.square.fill" : "plus")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(picked ? Palette.violet : Palette.muted)
                }
                Text(market.name)
                    .font(.ui(.caption))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Text(quote.map { Format.price($0.last, symbol: market.symbol) } ?? "–")
                    .font(.mono(.subheadline, weight: .medium))
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Delta(quote?.chgPct)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
            .background(picked ? Palette.violet.opacity(0.12) : Palette.surface)
            .clipShape(CutCorner(cut: 10))
            .overlay(CutCorner(cut: 10).strokeBorder(picked ? Palette.violet : Palette.line, lineWidth: picked ? 2 : 1))
            .contentShape(CutCorner(cut: 10))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityHint(picked ? "Removes it from your watchlist" : "Adds it to your watchlist")
        .accessibilityAddTraits(picked ? [.isButton, .isSelected] : .isButton)
    }

    private var accessibilityText: String {
        var parts = [market.symbol, market.name]
        if let quote {
            parts.append(Format.price(quote.last, symbol: market.symbol))
            parts.append(Format.percent(quote.chgPct))
        }
        return parts.joined(separator: ", ")
    }
}
