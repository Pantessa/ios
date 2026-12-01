import SwiftUI

extension View {
    /// `-scrollBottom YES` (debug builds): open scrolling screens at their end, so
    /// a screenshot shows what sits below the fold. Does nothing in Release.
    @ViewBuilder
    func debugScrollBottom() -> some View {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "scrollBottom") {
            defaultScrollAnchor(.bottom)
        } else {
            self
        }
        #else
        self
        #endif
    }
}
