import SwiftUI
import UIKit

/// Feeds a swipe row the horizontal pans that start on it. Touches that turn out vertical go to the
/// list's scrolling instead (see ``HorizontalPanRecognizer``).
struct SwipePan: UIGestureRecognizerRepresentable {
    let began: () -> Void
    /// The finger's horizontal travel since it touched down.
    let changed: (_ translation: CGFloat) -> Void
    /// The finger's horizontal velocity in points per second.
    let ended: (_ velocity: CGFloat) -> Void
    let cancelled: () -> Void

    func makeUIGestureRecognizer(context: Context) -> HorizontalPanRecognizer {
        let pan = HorizontalPanRecognizer()
        pan.maximumNumberOfTouches = 1
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: HorizontalPanRecognizer, context: Context) {
        let translation = recognizer.translation(in: recognizer.view).x
        switch recognizer.state {
        case .began:
            began()
            changed(translation)
        case .changed:
            changed(translation)
        case .ended:
            ended(recognizer.velocity(in: recognizer.view).x)
        case .cancelled:
            cancelled()
        default:
            break
        }
    }
}
