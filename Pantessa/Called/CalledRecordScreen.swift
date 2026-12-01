import SwiftUI

/// One public X account's record on one market, as the site's "Called it"
/// judges it: each post about the market, and what the price did next.
/// The one entry point a deep link or a coordinator routes to.
struct CalledRecordScreen: View {
    let handle: String
    let symbol: String

    @State private var phase: Phase = .loading

    enum Phase: Equatable {
        case loading
        case loaded(RecordResponse)
        case failed(String)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                switch phase {
                case .loading:
                    MosaicLoader()
                        .frame(maxWidth: .infinity)
                        .padding(.top, 80)
                        .accessibilityLabel("Loading the record")
                case .failed(let message):
                    notice(title: "The record did not load", detail: message)
                case .loaded(.ready(let record)):
                    CalledRecordBody(record: record)
                case .loaded(.unscanned(let reason)):
                    notice(
                        title: "No record for @\(handle) on \(symbol) yet",
                        detail: reason ?? "Nobody has plotted this account on this market."
                    )
                case .loaded(.scanning(let progress)):
                    notice(title: "Being read now", detail: "\(progress). Pull down in a minute.")
                case .loaded(.refused(let reason)):
                    notice(title: "No record here", detail: reason)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .debugScrollBottom()
        .background(Palette.background)
        .navigationTitle("Called it")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: Site.calledRecord(handle: handle, symbol: symbol)) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
            }
        }
        .refreshable { await load() }
        .task { await load() }
    }

    private func load() async {
        do {
            phase = .loaded(try await APIClient.shared.calledRecord(handle: handle, symbol: symbol))
        } catch is CancellationError {
            return
        } catch let error as APIError {
            phase = .failed(error.message)
        } catch {
            phase = .failed(APIError.offline.message)
        }
    }

    private func notice(title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.ui(.headline, weight: .semibold))
                .foregroundStyle(Palette.text)
            Text(detail)
                .font(.ui(.subheadline))
                .foregroundStyle(Palette.muted)
            Link("Open on pantessa.com", destination: Site.calledRecord(handle: handle, symbol: symbol))
                .font(.ui(.subheadline, weight: .semibold))
                .foregroundStyle(Palette.violet)
                .frame(minHeight: 44)
        }
        .cutCard()
        .padding(.top, 16)
    }
}

/// The record itself: tally first, then the calls newest first.
struct CalledRecordBody: View {
    let record: CalledRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            header
            if record.scanned { tally }
            VStack(alignment: .leading, spacing: 0) {
                Text("Calls, newest first")
                    .kitLabel()
                    .padding(.bottom, 4)
                ForEach(record.newestFirst) { call in
                    CallRow(call: call)
                    Rectangle().fill(Palette.hairline).frame(height: 1)
                }
            }
            footer
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("@\(record.handle) on \(record.symbol)")
                .font(.display(28))
                .foregroundStyle(Palette.text)
                .accessibilityAddTraits(.isHeader)
            Text(record.profile.name)
                .font(.ui(.subheadline))
                .foregroundStyle(Palette.muted)
            // The route's own standing line, verified or not, word for word.
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if record.verified != nil {
                    Image(systemName: "checkmark.seal.fill").foregroundStyle(Palette.up)
                }
                Text(record.words.standing)
                    .font(.ui(.footnote))
                    .foregroundStyle(record.verified != nil ? Palette.text : Palette.muted)
            }
            .padding(.top, 4)
        }
        .padding(.top, 12)
    }

    /// Hits and misses side by side, always.
    private var tally: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                TallyCell(count: record.tally.right, label: CallVerdict.right.label, color: Palette.up)
                TallyCell(count: record.tally.wrong, label: CallVerdict.wrong.label, color: Palette.down)
                TallyCell(count: record.tally.flat, label: CallVerdict.flat.label, color: Palette.text)
                TallyCell(count: record.tally.open, label: CallVerdict.open.label, color: Palette.muted)
            }
            Text(record.words.headline)
                .font(.ui(.footnote))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .cutCard()
        .accessibilityElement(children: .combine)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let coverage = record.words.coverage { Text(coverage) }
            if let added = record.words.added { Text(added) }
            Text(record.words.method)
            Text("A record of past posts. Nothing here is investment advice.")
            Link("See the record on pantessa.com", destination: Site.calledRecord(handle: record.handle, symbol: record.symbol))
                .font(.ui(.footnote, weight: .semibold))
                .foregroundStyle(Palette.violet)
                .frame(minHeight: 44)
        }
        .font(.ui(.footnote))
        .foregroundStyle(Palette.muted)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct TallyCell: View {
    let count: Int
    let label: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(count)")
                .font(.mono(.title2, weight: .semibold))
                .foregroundStyle(color)
            Text(label)
                .font(.ui(.caption))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct CallRow: View {
    let call: CalledCall
    @State private var expanded = false

    private var verdictColor: Color {
        switch call.verdict {
        case .right: return Palette.up
        case .wrong: return Palette.down
        case .flat: return Palette.text
        case .open: return Palette.muted
        }
    }

    /// The move the verdict was read from, signed, from the site's fraction.
    private var move: String {
        Format.percent(call.judgedPct * 100)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(call.date.formatted(.dateTime.day().month(.abbreviated).year()))
                    .font(.mono(.caption))
                    .foregroundStyle(Palette.muted)
                Text(call.stance == "bull" ? "BULL" : "BEAR")
                    .font(.mono(.caption2, weight: .medium))
                    .foregroundStyle(Palette.muted)
                Spacer()
                Text(call.verdict.label)
                    .font(.ui(.caption, weight: .semibold))
                    .foregroundStyle(verdictColor)
                Text(move)
                    .font(.mono(.caption, weight: .medium))
                    .foregroundStyle(Palette.change(call.judgedPct))
            }
            if let target = call.target {
                Text("Named a level: \(target.stated)")
                    .font(.ui(.caption))
                    .foregroundStyle(Palette.muted)
            }
            // The post's own words, never rewritten. Long ones clamp.
            Text(call.text)
                .font(.ui(.subheadline))
                .foregroundStyle(Palette.text)
                .lineLimit(expanded ? nil : 4)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 16) {
                if call.text.count > 180 || call.text.filter({ $0 == "\n" }).count > 3 {
                    Button(expanded ? "less" : "more") { expanded.toggle() }
                        .font(.ui(.footnote, weight: .semibold))
                        .foregroundStyle(Palette.violet)
                        .frame(minHeight: 44)
                }
                if let url = call.postURL {
                    Link("Post on X", destination: url)
                        .font(.ui(.footnote))
                        .foregroundStyle(Palette.violet)
                        .frame(minHeight: 44)
                }
                if call.wasAdded {
                    Text("Pasted by a viewer, not counted")
                        .font(.ui(.caption))
                        .foregroundStyle(Palette.muted)
                }
            }
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .contain)
    }
}

/// On the chart: the accounts whose calls are plotted on this market, each a
/// way into its record. Draws nothing when there are none.
struct CalledOnChart: View {
    let symbol: String
    @State private var rows: [PlottedRow] = []

    var body: some View {
        // A VStack, not a Group: a Group with no rows has no child to carry
        // the task, so the read would never start.
        VStack(alignment: .leading, spacing: 0) {
            if !rows.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Called it on X")
                        .kitLabel()
                        .padding(.bottom, 4)
                    ForEach(rows.prefix(5)) { row in
                        NavigationLink {
                            CalledRecordScreen(handle: row.handle, symbol: row.symbol)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("@\(row.handle)")
                                        .font(.ui(.subheadline, weight: .semibold))
                                        .foregroundStyle(Palette.text)
                                    if let name = row.name {
                                        Text(name).font(.ui(.caption)).foregroundStyle(Palette.muted).lineLimit(1)
                                    }
                                }
                                Spacer()
                                // No count here: the list's `calls` counts labeled posts,
                                // which is not the record's tally (98 vs 63 for dcinvestor
                                // on ETH), so the record screen says the number.
                                Text("Record")
                                    .font(.ui(.caption))
                                    .foregroundStyle(Palette.muted)
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(Palette.muted)
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Rectangle().fill(Palette.hairline).frame(height: 1)
                    }
                }
            }
        }
        .task(id: symbol) {
            rows = (try? await APIClient.shared.plotted(symbol: symbol)) ?? []
        }
    }
}
