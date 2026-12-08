import SwiftUI

// Squad ios-seamless, lane talk. An answer's words, made safe to show and light to read.
//
// The words come from a model and from strangers' data. They are shown as TEXT. This file
// parses a little Markdown itself (bold, code, headings, bullets) and never hands the
// words to a Markdown or HTML renderer: nothing here can make a link, load an image or
// run anything. A Markdown link is shown as its label (with the other site's name beside
// it when it leads off pantessa.com); an image is dropped.

enum TalkText {
    /// The longest answer the phone shows. Longer is cut at a word, and the screen says so.
    static let max = 4000

    /// Characters that hide or reorder text (bidirectional overrides, zero-width marks) and
    /// control characters. Line breaks and tabs stay; the emoji joiner stays.
    static func visible(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x0A, 0x09: return true
        case 0x00...0x1F, 0x7F...0x9F: return false
        case 0x200B, 0x200E, 0x200F, 0x202A...0x202E, 0x2060...0x2069, 0xFEFF, 0xFFF9...0xFFFB: return false
        case 0xE0000...0xE007F: return false
        default: return true
        }
    }

    static func strip(_ raw: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").unicodeScalars
        where visible(scalar) {
            scalars.append(scalar)
        }
        return String(scalars)
    }

    /// One line of someone else's text for a label or a button: no line breaks, cut to `max`.
    static func line(_ raw: String, max: Int) -> String {
        let flat = strip(raw).split(whereSeparator: { $0.isNewline || $0 == "\t" }).joined(separator: " ")
        let trimmed = flat.trimmingCharacters(in: .whitespaces)
        return trimmed.count > max ? String(trimmed.prefix(max - 1)).trimmingCharacters(in: .whitespaces) + "…" : trimmed
    }

    /// An answer's words: stripped, the site's engine notes dropped, blank runs closed up,
    /// cut to `max` at a word.
    static func clean(_ raw: String, max: Int = TalkText.max) -> (text: String, wasCut: Bool) {
        var text = strip(raw)
        // The site appends its own engine notes after the answer ("ℹ️ Not called this
        // turn: …", "⚙️ Diagnostics: …", "💸 …"). They are about the site's engine picker,
        // not the question. The route drops the same tail from history (`sanitizeHistory`).
        // Found by scalar, not by character: each mark may or may not carry the emoji selector.
        let marks: Set<UInt32> = [0x2139, 0x2699, 0x1F4B8]
        let scalars = Array(text.unicodeScalars)
        if scalars.count > 2,
           let at = (2..<scalars.count).first(where: { marks.contains(scalars[$0].value) && scalars[$0 - 1] == "\n" && scalars[$0 - 2] == "\n" }) {
            var kept = String.UnicodeScalarView()
            kept.append(contentsOf: scalars[..<(at - 2)])
            text = String(kept)
        }
        while text.contains("\n\n\n") { text = text.replacingOccurrences(of: "\n\n\n", with: "\n\n") }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count > max else { return (text, false) }
        var cut = String(text.prefix(max))
        if let space = cut.lastIndex(where: { $0.isWhitespace }), cut.distance(from: space, to: cut.endIndex) < 80 {
            cut = String(cut[..<space])
        }
        return (cut.trimmingCharacters(in: .whitespacesAndNewlines) + "…", true)
    }

    // MARK: Light formatting

    enum Block: Equatable {
        case paragraph(String)
        case heading(String)
        case bullet(String)
        /// A numbered item: the number as written, then the words.
        case numbered(String, String)
        /// A table row or a code line: fixed width, as written.
        case fixed(String)
    }

    /// The words as blocks. Pure text in, pure text out.
    static func blocks(_ text: String) -> [Block] {
        var blocks: [Block] = []
        var paragraph: [String] = []
        var fenced = false
        func flush() {
            // A line that was only an image leaves nothing to show.
            let lines = paragraph.filter { line in runs(line).contains { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty } }
            if !lines.isEmpty { blocks.append(.paragraph(lines.joined(separator: "\n"))) }
            paragraph = []
        }
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") { flush(); fenced.toggle(); continue }
            if fenced { blocks.append(.fixed(String(raw))); continue }
            if line.isEmpty { flush(); continue }
            if line.hasPrefix("|") {
                flush()
                // The rule under a table's header says nothing.
                if line.allSatisfy({ "|-: ".contains($0) }) { continue }
                let cells = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                blocks.append(.fixed(cells.joined(separator: "   ")))
                continue
            }
            if let heading = line.range(of: "^#{1,6}\\s+", options: .regularExpression) {
                flush(); blocks.append(.heading(String(line[heading.upperBound...]))); continue
            }
            if let bullet = line.range(of: "^[-*•]\\s+", options: .regularExpression) {
                flush(); blocks.append(.bullet(String(line[bullet.upperBound...]))); continue
            }
            if let number = line.range(of: "^\\d{1,3}[.)]\\s+", options: .regularExpression) {
                flush()
                blocks.append(.numbered(line[number].trimmingCharacters(in: .whitespaces), String(line[number.upperBound...])))
                continue
            }
            if line.allSatisfy({ $0 == "-" || $0 == "*" || $0 == "_" }) && line.count >= 3 { flush(); continue }
            paragraph.append(line)
        }
        flush()
        return blocks
    }

    struct Run: Equatable {
        enum Style: Equatable { case plain, strong, code }
        var text: String
        var style: Style
    }

    /// `**strong**`, `` `code` ``, `[label](address)` and `![image](address)`, read by hand.
    /// A link keeps its label and loses its address; an image is dropped whole.
    static func runs(_ line: String) -> [Run] {
        var runs: [Run] = []
        var plain = ""
        func push(_ text: String, _ style: Run.Style) {
            guard !text.isEmpty else { return }
            if let last = runs.last, last.style == style { runs[runs.count - 1].text += text } else { runs.append(Run(text: text, style: style)) }
        }
        func flush() { push(plain, .plain); plain = "" }

        let characters = Array(line)
        var index = 0
        func find(_ needle: [Character], from start: Int) -> Int? {
            guard !needle.isEmpty, start <= characters.count - needle.count else { return nil }
            var at = start
            while at <= characters.count - needle.count {
                if Array(characters[at..<(at + needle.count)]) == needle { return at }
                at += 1
            }
            return nil
        }
        while index < characters.count {
            let character = characters[index]
            if character == "*", index + 1 < characters.count, characters[index + 1] == "*",
               let close = find(["*", "*"], from: index + 2), close > index + 2 {
                flush(); push(String(characters[(index + 2)..<close]), .strong); index = close + 2; continue
            }
            if character == "`", let close = find(["`"], from: index + 1), close > index + 1 {
                flush(); push(String(characters[(index + 1)..<close]), .code); index = close + 1; continue
            }
            let image = character == "!" && index + 1 < characters.count && characters[index + 1] == "["
            if character == "[" || image {
                let open = image ? index + 1 : index
                if let close = find(["]", "("], from: open + 1), let end = find([")"], from: close + 2),
                   !characters[(open + 1)..<close].contains("[") {
                    if !image {
                        let label = String(characters[(open + 1)..<close])
                        plain += label
                        // A label can claim to be anywhere. When the address behind it is
                        // another site, that site's name is shown beside it, as text.
                        if let host = host(String(characters[(close + 2)..<end])), !label.lowercased().contains(host) {
                            plain += " (\(host))"
                        }
                    }
                    index = end + 1
                    continue
                }
            }
            plain.append(character)
            index += 1
        }
        flush()
        return runs
    }

    /// The host of a link's address when it is not Pantessa's own, in lower case.
    static func host(_ address: String) -> String? {
        let trimmed = address.split(separator: " ").first.map(String.init) ?? ""
        guard let host = URLComponents(string: trimmed)?.host?.lowercased(), !host.isEmpty else { return nil }
        if host == "pantessa.com" || host.hasSuffix(".pantessa.com") { return nil }
        return host
    }

    /// The runs as styled text. Built by hand: no attribute here is a link.
    static func styled(_ line: String, weight: Font.Weight = .regular) -> AttributedString {
        var out = AttributedString()
        for run in runs(line) {
            var piece = AttributedString(run.text)
            switch run.style {
            case .plain: piece.font = .ui(.body, weight: weight)
            case .strong: piece.font = .ui(.body, weight: .semibold)
            case .code: piece.font = .mono(.callout)
            }
            out.append(piece)
        }
        return out
    }

    /// The words with the marks taken out, for VoiceOver and for history.
    static func spoken(_ text: String) -> String {
        blocks(text).map { block -> String in
            switch block {
            case .paragraph(let line), .heading(let line), .bullet(let line), .fixed(let line):
                return runs(line).map(\.text).joined()
            case .numbered(let number, let line):
                return number + " " + runs(line).map(\.text).joined()
            }
        }.joined(separator: "\n")
    }
}
