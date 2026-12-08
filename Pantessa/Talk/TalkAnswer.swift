import Foundation

// Squad ios-seamless, lane talk. What the phone keeps of one answer from `POST /api/chat`.
//
// An answer is written by a model and may carry strangers' data. The phone keeps: the
// words (cleaned and cut, shown as text), a question with choices, one market to chart,
// the apps the site switched on, and the plain FACT that the answer came with something
// only pantessa.com can finish. It does not keep the thing itself: a transaction, an
// order, a vote or a payment plan in the JSON is never decoded, stored, shown or acted on.

/// A choice under an answer. Pressing it sends `resume` as the person's next question, so
/// the button shows `resume` too whenever it says more than the label (security M1).
struct TalkOption: Equatable, Sendable, Identifiable {
    let label: String
    let resume: String
    var id: String { label + "\u{1F}" + resume }

    /// The sentence to show under the label: nil when the label already is the sentence.
    var sentence: String? {
        label.caseInsensitiveCompare(resume) == .orderedSame ? nil : resume
    }
}

struct TalkClarify: Equatable, Sendable {
    let question: String
    let options: [TalkOption]
}

/// The answer came with something the phone does not do. One of these, never the payload.
enum TalkSiteStep: String, Equatable, Sendable {
    case transaction, order, vote, plan, payment, card, wallet, signIn

    var title: String {
        switch self {
        case .transaction: return "A transaction is ready to sign"
        case .order: return "An order is ready to sign"
        case .vote: return "A vote is ready to sign"
        case .plan: return "A plan is ready, one step at a time"
        case .payment: return "This answer uses a paid service"
        case .card: return "This starts with a card payment"
        case .wallet: return "This needs a wallet"
        case .signIn: return "This needs you signed in"
        }
    }

    var detail: String {
        switch self {
        case .transaction, .order, .vote, .plan:
            return "This iPhone does not sign it. pantessa.com opens with your words typed in, and you sign there in your own wallet."
        case .payment, .card:
            return "This iPhone does not pay for it. pantessa.com opens with your words typed in, and you decide there."
        case .wallet, .signIn:
            return "pantessa.com opens with your words typed in. You connect there, in your own wallet."
        }
    }
}

/// The site would not answer this turn, and said why.
enum TalkLimit: String, Equatable, Sendable {
    /// `rateGate`: too many unsigned turns in an hour, for this connection or this wallet.
    case rate
    /// `planGate`: the free answers are used up for now.
    case answers

    var title: String {
        switch self {
        case .rate: return "That is a lot of questions in one hour"
        case .answers: return "The free answers are used up for now"
        }
    }

    var detail: String {
        switch self {
        case .rate: return "Questions open again within the hour. Signing in on pantessa.com lifts the limit."
        case .answers: return "They come back. pantessa.com shows the ways to keep asking."
        }
    }
}

struct TalkAnswer: Equatable, Sendable {
    /// The words, cleaned and cut. May be empty.
    var text = ""
    /// The words were longer than the phone shows.
    var wasCut = false
    var clarify: TalkClarify?
    /// A market to chart: a symbol the phone's own chart can try to open.
    var chart: String?
    /// The directory slugs of the apps the site switched on for this ask.
    var added: [String] = []
    var site: TalkSiteStep?
    var limit: TalkLimit?
    /// The site's own state for the next turn, kept as it came and echoed back.
    var workingContext: Data?
    /// The site did not answer because none of the apps sent is in its directory
    /// (`resolveActiveServers`: every row dropped). The question itself was not read.
    var appsRefused = false

    /// Read the route's JSON. Nil when it is not a JSON object at all.
    static func read(_ data: Data) -> TalkAnswer? {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        var answer = TalkAnswer()

        answer.limit = limit(object)
        // A refused turn's words are written for the site ("Sign in (one free signature)",
        // links to its pricing page). The phone says the same thing in its own words.
        if answer.limit == nil {
            let raw = (object["reply"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (object["error"] as? String) ?? ""
            let cleaned = TalkText.clean(raw)
            answer.text = cleaned.text
            answer.wasCut = cleaned.wasCut
        }

        answer.appsRefused = (object["notes"] as? [Any])?.contains { ($0 as? String)?.hasPrefix("Dropped off-directory servers") == true } ?? false
        answer.site = siteStep(object)
        answer.clarify = clarify(object["clarify"], site: &answer.site)
        answer.chart = chart(object["chart"])
        answer.added = added(object["addedMcps"])
        if let context = object["workingContext"] as? [String: Any],
           let raw = try? JSONSerialization.data(withJSONObject: context, options: [.sortedKeys]),
           raw.count <= TalkBody.contextMax {
            answer.workingContext = raw
        }
        return answer
    }

    /// True when there is nothing at all to show.
    var isEmpty: Bool {
        text.isEmpty && clarify == nil && chart == nil && site == nil && limit == nil
    }

    // MARK: The fields

    private static func present(_ value: Any?) -> Bool {
        switch value {
        case nil, is NSNull: return false
        case let flag as Bool: return flag
        case let text as String: return !text.isEmpty
        default: return true
        }
    }

    /// Anything the site built or asked for that the phone does not do. Ordered: the most
    /// specific thing wins. Only the KIND is kept.
    static func siteStep(_ object: [String: Any]) -> TalkSiteStep? {
        if object["phase"] as? String == "awaiting-signatures" || present(object["plan"]) || present(object["ticket"]) { return .payment }
        if present(object["voteRequest"]) || present(object["voteProposal"]) { return .vote }
        if present(object["orderRequest"]) { return .order }
        if present(object["txRequest"]) || present(object["txChain"]) { return .transaction }
        if present(object["jobId"]) || present(object["jobToken"]) || present(object["guardianPolicyId"])
            || present(object["dcaArm"]) || present(object["spotGuardArm"]) { return .plan }
        if present(object["card"]) { return .card }
        if present(object["signInGate"]) { return .signIn }
        if present(object["connectWallet"]) || present(object["connectAsk"]) { return .wallet }
        return nil
    }

    static func limit(_ object: [String: Any]) -> TalkLimit? {
        if present(object["rateGate"]) { return .rate }
        if present(object["planGate"]) { return .answers }
        return nil
    }

    static let optionsMax = 4
    static let labelMax = 80

    /// The site's `clarifyOf`, on the phone. A choice that opens a card payment first
    /// (`fund`) is not offered here: the answer is marked for pantessa.com instead.
    ///
    /// Security M1: the site's model writes both the label and the sentence a choice sends,
    /// and a stranger's text can shape both. A choice is kept only when the sentence passes
    /// the app's one rule for a sentence somebody else wrote (`AppAskRule.carried`: no send
    /// to someone, no address, no name with a dot, no link, no recurring buy).
    static func clarify(_ raw: Any?, site: inout TalkSiteStep?) -> TalkClarify? {
        guard let object = raw as? [String: Any], let rows = object["options"] as? [Any] else { return nil }
        let question = TalkText.line((object["question"] as? String) ?? "", max: 300)
        var options: [TalkOption] = []
        for case let row as [String: Any] in rows {
            if present(row["fund"]) {
                if site == nil { site = .card }
                continue
            }
            let label = TalkText.line((row["label"] as? String) ?? "", max: labelMax)
            guard !label.isEmpty, !options.contains(where: { $0.label == label }),
                  let resume = AppAskRule.carried(TalkText.strip((row["resume"] as? String) ?? ""))
            else { continue }
            options.append(TalkOption(label: label, resume: resume))
            if options.count >= optionsMax { break }
        }
        return options.isEmpty ? nil : TalkClarify(question: question, options: options)
    }

    /// `chart: { symbol }`: a ticker and nothing else. The site's `url` is not read.
    static func chart(_ raw: Any?) -> String? {
        guard let symbol = ((raw as? [String: Any])?["symbol"] as? String)?.uppercased(),
              symbol.range(of: "^[A-Z0-9][A-Z0-9.]{0,11}$", options: .regularExpression) != nil
        else { return nil }
        return symbol
    }

    /// `addedMcps: [{ id, slug, name }]`: the slugs. The names are not read; the phone
    /// shows its own name and mark for an app it knows, and nothing for one it does not.
    static func added(_ raw: Any?) -> [String] {
        guard let rows = raw as? [Any] else { return [] }
        var slugs: [String] = []
        for case let row as [String: Any] in rows.prefix(12) {
            guard let slug = row["slug"] as? String,
                  slug.range(of: "^[a-z0-9][a-z0-9-]{0,63}$", options: .regularExpression) != nil,
                  !slugs.contains(slug)
            else { continue }
            slugs.append(slug)
        }
        return slugs
    }
}
