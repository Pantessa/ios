import SwiftUI

// Squad ios-seamless, foundation. A question answered in the app: the site's chat, native.
// Lane `talk` owns `Pantessa/Talk/**` and builds this; lane `ask` PRESENTS it for a
// sentence the phone used to hand to pantessa.com, and must not edit it. The initialiser
// below is the contract: change it only through `requests.md`.
//
// Nothing here signs. An answer that carries something to sign is offered to pantessa.com.

struct TalkScreen: View {
    /// The first question, already submitted by the person.
    let question: String
    /// The apps that are on: sent with every turn, shown as marks.
    let apps: [WalletApp]
    /// Where the question was asked from, if anywhere.
    var context: AskContext?

    var body: some View {
        Text(question)
            .font(.ui(.body))
            .foregroundStyle(Palette.text)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.background)
            .accessibilityIdentifier("talk-screen")
    }
}
