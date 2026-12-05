import Ghostty
import UIKit

/// Keyboard input.
///
/// The software keyboard talks UITextInput so input methods (Japanese, Chinese, Korean...)
/// and dictation work. Its document is only the text being composed, shown at the cursor;
/// committed text goes straight to the terminal, which owns everything else on screen.
extension TerminalUIView: UITextInput {
    // MARK: Typing

    /// Always true, so backspace on an empty prompt still reaches the program.
    var hasText: Bool { true }

    func insertText(_ text: String) {
        // Committed text replaces any composition.
        if !composition.isEmpty { setComposition(Composition()) }
        onText?(text)
    }

    func deleteBackward() {
        guard composition.isEmpty else {
            var shorter = composition
            shorter.deleteBackward()
            setComposition(shorter)
            return
        }
        onKey?(KeyPress(key: .backspace))
    }

    func replace(_ range: UITextRange, withText text: String) {
        guard let range = range as? TextOffsetRange else { return }
        var result = composition
        result.replace(range.lower.value..<range.upper.value, with: text)
        setComposition(Composition())
        if !result.text.isEmpty { onText?(result.text) }
    }

    // MARK: Composition

    var markedTextRange: UITextRange? {
        composition.isEmpty ? nil : TextOffsetRange(0, composition.length)
    }

    func setMarkedText(_ markedText: String?, selectedRange: NSRange) {
        setComposition(Composition(text: markedText ?? "", selection: selectedRange))
    }

    func unmarkText() {
        let committed = composition.text
        setComposition(Composition())
        if !committed.isEmpty { onText?(committed) }
    }

    var selectedTextRange: UITextRange? {
        get {
            let selection = composition.selection
            return TextOffsetRange(selection.location, selection.location + selection.length)
        }
        set {
            guard let range = newValue as? TextOffsetRange else { return }
            composition.selection = NSRange(location: range.lower.value, length: range.upper.value - range.lower.value)
        }
    }

    func text(in range: UITextRange) -> String? {
        guard let range = range as? TextOffsetRange else { return nil }
        return composition.text(in: range.lower.value..<range.upper.value)
    }

    private func setComposition(_ new: Composition) {
        composition = new
        compositionLabel.isHidden = new.isEmpty
        guard !new.isEmpty else { return }
        compositionLabel.attributedText = NSAttributedString(string: new.text, attributes: [
            .font: font.regular,
            .foregroundColor: UIColor.white,
            .backgroundColor: UIColor.black,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
        ])
        compositionLabel.sizeToFit()
        var origin = cursorFrame.origin
        origin.x = max(0, min(origin.x, bounds.width - compositionLabel.bounds.width))
        compositionLabel.frame.origin = origin
    }

    // MARK: Positions

    var beginningOfDocument: UITextPosition { TextOffset(0) }
    var endOfDocument: UITextPosition { TextOffset(composition.length) }

    func textRange(from fromPosition: UITextPosition, to toPosition: UITextPosition) -> UITextRange? {
        guard let from = fromPosition as? TextOffset, let to = toPosition as? TextOffset else { return nil }
        return TextOffsetRange(from.value, to.value)
    }

    func position(from position: UITextPosition, offset: Int) -> UITextPosition? {
        guard let position = position as? TextOffset else { return nil }
        let moved = position.value + offset
        return (0...composition.length).contains(moved) ? TextOffset(moved) : nil
    }

    func position(from position: UITextPosition, in direction: UITextLayoutDirection, offset: Int) -> UITextPosition? {
        switch direction {
        case .left, .up: self.position(from: position, offset: -offset)
        default: self.position(from: position, offset: offset)
        }
    }

    func compare(_ position: UITextPosition, to other: UITextPosition) -> ComparisonResult {
        let lhs = (position as? TextOffset)?.value ?? 0
        let rhs = (other as? TextOffset)?.value ?? 0
        return lhs < rhs ? .orderedAscending : lhs > rhs ? .orderedDescending : .orderedSame
    }

    func offset(from: UITextPosition, to toPosition: UITextPosition) -> Int {
        ((toPosition as? TextOffset)?.value ?? 0) - ((from as? TextOffset)?.value ?? 0)
    }

    func position(within range: UITextRange, farthestIn direction: UITextLayoutDirection) -> UITextPosition? {
        switch direction {
        case .left, .up: range.start
        default: range.end
        }
    }

    func characterRange(byExtending position: UITextPosition, in direction: UITextLayoutDirection) -> UITextRange? {
        switch direction {
        case .left, .up: textRange(from: beginningOfDocument, to: position)
        default: textRange(from: position, to: endOfDocument)
        }
    }

    func baseWritingDirection(for position: UITextPosition, in direction: UITextStorageDirection) -> NSWritingDirection {
        .leftToRight
    }

    func setBaseWritingDirection(_ writingDirection: NSWritingDirection, for range: UITextRange) {}

    // MARK: Geometry (where the system puts candidate lists and the dictation UI)

    func firstRect(for range: UITextRange) -> CGRect {
        composition.isEmpty ? cursorFrame : compositionLabel.frame
    }

    func caretRect(for position: UITextPosition) -> CGRect {
        var caret = cursorFrame
        caret.size.width = 2
        return caret
    }

    func selectionRects(for range: UITextRange) -> [UITextSelectionRect] { [] }

    func closestPosition(to point: CGPoint) -> UITextPosition? { endOfDocument }

    func closestPosition(to point: CGPoint, within range: UITextRange) -> UITextPosition? { range.end }

    func characterRange(at point: CGPoint) -> UITextRange? { nil }

    // MARK: Hardware keys

    /// Special keys and modified keys; plain typing goes through `insertText` instead.
    func keyPress(for key: UIKey) -> KeyPress? {
        var modifiers: KeyModifiers = []
        if key.modifierFlags.contains(.shift) { modifiers.insert(.shift) }
        if key.modifierFlags.contains(.control) { modifiers.insert(.control) }
        if key.modifierFlags.contains(.alternate) { modifiers.insert(.alt) }
        let special: KeyCode? = switch key.keyCode {
        case .keyboardUpArrow: .up
        case .keyboardDownArrow: .down
        case .keyboardLeftArrow: .left
        case .keyboardRightArrow: .right
        case .keyboardEscape: .escape
        case .keyboardHome: .home
        case .keyboardEnd: .end
        case .keyboardPageUp: .pageUp
        case .keyboardPageDown: .pageDown
        case .keyboardDeleteForward: .delete
        case .keyboardTab: .tab
        case .keyboardReturnOrEnter: .enter
        case .keyboardDeleteOrBackspace: .backspace
        default: nil
        }
        if let special {
            let text = switch special {
            case .tab: "\t"
            case .enter: "\r"
            default: ""
            }
            return KeyPress(key: special, modifiers: modifiers, text: text)
        }
        // Command shortcuts belong to the system (copy, paste, ...).
        guard !modifiers.isDisjoint(with: [.control, .alt]) else { return nil }
        let base = key.charactersIgnoringModifiers.lowercased()
        let code: KeyCode = switch base {
        case "a"..."z" where base.count == 1: .letter(Character(base))
        case "0"..."9" where base.count == 1: .digit(UInt8(base) ?? 0)
        case " ": .space
        default: .unidentified
        }
        return KeyPress(key: code, modifiers: modifiers, text: key.characters, unshifted: base.unicodeScalars.first)
    }
}
