import SwiftUI

// Lane calls (squad ios-chart, 2026-11-30): the call card, the stack list, the filter row
// and the plain-words note. Kit pieces only (cutCard, CutButtonStyle, kitLabel, fonts).

/// The card a tapped pin opens. The account's tally is always beside the call, the standing
/// line is the route's own words, and the post's words are never rewritten.
struct CallCard: View {
    let record: CalledRecord
    let placed: PlacedCall
    /// (1-based position, of) among this account's calls on this chart.
    let position: (Int, Int)?
    var onStep: (Int) -> Void = { _ in }
    var onClose: () -> Void = {}

    @State private var expanded = false
    private var call: CalledCall { placed.call }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("@\(record.profile.handle)")
                        .font(.ui(.headline, weight: .semibold))
                        .foregroundStyle(Palette.text)
                    Text(record.profile.name)
                        .font(.ui(.caption))
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                stepper
                Button(action: onClose) {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .semibold))
                        .frame(width: 44, height: 44)
                }
                .foregroundStyle(Palette.muted)
                .accessibilityLabel("Close the call")
            }
            .padding(.trailing, -10)
            .padding(.top, -8)

            Text(record.words.standing)
                .font(.ui(.caption))
                .foregroundStyle(record.verified == nil ? Palette.muted : Palette.up)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Text(CallWords.glyph(call.verdict) + " " + call.verdict.label)
                    .font(.ui(.subheadline, weight: .semibold))
                    .foregroundStyle(CallInk.color(call.verdict))
                Text(CallWords.judged(call))
                    .font(.mono(.subheadline))
                    .foregroundStyle(Palette.text)
                Spacer(minLength: 0)
                Text(CallWords.stance(call.stance)).kitLabel()
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Posted " + Self.when(call.date))
                    .font(.mono(.caption))
                    .foregroundStyle(Palette.muted)
                if placed.postedWhileClosed {
                    Text("Posted while the market was closed. Pinned on the next candle.")
                        .font(.ui(.caption))
                        .foregroundStyle(Palette.muted)
                }
                if call.wasAdded {
                    Text("Added by a viewer. Shown, not counted.")
                        .font(.ui(.caption))
                        .foregroundStyle(Palette.muted)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(call.text)
                    .font(.ui(.subheadline))
                    .foregroundStyle(Palette.text)
                    .lineLimit(expanded ? nil : 3)
                    .fixedSize(horizontal: false, vertical: true)
                if !expanded && call.text.count > 110 {
                    Button("More") { expanded = true }
                        .buttonStyle(CutButtonStyle(.quiet, flush: true))
                }
            }

            CallTallyRow(tally: record.tally)

            HStack(spacing: 10) {
                if let url = call.postURL {
                    Link(destination: url) { Text("Post on X").frame(maxWidth: .infinity) }
                        .buttonStyle(CutButtonStyle(.secondary))
                }
                NavigationLink {
                    CalledRecordScreen(handle: record.handle, symbol: record.symbol)
                } label: { Text("Full record").frame(maxWidth: .infinity) }
                    .buttonStyle(CutButtonStyle(.secondary))
            }
        }
        .cutCard(padding: 14)
        .onChange(of: call.postId) { expanded = false }
    }

    @ViewBuilder private var stepper: some View {
        if let (at, of) = position {
            HStack(spacing: 0) {
                Button { onStep(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                    .disabled(at <= 1)
                    .accessibilityLabel("Previous call")
                Text("\(at)/\(of)").font(.mono(.caption)).foregroundStyle(Palette.muted).monospacedDigit()
                Button { onStep(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                    .disabled(at >= of)
                    .accessibilityLabel("Next call")
            }
            .foregroundStyle(Palette.text)
        }
    }

    // Lane qa: through `Format` (one cached formatter each, not one per call per frame).
    static func day(_ date: Date) -> String { Format.utcDay(date) }

    static func when(_ date: Date) -> String { Format.utcWhen(date) }
}

/// Called it, missed, no real move, too early: side by side, the same size. Always with a call.
struct CallTallyRow: View {
    let tally: CalledTally

    var body: some View {
        HStack(spacing: 0) {
            cell(tally.right, "Called it", Palette.up)
            cell(tally.wrong, "Missed", Palette.down)
            cell(tally.flat, "No real move", Palette.muted)
            cell(tally.open, "Too early", Palette.muted)
        }
        .padding(.vertical, 8)
        .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 1) }
        .accessibilityElement(children: .combine)
    }

    private func cell(_ n: Int, _ words: String, _ ink: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(n)").font(.mono(.headline, weight: .semibold)).foregroundStyle(ink).monospacedDigit()
            Text(words).font(.ui(.caption2)).foregroundStyle(Palette.muted).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Several calls on one spot: a list to pick one from.
struct CallStackList: View {
    let members: [PlacedCall]
    var onPick: (PlacedCall) -> Void
    var onClose: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("\(members.count) calls here").kitLabel()
                Spacer()
                Button(action: onClose) { Image(systemName: "xmark").frame(width: 44, height: 44) }
                    .foregroundStyle(Palette.muted)
                    .accessibilityLabel("Close the list")
            }
            .padding(.top, -8)
            ForEach(members) { p in
                Button { onPick(p) } label: {
                    HStack(spacing: 10) {
                        Text(CallWords.glyph(p.call.verdict))
                            .font(.mono(.subheadline, weight: .bold))
                            .foregroundStyle(CallInk.color(p.call.verdict))
                            .frame(width: 18)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("@\(p.handle) · " + CallCard.day(p.call.date))
                                .font(.mono(.caption)).foregroundStyle(Palette.muted)
                            Text(p.call.text).font(.ui(.subheadline)).foregroundStyle(Palette.text).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Text(CallWords.move(p.call.judgedPct) + (p.call.verdict == .open ? " so far" : ""))
                            .font(.mono(.caption)).foregroundStyle(Palette.text)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(p.call.verdict.label), @\(p.handle), \(CallCard.when(p.call.date))")
            }
        }
        .cutCard(padding: 14)
    }
}

/// One row: whose calls are pinned, "All", and a switch to hide the pins. Chips are ordered by
/// handle, never by who was right; each wears its tally (called it·missed) once the record is in.
struct CallsFilterRow: View {
    let store: ChartCallsStore
    @Binding var pinsHidden: Bool

    var body: some View {
        // No accounts on this market: no row at all (the note under the chart says so).
        if !store.chips.isEmpty { row }
    }

    private var row: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Button { pinsHidden.toggle() } label: {
                    Image(systemName: pinsHidden ? "eye.slash" : "person.2.wave.2")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 30, height: 44, alignment: .leading)
                        .contentShape(Rectangle().inset(by: -7))
                }
                .foregroundStyle(pinsHidden ? Palette.muted : Palette.label)
                // Lane finish: a toggle with a state, not a label that flips.
                .accessibilityLabel("Calls on the chart")
                .accessibilityAddTraits(.isToggle)
                .accessibilityValue(pinsHidden ? "Off" : "On")
                .accessibilityIdentifier("calls.pins")
                if !pinsHidden {
                    ForEach(store.chips) { row in
                        chip(row)
                    }
                    if store.chips.count > 1 {
                        chipShell(on: store.showAll) { Text("All").font(.ui(.footnote, weight: .medium)) }
                            .onTapGesture { Haptics.tap(); store.setAll(!store.showAll) }
                            .accessibilityAddTraits(.isToggle)   // lane qa: a toggle with a state
                            .accessibilityLabel("All accounts")
                            .accessibilityValue(store.showAll ? "On" : "Off")
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func chip(_ row: PlottedRow) -> some View {
        let on = !store.showAll && store.chosen.contains(row.handle)
        return chipShell(on: on) {
            HStack(spacing: 6) {
                Text("@\(row.handle)").font(.ui(.footnote, weight: .medium))
                if let t = store.record(row.handle)?.tally {
                    HStack(spacing: 0) {
                        Text("\(t.right)").foregroundStyle(Palette.up)
                        Text("·").foregroundStyle(Palette.muted)
                        Text("\(t.wrong)").foregroundStyle(Palette.down)
                    }
                    .font(.mono(.caption, weight: .semibold))
                } else if case .scanning? = store.records[row.handle] {
                    Text("reading").font(.mono(.caption)).foregroundStyle(Palette.muted)
                }
            }
        }
        .onTapGesture { Haptics.tap(); Task { await store.choose(row.handle) } }
        .accessibilityAddTraits(.isToggle)   // lane qa: a toggle with a state
        .accessibilityLabel(Self.spoken(row, tally: store.record(row.handle)?.tally, on: false))
        .accessibilityValue(on ? "On" : "Off")
        .accessibilityIdentifier("calls.chip.\(row.handle)")
    }

    private func chipShell<L: View>(on: Bool, @ViewBuilder _ label: () -> L) -> some View {
        label()
            .foregroundStyle(Palette.text)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            // Lane polish: the same chip as the studies row (32 points in a 44-point target, the kit's picked state).
            .background {
                CutCorner(cut: 7).fill(on ? Palette.violet.opacity(0.16) : Color.clear)
                    .overlay(CutCorner(cut: 7).strokeBorder(on ? Palette.violet : Palette.hairline, lineWidth: 1))
                    .padding(.vertical, 6)
            }
            .contentShape(Rectangle())
    }

    static func spoken(_ row: PlottedRow, tally: CalledTally?, on: Bool) -> String {
        var s = "@\(row.handle)"
        if let t = tally { s += ", called it \(t.right), missed \(t.wrong), no real move \(t.flat), too early \(t.open)" }
        return s + (on ? ", pinned" : "")
    }
}

/// The plain-words line under the chart.
struct CallsNoteView: View {
    let note: CallsNote

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(note.text).font(.ui(.footnote)).foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            if note.howItWorks {
                Link("How Called it works", destination: Site.base.appending(path: "docs/called-it"))
                    .font(.ui(.footnote, weight: .semibold))
                    .foregroundStyle(Palette.violet)
                    .frame(minHeight: 44)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
    }
}
