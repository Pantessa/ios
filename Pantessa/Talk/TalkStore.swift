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

/// Words that must not leave the phone (security M2). Until the prompt's own check
/// (`AskSecret`, lane ask) is on the same branch, this is the narrow form of it: a private
/// key, or a text that is nothing but a recovery phrase.
enum TalkGuard {
    static let phraseSentence = "That looks like a recovery phrase. Pantessa never needs one. Nothing was sent."
    static let keySentence = "That looks like a private key. Nothing was sent."
    /// How many words a recovery phrase has.
    static let phraseLengths: Set<Int> = [12, 15, 18, 21, 24]

    /// What to say instead of sending these words, or nil when they are fine to send.
    static func refusal(for text: String) -> String? {
        let folded = text.precomposedStringWithCompatibilityMapping.lowercased()
        // 64 hex characters: alone they are a key; beside other words they are what they
        // usually are, a transaction, unless a word there names a key.
        if folded.range(of: "(^|[^0-9a-f])(0x)?[0-9a-f]{64}([^0-9a-f]|$)", options: .regularExpression) != nil {
            let pieces = folded.split(whereSeparator: { !($0.isLetter || $0.isNumber) })
            let named = folded.range(of: "\\b(key|keys|private|privkey|secret|seed|mnemonic)\\b", options: .regularExpression) != nil
            if pieces.count == 1 || named { return keySentence }
        }
        // Nothing but 12, 15, 18, 21 or 24 short lowercase words, with or without numbers
        // and marks between them.
        let pieces = folded.split(whereSeparator: { !$0.isLetter })
        let words = pieces.filter { (3...8).contains($0.count) && $0.allSatisfy(\.isASCII) }
        if words.count == pieces.count, phraseLengths.contains(words.count), !folded.contains("?") {
            return phraseSentence
        }
        return nil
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
        // The first question, a follow-up and a pressed choice all pass here.
        if let refusal = TalkGuard.refusal(for: asked) {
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
        running?.cancel()
        running = Task { [client] in
            let state: TalkTurn.State
            do {
                state = .answered(try await client.ask(ask))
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
