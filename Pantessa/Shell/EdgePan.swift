import SwiftUI
import UIKit

// Squad ios-seamless, lane shell. The drag from the left edge of the screen, as the system
// makes it (`UIScreenEdgePanGestureRecognizer`), so it starts where a person expects and
// never where a scroll or the chart's pan starts.
//
// It is asked whether it may start when the finger lands. On a pushed screen the answer is
// no, so the finger belongs to that screen's own back swipe and to nothing of ours.

struct EdgePan: UIViewRepresentable {
    /// May a drag start now? Asked once, when a finger lands at the edge.
    var allowed: @MainActor () -> Bool
    /// The finger moved: points travelled from the edge.
    var changed: @MainActor (CGFloat) -> Void
    /// The finger lifted: points travelled, points per second, and whether the system took the touch away.
    var ended: @MainActor (_ travelled: CGFloat, _ velocity: CGFloat, _ cancelled: Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> Anchor {
        let view = Anchor()
        view.isUserInteractionEnabled = false
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ view: Anchor, context: Context) {
        context.coordinator.parent = self
    }

    static func dismantleUIView(_ view: Anchor, coordinator: Coordinator) {
        coordinator.remove()
    }

    /// An invisible view that puts the recognizer on whatever window it lands in.
    final class Anchor: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            coordinator?.install(in: window)
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: EdgePan
        private let recognizer = UIScreenEdgePanGestureRecognizer()

        init(_ parent: EdgePan) {
            self.parent = parent
            super.init()
            recognizer.edges = .left
            recognizer.delegate = self
            recognizer.cancelsTouchesInView = true
            recognizer.name = "pantessa.shell.edge"
            recognizer.addTarget(self, action: #selector(pan(_:)))
        }

        func install(in window: UIWindow?) {
            guard recognizer.view !== window else { return }
            remove()
            window?.addGestureRecognizer(recognizer)
        }

        func remove() {
            recognizer.view?.removeGestureRecognizer(recognizer)
        }

        @objc private func pan(_ gesture: UIScreenEdgePanGestureRecognizer) {
            let travelled = gesture.translation(in: gesture.view).x
            switch gesture.state {
            case .began, .changed:
                parent.changed(travelled)
            case .ended:
                parent.ended(travelled, gesture.velocity(in: gesture.view).x, false)
            case .cancelled, .failed:
                parent.ended(travelled, 0, true)
            default:
                break
            }
        }

        // Decided when the finger lands: a touch we may not have is never ours, so it
        // cannot delay or steal another screen's gesture.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            parent.allowed()
        }

        // A scroll view under the finger waits until the edge drag has said yes or no. It
        // says no at once unless the finger landed at the very edge and moved sideways.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && !(other is UIScreenEdgePanGestureRecognizer)
        }
    }

    /// Is any screen on show pushed on a navigation stack? Then a swipe from the left edge
    /// is that stack's back swipe.
    @MainActor
    static func stackIsPushed() -> Bool {
        func pushed(_ controller: UIViewController) -> Bool {
            if let stack = controller as? UINavigationController,
               stack.viewIfLoaded?.window != nil,
               stack.viewControllers.count > 1 {
                return true
            }
            return controller.children.contains(where: pushed)
        }
        return UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .filter(\.isKeyWindow)
            .compactMap(\.rootViewController)
            .contains(where: pushed)
    }
}
