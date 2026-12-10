import SwiftUI
import UIKit

/// Pinch, pan and double-tap for the media viewer. The window owns the recognizers: the
/// context-menu view lies over the image and would keep SwiftUI's gestures from seeing a
/// touch, and only UIKit's pan also takes a trackpad's two-finger scroll.
struct PadMediaZoomGestures: UIViewRepresentable {
    let imageFrame: CGRect
    let isZoomed: Bool
    /// The pinch's scale and the point between the fingers, in the view's coordinates.
    let magnifyChanged: (CGFloat, CGPoint) -> Void
    let magnifyEnded: (CGFloat, CGPoint) -> Void
    let dragChanged: (CGSize) -> Void
    let dragEnded: (CGSize) -> Void
    let doubleTapped: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> Anchor {
        let view = Anchor()
        view.coordinator = context.coordinator
        context.coordinator.view = view
        return view
    }

    func updateUIView(_: Anchor, context: Context) {
        context.coordinator.parent = self
        context.coordinator.move = context.environment.padMediaMove
        context.coordinator.toggleChrome = context.environment.padToggleMediaChrome
    }

    static func dismantleUIView(_: Anchor, coordinator: Coordinator) {
        coordinator.attach(to: nil)
    }

    final class Anchor: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            coordinator?.attach(to: window)
        }

        override func hitTest(_: CGPoint, with _: UIEvent?) -> UIView? { nil }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: PadMediaZoomGestures?
        var move: (Int) -> Void = { _ in }
        var toggleChrome: () -> Void = {}
        weak var view: UIView?
        private weak var host: UIWindow?
        private lazy var pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
        private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        private lazy var doubleTap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        private lazy var singleTap = UITapGestureRecognizer(target: self, action: #selector(singleTapped))
        private lazy var swipeForward = UISwipeGestureRecognizer(target: self, action: #selector(swiped(_:)))
        private lazy var swipeBackward = UISwipeGestureRecognizer(target: self, action: #selector(swiped(_:)))

        func attach(to window: UIWindow?) {
            guard host !== window else { return }
            for recognizer in [pinch, pan, doubleTap, singleTap, swipeForward, swipeBackward] {
                host?.removeGestureRecognizer(recognizer)
                recognizer.delegate = self
                recognizer.cancelsTouchesInView = false
                recognizer.delaysTouchesEnded = false
                window?.addGestureRecognizer(recognizer)
            }
            pan.allowedScrollTypesMask = .continuous
            doubleTap.numberOfTapsRequired = 2
            singleTap.require(toFail: doubleTap)
            swipeForward.direction = .left
            swipeBackward.direction = .right
            host = window
        }

        private func isOverImage(_ point: CGPoint) -> Bool {
            parent?.imageFrame.contains(point) == true
        }

        func gestureRecognizer(_: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let view, !(touch.view is UIControl) else { return false }
            return isOverImage(touch.location(in: view))
        }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let view else { return false }
            if gesture === pan, parent?.isZoomed != true { return false }
            // A zoomed image's drag moves around it rather than to the next one.
            if gesture is UISwipeGestureRecognizer, parent?.isZoomed == true { return false }
            return isOverImage(gesture.location(in: view))
        }

        func gestureRecognizer(
            _ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            (gesture === pinch && other === pan) || (gesture === pan && other === pinch)
        }

        @objc private func pinched(_ pinch: UIPinchGestureRecognizer) {
            guard let view else { return }
            let location = pinch.location(in: view)
            switch pinch.state {
            case .began, .changed: parent?.magnifyChanged(pinch.scale, location)
            case .ended, .cancelled, .failed:
                parent?.magnifyEnded(pinch.scale, location)
                // The pinch committed the pan's movement, so a pan that carries on starts again from here.
                pan.setTranslation(.zero, in: view)
            default: break
            }
        }

        @objc private func panned(_ pan: UIPanGestureRecognizer) {
            guard let view else { return }
            let moved = pan.translation(in: view)
            let translation = CGSize(width: moved.x, height: moved.y)
            switch pan.state {
            case .began, .changed: parent?.dragChanged(translation)
            case .ended, .cancelled, .failed: parent?.dragEnded(translation)
            default: break
            }
        }

        @objc private func tapped() {
            parent?.doubleTapped()
        }

        @objc private func singleTapped() {
            toggleChrome()
        }

        @objc private func swiped(_ swipe: UISwipeGestureRecognizer) {
            move(swipe.direction == .left ? 1 : -1)
        }
    }
}

extension EnvironmentValues {
    /// The viewer's previous and next, for a swipe across the image.
    @Entry var padMediaMove: (Int) -> Void = { _ in }
    /// Set by a tap on the image, to see it without the viewer's controls and thumbnails.
    @Entry var padMediaChromeHidden = false
    @Entry var padToggleMediaChrome: () -> Void = {}
}
