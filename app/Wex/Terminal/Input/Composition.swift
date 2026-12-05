import Foundation

/// Text an input method or dictation is still composing, shown at the cursor and sent to
/// the terminal only when committed. Offsets are UTF-16 units, as UITextInput counts them.
struct Composition: Equatable {
    var text = ""
    var selection = NSRange(location: 0, length: 0)

    var isEmpty: Bool { text.isEmpty }
    var length: Int { text.utf16.count }

    func text(in range: Range<Int>) -> String {
        (text as NSString).substring(with: clamped(range))
    }

    mutating func replace(_ range: Range<Int>, with replacement: String) {
        let target = clamped(range)
        text = (text as NSString).replacingCharacters(in: target, with: replacement)
        selection = NSRange(location: target.location + replacement.utf16.count, length: 0)
    }

    mutating func deleteBackward() {
        guard !text.isEmpty else { return }
        text.removeLast()
        selection = NSRange(location: length, length: 0)
    }

    private func clamped(_ range: Range<Int>) -> NSRange {
        let lower = max(0, min(range.lowerBound, length))
        let upper = max(lower, min(range.upperBound, length))
        return NSRange(location: lower, length: upper - lower)
    }
}
