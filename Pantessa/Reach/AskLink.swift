#if DEBUG
import Foundation

// Squad ios-act, lane reach (2026-12-01): the prompt, from outside the app.
//
// `pantessa://ask?q=<sentence>` opens the Ask prompt with the words typed in.
// `pantessa://ask` opens it empty.
//
// Anyone can make such a link, so the rule is the pair link's rule: A LINK NEVER ACTS BY
// ITSELF. This file only turns a link into words to TYPE. Nothing here reads the sentence,
// runs it, or knows what a trade is. The person reads the field and presses Go, and from
// there every check the prompt, the trade sheet and the send sheet had is still in the way.
//
// The whole file is inside `#if DEBUG`: a Release build has no parser, so the link falls
// through to the account's `open(_:)`, which ignores what it does not know.

/// The words an ask link carries, cleaned to plain text. Pure: no state, no network.
struct AskLink: Equatable {
    /// What to type into the prompt. Empty for a blank prompt.
    let text: String

    static let scheme = "pantessa"
    static let host = "ask"
    /// The one parameter the link has.
    static let parameter = "q"
    /// A link longer than this is not read at all, so a huge one costs nothing.
    static let maxLinkBytes = 4096

    /// Nil for anything that is not exactly an ask link. Nothing is half accepted:
    /// - the scheme is `pantessa` and the host is `ask`, in any case;
    /// - no path, no port, no user, no fragment;
    /// - no parameter but `q`, and `q` at most once;
    /// - the sentence, cleaned (`clean(_:)`), is no longer than the prompt reads
    ///   (`AskReader.maxLength`). A longer one is refused whole, never cut: a sentence cut
    ///   short can mean something its writer did not write.
    init?(url: URL) {
        guard url.absoluteString.utf8.count <= Self.maxLinkBytes,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == Self.scheme,
              components.host?.lowercased() == Self.host,
              components.path.isEmpty || components.path == "/",
              components.port == nil, components.user == nil, components.password == nil,
              components.fragment == nil
        else { return nil }
        let items = components.percentEncodedQueryItems ?? []
        guard items.allSatisfy({ $0.name == Self.parameter }), items.count <= 1 else { return nil }
        guard let encoded = items.first?.value else {
            text = ""
            return
        }
        // A `+` in a query is a space, as the site's own `?prompt=` reads it. `%2B` is a plus.
        guard let raw = encoded.replacingOccurrences(of: "+", with: " ").removingPercentEncoding,
              let cleaned = Self.clean(raw)
        else { return nil }
        text = cleaned
    }

    /// From words that did not come as a link (an intent's sentence): the same cleaning and
    /// the same cap. Nil when the sentence is too long.
    init?(text raw: String) {
        guard let cleaned = Self.clean(raw) else { return nil }
        text = cleaned
    }

    /// The blank prompt.
    static let blank = AskLink(text: "")!

    /// Plain text only, or nil when what is left is longer than the prompt reads.
    ///
    /// Kept: letters, marks, numbers, punctuation, symbols and the space, in any language.
    /// Turned into one space: every other kind of white space (tabs, new lines, no-break
    /// and wide spaces, line and paragraph separators), so two words never join.
    /// Dropped: control characters, and the invisible ones that change how a line LOOKS
    /// without changing what it says (zero-width characters, direction overrides, the byte
    /// order mark), private-use and unassigned code points. What the person sees in the
    /// field is then what the prompt reads.
    static func clean(_ raw: String) -> String? {
        var scalars = String.UnicodeScalarView()
        var lastWasSpace = true   // also trims the front
        for scalar in raw.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .spaceSeparator, .lineSeparator, .paragraphSeparator:
                if !lastWasSpace { scalars.append(" ") }
                lastWasSpace = true
            case .control:
                // Tab, new line, return and their kin separate words; the rest vanish.
                if scalar.properties.isWhitespace {
                    if !lastWasSpace { scalars.append(" ") }
                    lastWasSpace = true
                }
            case .format, .surrogate, .privateUse, .unassigned:
                continue
            default:
                scalars.append(scalar)
                lastWasSpace = false
            }
        }
        var text = String(scalars)
        if text.hasSuffix(" ") { text.removeLast() }
        guard text.count <= AskReader.maxLength else { return nil }
        return text
    }

    /// The link for a sentence, for anyone who wants to make one (a share button, a test).
    /// Reading it back gives the same words. Nil when the sentence is too long.
    static func url(text: String = "") -> URL? {
        guard let cleaned = clean(text) else { return nil }
        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        if !cleaned.isEmpty {
            // Encode everything but letters and digits, so `+`, `&`, `=` and `#` in a
            // sentence come back as themselves.
            guard let value = cleaned.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
            components.percentEncodedQueryItems = [URLQueryItem(name: parameter, value: value)]
        }
        return components.url
    }
}

extension AppRouter {
    /// An ask link: the prompt, with the link's words typed in. Never run.
    ///
    /// With the wallet switch off this does nothing at all (and `openAsk` refuses by itself
    /// too). The Ask icon lives on Markets and on Wallet; from any other tab the app goes
    /// to Markets, so the request does not wait unseen and open later out of nowhere.
    func open(_ link: AskLink, walletOn: Bool = Features.wallet) {
        guard walletOn else { return }
        if tab != .markets, tab != .wallet { tab = .markets }
        openAsk(link.text, fromOutside: !link.text.isEmpty)
    }
}
#endif
