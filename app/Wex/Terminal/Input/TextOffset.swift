import UIKit

/// A position in the composition, in UTF-16 units.
final class TextOffset: UITextPosition {
    let value: Int

    init(_ value: Int) {
        self.value = value
        super.init()
    }
}
