import SwiftUI
import UIKit

/// What appears when a price on the chart is pressed, or a level is tapped: a compact
/// cut card near the bottom of the chart. The price in large mono with its distance from
/// the last price, and at most four short actions. No "alert me": the app cannot deliver
/// one while closed.
struct PriceActionCard: View {
    @Bindable var model: LevelsModel
    let last: Double?
    /// The visible price range, for the − / + step when moving a level.
    let visibleRange: ClosedRange<Double>?

    @State private var copied = false

    var body: some View {
        if let press = model.press {
            VStack(alignment: .leading, spacing: 10) {
                header(press)
                if let message = model.message {
                    Text(message).font(.ui(.footnote)).foregroundStyle(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if press.moving, let range = visibleRange {
                    mover(press, range: range)
                } else {
                    actions(press)
                }
            }
            // Lane polish: the call card's surface and rhythm; the level's violet stays on the chart.
            .cutCard(padding: 14)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Price \(Format.price(press.price, symbol: model.symbol))")
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func header(_ press: LevelsModel.Press) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(press.level == nil ? "Price" : "Your level").kitLabel()
                Text(Format.price(press.price, symbol: model.symbol))
                    .font(.mono(.title2))
                    .monospacedDigit()
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .contentTransition(.numericText())
                    .contextMenu { Button("Copy price", systemImage: "doc.on.doc") { copy(press.price) } }
                    .accessibilityIdentifier("levels.card.price")
                HStack(spacing: 6) {
                    if let last {
                        Text("\(LevelMath.distanceLabel(price: press.price, last: last)) from \(Format.price(last, symbol: model.symbol))")
                            .font(.mono(.footnote))
                            .foregroundStyle(Palette.muted)
                            .accessibilityLabel(LevelMath.distanceSpoken(price: press.price, last: last))
                    }
                    if let pressed = press.pressed {
                        Button("Use \(Format.price(pressed, symbol: model.symbol))") { model.usePressedPrice() }
                            .font(.mono(.footnote))
                            .foregroundStyle(Palette.violet)
                            .accessibilityHint("The card snapped to a round number or a candle's high or low")
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
            Button { withAnimation(Motion.lock) { model.dismissCard() } } label: {
                Image(systemName: "xmark").font(.body.weight(.semibold)).frame(width: 44, height: 44)
            }
            .foregroundStyle(Palette.muted)
            .accessibilityLabel("Close")
            .padding(.top, -10).padding(.trailing, -10)
        }
    }

    @ViewBuilder
    private func actions(_ press: LevelsModel.Press) -> some View {
        let symbol = model.symbol
        VStack(spacing: 6) {
            // Two choices side by side.
            HStack(spacing: 8) {
                if press.level == nil {
                    Button { withAnimation(Motion.lock) { model.keep() } } label: { short("Keep this level") }
                        .buttonStyle(CutButtonStyle(.primary))
                        .accessibilityIdentifier("levels.keep")
                    Button { model.measureFromHere() } label: { short("Measure from here") }
                        .buttonStyle(CutButtonStyle(.secondary))
                        .accessibilityIdentifier("levels.measure")
                } else {
                    Button { model.startMoving() } label: { short("Move it") }
                        .buttonStyle(CutButtonStyle(.secondary))
                        .disabled(visibleRange == nil)
                    Button { withAnimation(Motion.lock) { model.remove() } } label: { short("Remove") }
                        .buttonStyle(CutButtonStyle(.secondary))
                        .accessibilityLabel("Remove this level")
                }
            }
            // One row of quiet actions under a hairline: the hand-off left, the other right.
            Rectangle().fill(Palette.hairline).frame(height: 1).padding(.top, 6)
            HStack(spacing: 8) {
                // The hand-off, exactly as the chart's own trade button: the site's chart page
                // in Safari. The site's ask-in-a-link (`/chat?prompt=`) needs a size the app
                // would have to choose, so no sentence rides along. See levels.md.
                Link(destination: Site.chart(symbol)) {
                    HStack(spacing: 5) {
                        Text("Trade \(symbol) on pantessa.com")
                        Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .semibold))
                    }
                    .font(.ui(.subheadline, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                }
                .buttonStyle(CutButtonStyle(.quiet, flush: true))
                .accessibilityLabel("Trade \(symbol) on pantessa.com")
                .accessibilityHint("Opens pantessa.com in Safari")
                Spacer(minLength: 8)
                if press.level == nil {
                    Button { copy(press.price) } label: {
                        Text(copied ? "Copied" : "Copy price").font(.ui(.subheadline, weight: .semibold)).lineLimit(1).fixedSize()
                    }
                    .buttonStyle(CutButtonStyle(.quiet, flush: true))
                } else {
                    // On a kept level the fourth action is measuring; copying stays on the price's menu.
                    Button { model.measureFromHere() } label: {
                        Text("Measure from here").font(.ui(.subheadline, weight: .semibold)).lineLimit(1).fixedSize()
                    }
                    .buttonStyle(CutButtonStyle(.quiet, flush: true))
                    .accessibilityIdentifier("levels.measure")
                }
            }
        }
    }

    private func short(_ words: String) -> some View {
        Text(words)
            .font(.ui(.subheadline, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity)
    }

    private func mover(_ press: LevelsModel.Press, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
        Text("Steps of \(Format.price(LevelMath.roundStep(span: range.upperBound - range.lowerBound)))").kitLabel()
        HStack(spacing: 8) {
            Button { model.nudge(-1, visibleRange: range) } label: {
                Image(systemName: "minus").frame(maxWidth: .infinity)
            }
            .buttonStyle(CutButtonStyle(.secondary))
            .accessibilityLabel("Lower by \(Format.price(LevelMath.roundStep(span: range.upperBound - range.lowerBound)))")
            Button { model.nudge(1, visibleRange: range) } label: {
                Image(systemName: "plus").frame(maxWidth: .infinity)
            }
            .buttonStyle(CutButtonStyle(.secondary))
            .accessibilityLabel("Raise by \(Format.price(LevelMath.roundStep(span: range.upperBound - range.lowerBound)))")
            Button { withAnimation(Motion.lock) { model.dismissCard() } } label: {
                Text("Done").frame(maxWidth: .infinity)
            }
            .buttonStyle(CutButtonStyle(.primary))
        }
        }
    }

    private func copy(_ price: Double) {
        UIPasteboard.general.string = Format.price(price, symbol: model.symbol)
        copied = true
        Haptics.tap()
        UIAccessibility.post(notification: .announcement, argument: "Copied \(Format.price(price, symbol: model.symbol))")
    }
}

/// The measure tool's numbers, over the top of the chart, with a "Done" chip.
struct MeasureReadout: View {
    @Bindable var model: LevelsModel
    let candles: [Candle]
    let timeframe: Timeframe
    /// Stocks show trading time against calendar time when they differ.
    var showsCalendar: Bool = true

    var body: some View {
        if let measure = model.measure {
            HStack(spacing: 8) {
                Group {
                    if let to = measure.to {
                        let m = Measurement(from: measure.from, to: to, candles: candles, timeframe: timeframe)
                        let parts = showsCalendar ? m.parts : Array(m.parts.prefix(3)) + [Measurement.duration(m.tradingSeconds)]
                        (Text(parts[0] + " · " + parts[1]).foregroundColor(m.change == 0 ? Palette.text : Palette.change(m.change))
                         + Text(" · " + parts.dropFirst(2).joined(separator: " · ")).foregroundColor(Palette.text))
                    } else {
                        Text("From \(Format.price(measure.from.price, symbol: model.symbol)). Press and drag to the second point.")
                            .foregroundColor(Palette.muted)
                    }
                }
                .font(.mono(.caption))
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("levels.measure.readout")
                Button("Done") { model.clearMeasure() }
                    .buttonStyle(CutButtonStyle(.secondary))
                    .accessibilityHint("Clears the measure")
            }
            .padding(.leading, 10)
            .padding(.vertical, 2)
            .background(Palette.background.opacity(0.92), in: CutCorner(cut: 8))
            .overlay { CutCorner(cut: 8).strokeBorder(Palette.violet.opacity(0.6), lineWidth: 1) }
        }
    }
}

/// "ETH crossed $1,650.00." once, quietly, while the app is open.
struct CrossingBanner: View {
    @Bindable var model: LevelsModel

    var body: some View {
        if let banner = model.banner {
            HStack(spacing: 10) {
                Tile(Palette.violet, size: 14).accessibilityHidden(true)
                Text(banner).font(.ui(.subheadline, weight: .semibold)).foregroundStyle(Palette.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { model.dismissBanner() } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                }
                .foregroundStyle(Palette.muted)
                .accessibilityLabel("Dismiss")
            }
            .padding(.leading, 12)
            .background(Palette.surface, in: CutCorner(cut: 8))
            .overlay { CutCorner(cut: 8).strokeBorder(Palette.violet, lineWidth: 1) }
            .transition(.move(edge: .top).combined(with: .opacity))
            .accessibilityElement(children: .combine)
            .accessibilityAction(.escape) { model.dismissBanner() }   // lane finish: the scrub dismisses it
            .onAppear { UIAccessibility.post(notification: .announcement, argument: banner) }
        }
    }
}

/// This market's levels as rows under the chart, nearest to the last price first. An
/// expandable row, no sheet: levels far off screen stay reachable, and VoiceOver can
/// add, read and remove a level here without any chart gesture.
struct LevelsList: View {
    @Bindable var model: LevelsModel
    let last: Double?
    @State private var open = false

    var body: some View {
        let levels = model.store.nearest(for: model.symbol, last: last)
        VStack(spacing: 0) {
            Button { withAnimation(Motion.lock) { open.toggle() } } label: {
                HStack {
                    Text("Your levels").font(.ui(.subheadline, weight: .semibold)).foregroundStyle(Palette.text)
                    Text("\(levels.count)").font(.mono(.subheadline)).foregroundStyle(Palette.muted)
                    Spacer()
                    Image(systemName: open ? "chevron.up" : "chevron.down").foregroundStyle(Palette.muted)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Your levels, \(levels.count)")
            .accessibilityHint(open ? "Hides the list" : "Shows the list")
            .accessibilityIdentifier("levels.list.toggle")

            if open {
                if levels.isEmpty {
                    Text("Press a price on the chart to keep it as a level.")
                        .font(.ui(.footnote)).foregroundStyle(Palette.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 8)
                } else {
                    List {
                        ForEach(levels) { level in
                            row(level)
                                .listRowInsets(EdgeInsets())
                                .listRowBackground(Palette.background)
                                .listRowSeparatorTint(Palette.hairline)
                                .swipeActions(edge: .trailing) {
                                    Button("Remove", role: .destructive) { withAnimation { model.remove(level.id) } }
                                }
                                .accessibilityAction(named: "Remove") { model.remove(level.id) }
                        }
                    }
                    .listStyle(.plain)
                    .scrollDisabled(true)
                    .scrollContentBackground(.hidden)
                    .frame(height: CGFloat(levels.count) * 62)
                }
                if let last, model.store.level(near: last, for: model.symbol) == nil {
                    Button("Keep the last price, \(Format.price(last, symbol: model.symbol))") {
                        if case .atCap = model.store.add(last, for: model.symbol) { model.message = LevelStore.capMessage }
                    }
                    .buttonStyle(CutButtonStyle(.quiet, flush: true))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .disabled(levels.count >= LevelStore.cap)
                }
            }
        }
        .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
        .onAppear {
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "levelsListOpen") { open = true }
            #endif
        }
    }

    private func row(_ level: Level) -> some View {
        HStack(spacing: 10) {
            Rectangle().fill(Palette.violet).frame(width: 10, height: 1.5).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(Format.price(level.price, symbol: model.symbol)).font(.mono(.body)).foregroundStyle(Palette.text)
                Text(level.note ?? "Set \(Format.day(level.setAt))").font(.ui(.caption)).foregroundStyle(Palette.muted).lineLimit(1)
            }
            Spacer()
            if let last {
                Text(LevelMath.distanceLabel(price: level.price, last: last)).font(.mono(.subheadline)).foregroundStyle(Palette.muted)
            }
        }
        .frame(minHeight: 62)
        .padding(.horizontal, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Level \(Format.price(level.price, symbol: model.symbol))" + (last.map { ", " + LevelMath.distanceSpoken(price: level.price, last: $0) } ?? ""))
    }
}
