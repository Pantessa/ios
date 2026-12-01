import SwiftUI

extension View {
    /// The title of a top-level screen (a tab): Fraunces in the bar's centre,
    /// the same size and place on every tab. The plain `navigationTitle` stays
    /// for the back button and VoiceOver's screen name.
    func screenTitle(_ title: String) -> some View {
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(title)
                        .font(.display(22))
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                }
            }
    }
}
