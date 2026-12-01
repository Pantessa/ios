import SwiftUI
import UIKit

/// The chart's touch layer: UIKit recognizers, because only they can negotiate with the
/// enclosing vertical ScrollView the way a chart needs.
///
/// The rules (see engine.md for why):
/// - One finger, mostly sideways: pans the chart, with inertia. Mostly up or down: the page
///   scrolls. Decided by the first ~10 points of travel (the larger velocity component wins),
///   and the page's own pan waits for that decision.
/// - Two fingers: pinch zooms around the point between them (and follows them sideways).
/// - Press and hold (0.22 s) without moving: the crosshair appears, the page stops scrolling,
///   and dragging reads candles with a selection tick on each new one. Lift to release.
/// - Keep holding still (another ~0.4 s, a firmer tick marks it) and lift without moving:
///   that is a deliberate press on a price, reported through `onPressPrice`.
/// - Tap a mark's flag: `onTapMark`. Double-tap: back to the latest candles.
struct ChartGestureLayer: UIViewRepresentable {
    let engine: ChartEngine

    func makeCoordinator() -> Coordinator { Coordinator(engine: engine) }

    func makeUIView(context: Context) -> UIView {
        let view = TouchView()
        view.backgroundColor = .clear
        view.isAccessibilityElement = false
        view.isMultipleTouchEnabled = true
        let c = context.coordinator

        let pan = UIPanGestureRecognizer(target: c, action: #selector(Coordinator.pan(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = c
        c.panRecognizer = pan

        let pinch = UIPinchGestureRecognizer(target: c, action: #selector(Coordinator.pinch(_:)))
        pinch.delegate = c
        c.pinchRecognizer = pinch

        let press = UILongPressGestureRecognizer(target: c, action: #selector(Coordinator.press(_:)))
        press.minimumPressDuration = 0.22
        press.allowableMovement = 10
        press.delegate = c
        c.pressRecognizer = press

        let double = UITapGestureRecognizer(target: c, action: #selector(Coordinator.doubleTap(_:)))
        double.numberOfTapsRequired = 2
        double.delegate = c

        let tap = UITapGestureRecognizer(target: c, action: #selector(Coordinator.tap(_:)))
        tap.require(toFail: double)
        tap.delegate = c

        // A press on a draggable mark's own target, then up and down: moves the mark. It only
        // receives touches that land on such a target, so everywhere else nothing changes.
        let markDrag = UILongPressGestureRecognizer(target: c, action: #selector(Coordinator.markDrag(_:)))
        markDrag.minimumPressDuration = ChartGestureLayer.markDragHold
        markDrag.allowableMovement = 10
        markDrag.delegate = c
        c.markDragRecognizer = markDrag
        pan.require(toFail: markDrag)
        press.require(toFail: markDrag)

        // Two fingers down and up without moving apart (a pinch moves them; then this fails).
        let twoTap = UITapGestureRecognizer(target: c, action: #selector(Coordinator.twoFingerTap(_:)))
        twoTap.numberOfTouchesRequired = 2
        twoTap.delegate = c
        c.twoTapRecognizer = twoTap

        [pan, pinch, press, double, tap, markDrag, twoTap].forEach(view.addGestureRecognizer)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.engine = engine
    }

    /// How long a finger rests on a draggable mark before it moves with the finger.
    static let markDragHold: TimeInterval = 0.12

    final class TouchView: UIView {}

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var engine: ChartEngine
        weak var panRecognizer: UIPanGestureRecognizer?
        weak var pinchRecognizer: UIPinchGestureRecognizer?
        weak var pressRecognizer: UILongPressGestureRecognizer?
        weak var markDragRecognizer: UILongPressGestureRecognizer?
        weak var twoTapRecognizer: UITapGestureRecognizer?
        private weak var pausedScroll: UIScrollView?

        init(engine: ChartEngine) { self.engine = engine }

        @objc func pan(_ g: UIPanGestureRecognizer) {
            switch g.state {
            case .began:
                engine.panBegan()
                engine.panChanged(translation: g.translation(in: g.view).x)
            case .changed:
                engine.panChanged(translation: g.translation(in: g.view).x)
            case .ended:
                engine.panEnded(velocity: g.velocity(in: g.view).x)
            case .cancelled, .failed:
                engine.panEnded(velocity: 0)
            default: break
            }
        }

        @objc func pinch(_ g: UIPinchGestureRecognizer) {
            let p = g.location(in: g.view)
            switch g.state {
            case .began:
                pauseScroll(from: g.view)
                engine.pinchBegan(centroid: p)
                g.scale = 1
            case .changed:
                if g.numberOfTouches >= 2 { engine.pinchChanged(scale: g.scale, centroid: p) }
            case .ended, .cancelled, .failed:
                engine.pinchEnded()
                resumeScroll()
            default: break
            }
        }

        @objc func press(_ g: UILongPressGestureRecognizer) {
            let p = g.location(in: g.view)
            switch g.state {
            case .began:
                pauseScroll(from: g.view)
                engine.crossBegan(at: p)
            case .changed:
                engine.crossChanged(at: p)
            case .ended, .cancelled, .failed:
                engine.crossEnded()
                resumeScroll()
            default: break
            }
        }

        @objc func markDrag(_ g: UILongPressGestureRecognizer) {
            let p = g.location(in: g.view)
            switch g.state {
            case .began:
                pauseScroll(from: g.view)
                _ = engine.markDragBegan(at: p)   // false only if the mark vanished: then nothing moves
            case .changed:
                engine.markDragChanged(at: p)
            case .ended:
                engine.markDragEnded(at: p, cancelled: false)
                resumeScroll()
            case .cancelled, .failed:
                engine.markDragEnded(at: p, cancelled: true)
                resumeScroll()
            default: break
            }
        }

        @objc func twoFingerTap(_ g: UITapGestureRecognizer) {
            engine.twoFingerTapped(at: g.location(in: g.view))
        }

        @objc func tap(_ g: UITapGestureRecognizer) {
            engine.tapped(at: g.location(in: g.view))
        }

        @objc func doubleTap(_ g: UITapGestureRecognizer) {
            engine.doubleTapped()
        }

        /// While the crosshair is up, a vertical drag reads prices instead of scrolling the page.
        private func pauseScroll(from view: UIView?) {
            var v = view?.superview
            while let s = v, !(s is UIScrollView) { v = s.superview }
            guard let scroll = v as? UIScrollView, scroll.isScrollEnabled else { return }
            scroll.isScrollEnabled = false
            pausedScroll = scroll
        }

        private func resumeScroll() {
            pausedScroll?.isScrollEnabled = true
            pausedScroll = nil
        }

        // MARK: Delegate

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            if g === markDragRecognizer { return engine.draggableMark(at: touch.location(in: g.view)) != nil }
            if g === twoTapRecognizer { return engine.onTwoFingerTap != nil }
            return true
        }

        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            if g === panRecognizer, let pan = g as? UIPanGestureRecognizer {
                // Sideways wins only when it clearly is sideways.
                let v = pan.velocity(in: pan.view)
                return abs(v.x) > abs(v.y) * 1.2
            }
            return true
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            // A second finger landing mid-pan hands over to the pinch; a pinch may start even
            // when the page has begun to move (it then pauses the page).
            if g === pinchRecognizer && other.view is UIScrollView { return true }
            return (g === panRecognizer && other === pinchRecognizer) || (g === pinchRecognizer && other === panRecognizer)
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            // The page's scroll waits until the chart has decided whether a drag is its own.
            // So does it while a finger rests on a draggable mark (that recognizer only ever
            // holds touches that landed on one).
            guard g === panRecognizer || g === markDragRecognizer else { return false }
            return other.view is UIScrollView && other is UIPanGestureRecognizer
        }
    }
}
