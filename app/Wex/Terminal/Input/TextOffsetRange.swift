import UIKit

/// A range in the composition, in UTF-16 units.
final class TextOffsetRange: UITextRange {
    let lower: TextOffset
    let upper: TextOffset

    init(_ lower: Int, _ upper: Int) {
        self.lower = TextOffset(min(lower, upper))
        self.upper = TextOffset(max(lower, upper))
        super.init()
    }

    override var start: UITextPosition { lower }
    override var end: UITextPosition { upper }
    override var isEmpty: Bool { lower.value == upper.value }
}
