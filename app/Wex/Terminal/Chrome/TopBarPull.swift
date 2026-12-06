import SwiftUI
import UIKit

/// Reports a downward drag that starts in the navigation bar: distance while it moves, then
/// whether it went far enough when the finger lifts. The recognizer sits on the window, so it
/// sees touches on the bar's own buttons; a pull cancels their tap.
struct TopBarPull: UIViewRepresentable {
    /// How far a pull must travel before letting go opens the palette.
    static let threshold: CGFloat = 24

    let changed: (CGFloat) -> Void
    let ended: (_ armed: Bool) -> Void

    func makeUIView(context: Context) -> InstallView {
        let view = InstallView()
        view.isUserInteractionEnabled = false
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ view: InstallView, context: Context) {
        context.coordinator.changed = changed
        context.coordinator.ended = ended
    }

    static func dismantleUIView(_ view: InstallView, coordinator: Coordinator) {
        coordinator.uninstall()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(changed: changed, ended: ended)
    }

    /// Installs the coordinator's recognizer on whatever window holds it.
    final class InstallView: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            coordinator?.install(on: window)
        }
    }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var changed: (CGFloat) -> Void
        var ended: (Bool) -> Void
        private var pan: UIPanGestureRecognizer?
        private var armed = false
        private let haptic = UIImpactFeedbackGenerator(style: .light)

        init(changed: @escaping (CGFloat) -> Void, ended: @escaping (Bool) -> Void) {
            self.changed = changed
            self.ended = ended
        }

        func install(on window: UIWindow?) {
            uninstall()
            guard let window else { return }
            let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
            pan.maximumNumberOfTouches = 1
            pan.delaysTouchesBegan = false
            pan.delaysTouchesEnded = false
            pan.delegate = self
            window.addGestureRecognizer(pan)
            self.pan = pan
        }

        func uninstall() {
            if let pan { pan.view?.removeGestureRecognizer(pan) }
            pan = nil
        }

        /// Only touches that start within the top bar (the safe area plus the bar), and only
        /// while nothing is presented over the screen: a sheet's top is its own to drag.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let window = recognizer.view as? UIWindow, window.rootViewController?.presentedViewController == nil else { return false }
            return touch.location(in: window).y <= window.safeAreaInsets.top + 56
        }

        /// Downward and mostly vertical.
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            return velocity.y > 0 && velocity.y > abs(velocity.x)
        }

        @objc private func panned(_ pan: UIPanGestureRecognizer) {
            let distance = max(0, pan.translation(in: pan.view).y)
            switch pan.state {
            case .began:
                armed = false
                haptic.prepare()
                changed(distance)
            case .changed:
                let nowArmed = distance >= TopBarPull.threshold
                if nowArmed != armed {
                    armed = nowArmed
                    if armed { haptic.impactOccurred() }
                }
                changed(distance)
            case .ended:
                ended(armed)
                armed = false
            case .cancelled, .failed:
                ended(false)
                armed = false
            default:
                break
            }
        }
    }
}
