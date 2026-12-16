import Foundation

/// A piece of the read: words, or a number set in Geist Mono (green or red when it is a
/// signed change). The sentence is a list of these so the view can style numbers and the
/// tests can prove every number came from a fact.
enum ReadToken: Equatable {
    enum Tone: Equatable { case up, down, plain }
    case text(String)
    case number(String, Tone)

    var string: String {
        switch self {
        case .text(let s), .number(let s, _): return s
        }
    }
}

/// One line of the "more" list: a fact in a few words, and what it points at.
struct ReadLine: Equatable, Identifiable {
    let id: String
    let tokens: [ReadToken]
    let highlight: ReadHighlight?
    var text: String { tokens.map(\.string).joined() }
}

/// The finished read: one sentence, the facts it used, and the other facts as lines.
struct ChartRead: Equatable {
    let sentence: [ReadToken]
    let used: [String]
    let more: [ReadLine]
    var text: String { sentence.map(\.string).joined() }

    static let disclaimer = "Computed from the candles on screen. Not advice."
    static let waiting = "Reading the candles."
}

/// Picks the facts that matter most and words them. Pure.
///
/// Ranking (tested): the anchor is the day change (it agrees with the price block), or the
/// window change when there is no quote. Then the facts by salience, highest first, where an
/// unusual thing (a high or low reached, a gap, a candle three times the usual, twice the usual
/// volume, a quiet stretch, a long run) always outranks the plain change over the window. At
/// most two clauses after the anchor, at most one from the range family (change, high, low),
/// and the second clause only while the sentence stays within `maxLength`.
enum ReadWriter {
    static let maxLength = 140
    /// A second clause must be at least this unusual to join the first.
    static let secondClauseSalience = 0.4

    static func read(_ input: ReadInput) -> ChartRead {
        write(ReadFacts.compute(input), now: input.now)
    }

    static func write(_ f: ReadFacts, now: Date = Date()) -> ChartRead {
        let closed = f.session == .closed
        let subject = f.symbol.uppercased()
        var used: [String] = []

        // The anchor.
        var anchor: [ReadToken]
        if let day = f.fact("day"), case .dayChange(let pct) = day.kind {
            anchor = [.text(subject + " ")] + changePhrase(pct: pct, decimals: 2, closed: closed)
            switch f.session {
            case .always: anchor.append(.text(" over 24 hours"))
            case .open: anchor.append(.text(" today"))
            case .closed: anchor.append(.text(" in its last session"))
            case .unknown: break
            }
            used.append("day")
        } else if let w = f.fact("window"), case .windowChange(let pct) = w.kind, let span = spanWords(f.windowSeconds) {
            anchor = [.text(subject + " ")] + changePhrase(pct: pct, decimals: nil, closed: closed) + [.text(" over \(span)")]
            used.append("window")
        } else {
            return ChartRead(sentence: [.text(waitingText(f))], used: [], more: moreLines(f, used: [], now: now))
        }

        // The clauses, most unusual first.
        let candidates = f.facts
            .filter { !used.contains($0.id) && clause($0, f, now: now, afterIs: true) != nil }
            .filter { !(used.contains("day") && $0.id == "window" && sameAsDay(f)) }
            .sorted { $0.salience > $1.salience }
        var picked: [ReadFact] = []
        // The biggest-candle clause carries an aside ("the most in..."), so it always goes last.
        func ordered(_ xs: [ReadFact]) -> [ReadFact] { xs.filter { $0.id != "biggest" } + xs.filter { $0.id == "biggest" } }
        for c in candidates where picked.count < 2 {
            if c.isRangeFamily && picked.contains(where: \.isRangeFamily) { continue }
            if picked.count == 1 && c.salience < secondClauseSalience { continue }
            let trial = assemble(anchor, ordered(picked + [c]), f, now: now)
            if length(trial) <= maxLength { picked.append(c) }
        }
        picked = ordered(picked)
        let sentence = assemble(anchor, picked, f, now: now)
        used += picked.map(\.id)
        return ChartRead(sentence: sentence, used: used, more: moreLines(f, used: used, now: now))
    }

    // MARK: Sentence

    private static func assemble(_ anchor: [ReadToken], _ picked: [ReadFact], _ f: ReadFacts, now: Date) -> [ReadToken] {
        var out = anchor
        let anchorIsIs = f.session != .closed
        var parts: [[ReadToken]] = []
        for (i, fact) in picked.enumerated() {
            let spanSaid = picked.prefix(i).contains { $0.isRangeFamily }
            if let c = clause(fact, f, now: now, afterIs: i == 0 && anchorIsIs, spanSaid: spanSaid) { parts.append(c) }
        }
        switch parts.count {
        case 1: out += [.text(" and ")] + parts[0]
        case 2: out += [.text(", ")] + parts[0] + [.text(", and ")] + parts[1]
        default: break
        }
        out.append(.text("."))
        if f.session == .closed { out.append(.text(" The market is closed now.")) }
        return merge(out)
    }

    /// The predicate for a fact, sharing the anchor's subject. nil = this fact is not said in a sentence.
    static func clause(_ fact: ReadFact, _ f: ReadFacts, now: Date, afterIs: Bool, spanSaid: Bool = false) -> [ReadToken]? {
        let closed = f.session == .closed
        switch fact.kind {
        case .windowChange(let pct):
            guard let span = spanWords(f.windowSeconds), Self.pct(pct) != "0.0%" else { return nil }
            let lead: [ReadToken] = afterIs ? [] : [.text(closed ? "was " : "is ")]
            let body = changePhrase(pct: pct, decimals: nil, closed: false, bare: true)
            return lead + body + [.text(" over \(span)")]
        case .atExtreme(let high, _):
            guard let span = spanWords(f.windowSeconds) else { return nil }
            let verb = closed ? "ended" : "is"
            return [.text("\(verb) at its \(high ? "highest" : "lowest") in \(span)")]
        case .nearExtreme(let high, let distance, _):
            guard let span = spanWords(f.windowSeconds) else { return nil }
            let verb = closed ? "ended" : "sits"
            return [.text("\(verb) "), .number(pct(distance), .plain),
                    .text(" \(high ? "under its high" : "above its low") for \(span)")]
        case .biggestCandle(let p, _, _, let date):
            guard let span = spanWords(f.windowSeconds) else { return nil }
            let when = whenWords(date, f.timeframe, now: now)
            return [.text(p >= 0 ? "rose " : "fell "), .number(pct(abs(p)), p >= 0 ? .up : .down),
                    .text(" in \(candleDuration(f.timeframe)) \(when.prefix)"), .text(when.value),
                    .text(spanSaid ? ", its biggest move in that time" : ", its biggest move in \(span)")]
        case .volume(let ratio, _):
            guard let words = timesWords(ratio) else { return nil }
            return [.text("is trading on \(words) its usual volume")]
        case .run(let count, let up):
            let unit = runUnit(f.timeframe, count: count)
            return [.text("\(closed ? "closed" : "has closed") \(up ? "higher" : "lower") "), .number("\(count)", .plain),
                    .text(" \(unit) in a row")]
        case .quiet(let ratio, _):
            guard let span = spanWords(f.quietSeconds) else { return nil }
            return [.text("\(closed ? "moved" : "has moved") in a range \(shareWords(ratio)) its usual size over \(span)")]
        case .gap(let p, _):
            return [.text("opened "), .number(pct(abs(p)), p >= 0 ? .up : .down),
                    .text(" \(p >= 0 ? "above" : "below") the previous close")]
        case .dayChange, .extreme, .rangeWidth, .closed:
            return nil
        }
    }

    /// "is up 1.23%" / "closed down 0.40%" / "is unchanged". `bare` drops the verb ("up 4.1%").
    private static func changePhrase(pct: Double, decimals: Int?, closed: Bool, bare: Bool = false) -> [ReadToken] {
        let text = decimals.map { Format.number(abs(pct), decimals: $0) + "%" } ?? Self.pct(abs(pct))
        let zero = Double(text.dropLast().replacingOccurrences(of: ",", with: "")) == 0
        let verb = bare ? "" : (closed ? "closed " : "is ")
        if zero { return [.text(verb + "unchanged")] }
        return [.text(verb + (pct > 0 ? "up " : "down ")), .number(text, pct > 0 ? .up : .down)]
    }

    private static func sameAsDay(_ f: ReadFacts) -> Bool {
        abs(f.windowSeconds / 86_400 - 1) <= ReadRules.sameAsDayTolerance
    }

    private static func waitingText(_ f: ReadFacts) -> String {
        f.lastPrice == nil ? ChartRead.waiting : "\(f.symbol.uppercased()) has too few candles here to say more."
    }

    // MARK: The "more" lines

    static func moreLines(_ f: ReadFacts, used: [String], now: Date) -> [ReadLine] {
        let closed = f.session == .closed
        let span = spanWords(f.windowSeconds)
        var lines: [ReadLine] = []
        for fact in f.facts.sorted(by: { $0.salience > $1.salience }) where !used.contains(fact.id) {
            var tokens: [ReadToken]?
            switch fact.kind {
            case .windowChange(let p):
                if let span { tokens = [.text("Over \(span): ")] + changePhrase(pct: p, decimals: nil, closed: false, bare: true) + [.text(".")] }
            case .extreme(let high, let price, let distance):
                if let span, !used.contains(high ? "at-high" : "at-low") {
                    tokens = [.text("\(high ? "High" : "Low") of \(span): "), .number(Format.price(price), .plain), .text(", "),
                              .number(pct(distance), .plain), .text(" \(high ? "above" : "below") the price.")]
                }
            case .atExtreme, .nearExtreme:
                tokens = nil // the plain high and low lines carry these
            case .biggestCandle(let p, _, let multiple, let date):
                do {
                    let when = whenWords(date, f.timeframe, now: now)
                    tokens = [.text("Biggest \(candleAdjective(f.timeframe)) move: "), .number(pct(abs(p)), p >= 0 ? .up : .down),
                              .text(" \(p >= 0 ? "up" : "down") \(when.prefix)"), .text(when.value),
                              .text(", about "), .number(Format.number(multiple.rounded(), decimals: 0), .plain), .text(" times the usual candle.")]
                }
            case .volume(let ratio, let recent):
                if let words = timesWords(ratio) {
                    tokens = [.text("Volume over the last "), .number("\(recent)", .plain),
                              .text(" \(runUnit(f.timeframe, count: recent)): \(words) the usual.")]
                }
            case .run(let count, let up):
                tokens = [.number("\(count)", .plain), .text(" \(up ? "higher" : "lower") closes in a row.")]
            case .quiet(let ratio, _):
                if let s = spanWords(f.quietSeconds) {
                    tokens = [.text("Range over \(s): \(shareWords(ratio)) the usual.")]
                }
            case .gap(let p, _):
                tokens = [.text("Opened "), .number(pct(abs(p)), p >= 0 ? .up : .down),
                          .text(" \(p >= 0 ? "above" : "below") the previous close.")]
            case .dayChange(let p):
                tokens = [.text(f.session == .always ? "Over 24 hours: " : (closed ? "Last session: " : "Today: "))]
                    + changePhrase(pct: p, decimals: 2, closed: false, bare: true) + [.text(".")]
            case .rangeWidth(let p):
                if let span { tokens = [.text("From low to high over \(span): "), .number(pct(p), .plain), .text(".")] }
            case .closed:
                tokens = used.isEmpty ? [.text("The market is closed now.")] : nil
            }
            if let tokens { lines.append(ReadLine(id: fact.id, tokens: merge(tokens), highlight: fact.highlight)) }
            if lines.count == 5 { break }
        }
        return lines
    }

    // MARK: Words

    /// A percent as the read states it: one decimal under 10, whole from 10. Unsigned.
    static func pct(_ value: Double) -> String {
        let a = abs(value)
        return Format.number(a, decimals: a >= 10 ? 0 : 1) + "%"
    }

    /// The window as words: "the last week" only when it is about a week. nil when there is nothing to say.
    static func spanWords(_ seconds: TimeInterval) -> String? {
        guard seconds.isFinite, seconds >= 60 else { return nil }
        let minutes = seconds / 60, hours = seconds / 3600, days = seconds / 86_400
        func near(_ x: Double, _ target: Double, _ tol: Double = 0.1) -> Bool { abs(x - target) <= target * tol }
        if near(hours, 1) { return "the last hour" }
        if minutes < 90 { let n = Int(minutes.rounded()); return n == 1 ? "the last minute" : "the last \(n) minutes" }
        if near(hours, 1) { return "the last hour" }
        if near(days, 1) { return "the last day" }
        if hours < 36 { return "the last \(Int(hours.rounded())) hours" }
        if near(days, 7) { return "the last week" }
        if near(days, 14) { return "the last two weeks" }
        if days >= 27, days <= 33 { return "the last month" }
        if days < 45 { return "the last \(Int(days.rounded())) days" }
        if days >= 330, days <= 400 { return "the last year" }
        if days < 330 {
            let months = Int((days / 30.44).rounded())
            return months < 2 ? "the last \(Int(days.rounded())) days" : "the last \(months) months"
        }
        return "the last \(Int((days / 365.25).rounded())) years"
    }

    /// When a candle was: "at " + "14:00" today (intraday), else "on " + "Nov 28".
    static func whenWords(_ date: Date, _ tf: Timeframe, now: Date) -> (prefix: String, value: String) {
        if tf != .d1, Calendar.current.isDate(date, inSameDayAs: now) {
            return ("at ", Format.axisTime(date, timeframe: .m1))
        }
        return ("on ", Format.axisTime(date, timeframe: .d1))
    }

    static func candleDuration(_ tf: Timeframe) -> String {
        switch tf {
        case .m1: return "one minute"
        case .m15: return "15 minutes"
        case .h1: return "one hour"
        case .h4: return "four hours"
        case .d1: return "one day"
        case .w1: return "one week"
        case .mo1: return "one month"
        }
    }

    static func candleAdjective(_ tf: Timeframe) -> String {
        switch tf {
        case .m1: return "one-minute"
        case .m15: return "15-minute"
        case .h1: return "hourly"
        case .h4: return "four-hour"
        case .d1: return "daily"
        case .w1: return "weekly"
        case .mo1: return "monthly"
        }
    }

    static func runUnit(_ tf: Timeframe, count: Int) -> String {
        let one = count == 1
        switch tf {
        case .m1: return one ? "minute" : "minutes"
        case .m15, .h4: return one ? "candle" : "candles"
        case .h1: return one ? "hour" : "hours"
        case .d1: return one ? "day" : "days"
        case .w1: return one ? "week" : "weeks"
        case .mo1: return one ? "month" : "months"
        }
    }

    /// "about twice", "about three times"... nil below 2.
    static func timesWords(_ ratio: Double) -> String? {
        guard ratio.isFinite, ratio >= ReadRules.volumeUnusualRatio else { return nil }
        let words = ["", "", "twice", "three times", "four times", "five times", "six times", "seven times", "eight times", "nine times", "ten times"]
        let n = Int(ratio.rounded())
        if n > 10 { return "more than ten times" }
        return "about " + words[max(2, n)]
    }

    /// A share below one half in words that stay true: "under a quarter of", "under a third of", "under half".
    static func shareWords(_ ratio: Double) -> String {
        if ratio < 0.25 { return "under a quarter of" }
        if ratio < 1.0 / 3 { return "under a third of" }
        return "under half"
    }

    private static func splitDigits(_ token: ReadToken) -> [ReadToken] {
        guard case .text(let s) = token, s.contains(where: \.isNumber) else { return [token] }
        var out: [ReadToken] = []
        var buffer = ""
        var inNumber = false
        for ch in s {
            if ch.isNumber != inNumber, !buffer.isEmpty {
                out.append(inNumber ? .number(buffer, .plain) : .text(buffer))
                buffer = ""
            }
            inNumber = ch.isNumber
            buffer.append(ch)
        }
        if !buffer.isEmpty { out.append(inNumber ? .number(buffer, .plain) : .text(buffer)) }
        return out
    }

    static func length(_ tokens: [ReadToken]) -> Int { tokens.map(\.string).joined().count }

    /// Joins neighbouring text tokens, and sets any digits inside words ("the last 3 days",
    /// "15 minutes") as plain number tokens so every numeral is in Geist Mono.
    static func merge(_ tokens: [ReadToken]) -> [ReadToken] {
        var out: [ReadToken] = []
        for t in tokens.flatMap(splitDigits) {
            if case .text(let s) = t, case .text(let prev)? = out.last {
                out[out.count - 1] = .text(prev + s)
            } else if case .text(let s) = t, s.isEmpty {
                continue
            } else {
                out.append(t)
            }
        }
        return out
    }
}
