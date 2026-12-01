import SwiftUI
import UIKit

// MARK: - Pieces

/// What went wrong, in one sentence, with the way on when there is one.
struct ProblemCard: View {
    @Environment(Account.self) private var account
    let problem: Account.Problem

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: problem.icon)
                .foregroundStyle(Palette.magenta)
            VStack(alignment: .leading, spacing: 10) {
                Text(problem.message)
                    .font(.ui(.subheadline))
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                if let title = problem.retryTitle {
                    Button(title) {
                        Task { await account.retry() }
                    }
                    .buttonStyle(CutButtonStyle(.quiet, flush: true))
                    .disabled(account.isBusy)
                }
            }
        }
        .cutCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("connect-problem")
    }
}

struct FactRow: View {
    let label: String
    let value: String
    var mono = false

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .kitLabel()
            Spacer(minLength: 16)
            Text(value)
                .font(mono ? .mono(.subheadline) : .ui(.subheadline))
                .foregroundStyle(Palette.text)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Access key

/// The older way in: paste a key made on the site. Kept for people who already use one.
struct AccessKeyView: View {
    @Environment(Account.self) private var account

    @State private var pasted = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Signing in or pairing is easier and gives this iPhone less power. Use a key only if you already work with one.")
                    .font(.ui(.body))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 20) {
                    Step(number: 1, text: Text("Open your keys page on pantessa.com and sign in.")) {
                        Link(destination: Site.keys) {
                            Label("Open pantessa.com/dashboard/keys", systemImage: "safari")
                                .font(.ui(.subheadline, weight: .semibold))
                        }
                        .buttonStyle(CutButtonStyle(.quiet, flush: true))
                    }
                    Step(number: 2, text: Text("Make a new key. Name it iPhone so you can find it later, then copy it.")) {
                        EmptyView()
                    }
                    Step(number: 3, text: Text("Come back and paste it here.")) {
                        pasteField
                    }
                }

                if let problem = account.problem {
                    ProblemCard(problem: problem)
                }

                Button {
                    Task { await account.connect(key: pasted) }
                } label: {
                    Group {
                        if account.activity == .checkingKey {
                            BusyLabel(text: "Checking the key", tint: Palette.background)
                        } else {
                            Text("Connect")
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(CutButtonStyle(.primary))
                .disabled(pasted.isEmpty || account.isBusy)

                Text("The key stays in this iPhone's Keychain and is sent only to pantessa.com. The app only reads with it. A key can do more than read on the site, so pause or revoke it on the keys page if this iPhone is lost.")
                    .font(.ui(.footnote))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
        }
        .background(Palette.background)
        .navigationTitle("Access key")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var pasteField: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let key = AccessKey.normalized(pasted) {
                HStack {
                    Image(systemName: "key.fill").foregroundStyle(Palette.up)
                    Text(AccessKey.preview(key))
                        .font(.mono(.body))
                        .foregroundStyle(Palette.text)
                    Spacer()
                    Button("Clear") {
                        pasted = ""
                        account.clearProblem()
                    }
                    .buttonStyle(CutButtonStyle(.quiet))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background(Palette.surface, in: CutCorner(cut: 8))
            } else {
                SecureField("yf_…", text: $pasted)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.mono(.body))
                    .padding(12)
                    .frame(minHeight: 48)
                    .background(Palette.surface, in: CutCorner(cut: 8))
                    .overlay(CutCorner(cut: 8).strokeBorder(Palette.line, lineWidth: 1))

                Button {
                    if let text = UIPasteboard.general.string {
                        pasted = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        account.clearProblem()
                    }
                } label: {
                    Label("Paste from clipboard", systemImage: "doc.on.clipboard")
                }
                .buttonStyle(CutButtonStyle(.quiet, flush: true))
            }
        }
    }
}

