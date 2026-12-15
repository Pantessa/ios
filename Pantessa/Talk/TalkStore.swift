import Foundation
import Observation

// Squad ios-seamless, lane talk. One conversation: the person's questions and the site's
// answers, for as long as the screen is open. Nothing is written to disk: closing the
// screen ends the conversation.

struct TalkTurn: Identifiable, Equatable, Sendable {
    enum State: Equatable, Sendable {
        case waiting
        case answered(TalkAnswer)
        case failed(TalkFailure)
    }

    let id: UUID
    /// The words as the person wrote them (or the choice they pressed).
    let asked: String
    /// The words as sent: `asked`, with the market named when the question was asked
    /// from a chart or a holding and did not name it.
    let sent: String
    /// "About ETH", when `sent` says more than `asked`.
    let note: String?
    /// The person typed these words. False for a choice pressed under an answer, whose
    /// words the site wrote: those are never handed on to pantessa.com (security M1).
    var typed = true
    var state: State = .waiting

    var answer: TalkAnswer? {
        if case .answered(let answer) = state { return answer }
        return nil
    }
}

/// How a question is worded for the site. Pure.
enum TalkWords {
    /// The words, trimmed and flattened to one paragraph. Nil when there is nothing to ask.
    static func clean(_ raw: String) -> String? {
        let text = TalkText.strip(raw)
            .split(whereSeparator: \.isNewline).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        return String(text.prefix(TalkBody.messageMax))
    }

    /// A question asked from a market's chart or a holding often leaves the market out
    /// ("why is it down today?"). The site has no idea which screen was open, so the
    /// market is named at the end, and the screen says so under the question.
    static func worded(_ asked: String, context: AskContext?) -> (sent: String, note: String?) {
        let symbol: String
        switch context {
        case .market(let market, _): symbol = market
        case .holding(let holding, _): symbol = holding
        case nil: return (asked, nil)
        }
        let clean = symbol.uppercased()
        guard clean.range(of: "^[A-Z0-9][A-Z0-9.]{0,11}$", options: .regularExpression) != nil else { return (asked, nil) }
        let words = asked.uppercased().split(whereSeparator: { !($0.isLetter || $0.isNumber || $0 == ".") }).map(String.init)
        if words.contains(clean) { return (asked, nil) }
        return ("\(asked) (about \(clean))", "About \(clean)")
    }
}

@MainActor @Observable
final class TalkStore {
    private(set) var turns: [TalkTurn] = []
    /// Why the last words were not sent, if they were refused. Shown above the field.
    private(set) var notice: String?
    /// The apps that are on for this conversation: the ones it opened with, then any the
    /// site switched on along the way. Not saved: the person's own picks are theirs.
    private(set) var apps: [WalletApp]
    /// The plans signed in this conversation, by the turn whose answer offered them.
    private(set) var receipts: [TalkTurn.ID: PlanReceipt] = [:]

    @ObservationIgnored private let client: TalkClient
    @ObservationIgnored private var context: AskContext?
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private var workingContext: Data?
    /// The wallet's public address at the moment of a turn. The screen provides it.
    @ObservationIgnored var address: () -> String? = { nil }

    init(client: TalkClient, apps: [WalletApp], context: AskContext? = nil) {
        self.client = client
        self.apps = apps
        self.context = context
    }

    var isWaiting: Bool { turns.last?.state == .waiting }
    /// Some answer in this conversation became a plan card.
    var hasPlan: Bool { turns.contains { $0.answer?.wish != nil } }
    var canAsk: Bool { !isWaiting }

    /// The first question, once.
    func begin(_ question: String) {
        guard turns.isEmpty else { return }
        ask(question)
    }

    /// Ask `text` as the next turn. False when there was nothing to ask, an answer is
    /// still on its way, or the words must not leave the phone (`notice` says why).
    /// `typed` is false for a choice pressed under an answer.
    @discardableResult
    func ask(_ text: String, typed: Bool = true) -> Bool {
        guard canAsk, let asked = TalkWords.clean(text) else { return false }
        // The first question, a follow-up and a pressed choice all pass here. Words that
        // must not leave the phone (security M2) are refused by the app's ONE check, the
        // prompt's own (`AskSecret`, security L7): a recovery phrase or a private key,
        // wherever it sits in the text. The same words are refused in both fields.
        if let refusal = AskSecret.sentence(for: asked) {
            notice = refusal
            return false
        }
        notice = nil
        // The place the question was asked from is said once, on the first turn.
        let worded = TalkWords.worded(asked, context: turns.isEmpty ? context : nil)
        turns.append(TalkTurn(id: UUID(), asked: asked, sent: worded.sent, note: worded.note, typed: typed))
        run()
        return true
    }

    /// The person is typing again: the notice has been read.
    func clearNotice() { notice = nil }

    /// The words "Continue on pantessa.com" carries for a turn: the last question the
    /// person TYPED, at or before that turn. A choice's words were written by the site and
    /// are never handed on (security M1). Nil when nothing was typed.
    func handOff(for id: TalkTurn.ID) -> String? {
        guard let at = turns.firstIndex(where: { $0.id == id }) else { return nil }
        return turns[...at].last(where: \.typed)?.sent
    }

    /// The last sentence the person TYPED, at or before that turn, exactly as they wrote
    /// it. A plan read out of the turn's answer may carry these words, and only when the
    /// phone's own reader reads them as that same plan (`PlanWire`, security M3). A
    /// choice's words were written by the site and are never used. Nil: nothing was typed.
    func typedWords(for id: TalkTurn.ID) -> String? {
        guard let at = turns.firstIndex(where: { $0.id == id }) else { return nil }
        return turns[...at].last(where: \.typed)?.asked
    }

    /// A plan in the conversation was signed and landed. The card keeps the receipt; the
    /// conversation only remembers that it happened, and goes on.
    func planDone(_ id: TalkTurn.ID, _ receipt: PlanReceipt) {
        guard turns.contains(where: { $0.id == id }) else { return }
        receipts[id] = receipt
    }

    /// Ask the last question again after a failure.
    func retry() {
        guard let last = turns.indices.last, case .failed = turns[last].state else { return }
        turns[last].state = .waiting
        run()
    }

    /// The screen went away: stop waiting for an answer nobody will read.
    func stop() {
        running?.cancel()
        running = nil
    }

    /// The screen is back with a question still open: ask it again.
    func resume() {
        guard isWaiting, running == nil else { return }
        run()
    }

    /// The lines before turn `index`, as the route reads them: only turns that were answered.
    func history(before index: Int) -> [TalkLine] {
        var lines: [TalkLine] = []
        for turn in turns.prefix(index) {
            guard let answer = turn.answer else { continue }
            lines.append(TalkLine(role: .user, content: turn.sent))
            let said = TalkText.spoken(answer.text)
            if !said.isEmpty { lines.append(TalkLine(role: .assistant, content: said)) }
        }
        return TalkBody.history(lines)
    }

    func request(for index: Int) -> TalkAsk {
        TalkAsk(
            message: turns[index].sent,
            history: history(before: index),
            slugs: apps.flatMap(\.slugs),
            turnId: UUID().uuidString,
            walletAddress: TalkBody.address(address()),
            workingContext: workingContext
        )
    }

    private func run() {
        guard let index = turns.indices.last else { return }
        let id = turns[index].id
        let ask = request(for: index)
        let typed = typedWords(for: id)
        // A pressed choice's sentence is the site's: it is checked against what the answer
        // would do, and never becomes a plan's words.
        let pressed = turns[index].typed ? nil : turns[index].asked
        running?.cancel()
        running = Task { [client] in
            let state: TalkTurn.State
            do {
                state = .answered(try await client.ask(ask, typed: typed, pressed: pressed))
            } catch is CancellationError {
                return
            } catch let failure as TalkFailure {
                state = .failed(failure)
            } catch {
                state = .failed(.offline)
            }
            guard !Task.isCancelled, let at = turns.firstIndex(where: { $0.id == id }), turns[at].state == .waiting else { return }
            // The site refused the whole set of apps and never read the question. Ask once
            // more with no apps, so the person gets an answer and not a note about a
            // directory. The site answers that refusal before it meters or reads anything.
            if case .answered(let answer) = state, answer.appsRefused, !apps.isEmpty {
                apps = []
                running = nil
                run()
                return
            }
            running = nil
            turns[at].state = state
            if case .answered(let answer) = state { took(answer) }
        }
    }

    private func took(_ answer: TalkAnswer) {
        workingContext = answer.workingContext
        // The site switched an app on for this ask: it stays on for the rest of the
        // conversation, as it does in the site's own chat.
        for slug in answer.added {
            guard let app = AppCatalog.app(slug: slug), !apps.contains(app) else { continue }
            apps.append(app)
        }
    }

    /// The apps an answer switched on that the phone knows by name.
    nonisolated static func addedApps(_ answer: TalkAnswer) -> [WalletApp] {
        var apps: [WalletApp] = []
        for slug in answer.added {
            guard let app = AppCatalog.app(slug: slug), !apps.contains(app) else { continue }
            apps.append(app)
        }
        return apps
    }
}
