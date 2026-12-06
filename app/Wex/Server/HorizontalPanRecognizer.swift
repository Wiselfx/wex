import UIKit
import UIKit.UIGestureRecognizerSubclass

/// A pan that fails, handing the touch to scrolling, once the finger has travelled more vertically
/// than horizontally and more than ``SwipeGeometry/verticalSlop`` points.
final class HorizontalPanRecognizer: UIPanGestureRecognizer {
    private var start: CGPoint = .zero

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        start = touches.first?.location(in: nil) ?? .zero
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard state == .possible, let touch = touches.first else { return }
        let point = touch.location(in: nil)
        let vertical = abs(point.y - start.y)
        if vertical > abs(point.x - start.x), vertical > SwipeGeometry.verticalSlop {
            state = .failed
        }
    }
}
