import UIKit

/// A tap recognizer that remembers the click count and input kind of its touch, so a
/// pointer's double click selects a word and its triple click a line, while touch taps keep
/// firing at once (no waiting for a second tap).
final class ClickCountTapRecognizer: UITapGestureRecognizer {
    /// 1 for a single click or tap, 2 for a double click, and so on.
    private(set) var clickCount = 1
    /// A trackpad or mouse click, not a finger.
    private(set) var isPointer = false

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch = touches.first {
            clickCount = touch.tapCount
            isPointer = touch.type == .indirectPointer
        }
        super.touchesBegan(touches, with: event)
    }
}
