import Ghostty
import UIKit

/// Keyboard input.
///
/// The software keyboard talks UITextInput so input methods (Japanese, Chinese, Korean...)
/// and dictation work. Its document is the text being composed, shown at the cursor, after
/// ``typed`` (with autocorrect on: the words just typed, so the keyboard can correct them).
/// Committed text goes straight to the terminal, which owns everything else on screen; a
/// correction erases with Backspace and types the replacement.
extension TerminalUIView: UITextInput {
    // MARK: Typing

    /// Always true, so backspace on an empty prompt still reaches the program.
    var hasText: Bool { true }

    func insertText(_ text: String) {
        // Committed text replaces any composition.
        if !composition.isEmpty { setComposition(Composition()) }
        remember(text)
        onText?(text)
    }

    func deleteBackward() {
        guard composition.isEmpty else {
            var shorter = composition
            shorter.deleteBackward()
            setComposition(shorter)
            return
        }
        if !typed.isEmpty { typed.removeLast() }
        onKey?(KeyPress(key: .backspace))
    }

    func replace(_ range: UITextRange, withText text: String) {
        guard let range = range as? TextOffsetRange else { return }
        let base = typed.utf16.count
        guard range.lower.value < base else {
            var result = composition
            result.replace(range.lower.value - base..<range.upper.value - base, with: text)
            setComposition(Composition())
            remember(result.text)
            if !result.text.isEmpty { onText?(result.text) }
            return
        }
        // A correction of typed text: erase back to its start, then type the new end of
        // the document.
        let document = (typed + composition.text) as NSString
        let lower = max(0, range.lower.value)
        let upper = min(max(range.upper.value, lower), document.length)
        let erased = (typed as NSString).substring(from: lower)
        let retyped = text + document.substring(from: upper)
        let kept = document.substring(to: lower)
        setComposition(Composition())
        for _ in 0..<erased.count { onKey?(KeyPress(key: .backspace)) }
        typed = kept
        remember(retyped)
        if !retyped.isEmpty { onText?(retyped) }
    }

    /// Adds committed text to ``typed`` while autocorrect is on: only what follows the last
    /// line break, at most 256 characters.
    private func remember(_ text: String) {
        guard preferences.autocorrects, !text.isEmpty else { return }
        typed += text
        if let newline = typed.lastIndex(where: { $0 == "\n" || $0 == "\r" }) {
            typed = String(typed[typed.index(after: newline)...])
        }
        if typed.count > 256 { typed = String(typed.suffix(256)) }
    }

    /// The terminal moved on from what was typed (a special key, a tap, a paste): the
    /// keyboard has nothing left to correct.
    func forgetTyped() {
        guard !typed.isEmpty else { return }
        inputDelegate?.textWillChange(self)
        typed = ""
        inputDelegate?.textDidChange(self)
    }

    // MARK: Composition

    /// Where the composition starts in the document: after ``typed``.
    private var compositionStart: Int { typed.utf16.count }

    var markedTextRange: UITextRange? {
        composition.isEmpty ? nil : TextOffsetRange(compositionStart, compositionStart + composition.length)
    }

    func setMarkedText(_ markedText: String?, selectedRange: NSRange) {
        setComposition(Composition(text: markedText ?? "", selection: selectedRange))
    }

    func unmarkText() {
        let committed = composition.text
        setComposition(Composition())
        remember(committed)
        if !committed.isEmpty { onText?(committed) }
    }

    var selectedTextRange: UITextRange? {
        get {
            let selection = composition.selection
            let start = compositionStart + selection.location
            return TextOffsetRange(start, start + selection.length)
        }
        set {
            guard let range = newValue as? TextOffsetRange else { return }
            let lower = max(0, range.lower.value - compositionStart)
            let upper = max(lower, range.upper.value - compositionStart)
            composition.selection = NSRange(location: lower, length: upper - lower)
        }
    }

    func text(in range: UITextRange) -> String? {
        guard let range = range as? TextOffsetRange else { return nil }
        let document = (typed + composition.text) as NSString
        let lower = max(0, min(range.lower.value, document.length))
        let upper = max(lower, min(range.upper.value, document.length))
        return document.substring(with: NSRange(location: lower, length: upper - lower))
    }

    private func setComposition(_ new: Composition) {
        composition = new
        compositionLabel.isHidden = new.isEmpty && !isAwaitingDictation
        if new.isEmpty, isAwaitingDictation {
            compositionLabel.attributedText = NSAttributedString(string: "…", attributes: [
                .font: font.regular,
                .foregroundColor: UIColor.secondaryLabel,
                .backgroundColor: UIColor.black,
            ])
        } else if !new.isEmpty {
            compositionLabel.attributedText = NSAttributedString(string: new.text, attributes: [
                .font: font.regular,
                .foregroundColor: UIColor.white,
                .backgroundColor: UIColor.black,
                .underlineStyle: NSUnderlineStyle.single.rawValue,
            ])
        } else {
            return
        }
        compositionLabel.sizeToFit()
        var origin = cursorFrame.origin
        origin.x = max(0, min(origin.x, bounds.width - compositionLabel.bounds.width))
        compositionLabel.frame.origin = origin
    }

    // MARK: Dictation

    /// Speech is being recognized: an ellipsis at the cursor until the text arrives.
    func insertDictationResultPlaceholder() -> Any {
        isAwaitingDictation = true
        setComposition(composition)
        return DictationPlaceholder()
    }

    func removeDictationResultPlaceholder(_ placeholder: Any, willInsertResult: Bool) {
        isAwaitingDictation = false
        setComposition(composition)
    }

    func frame(forDictationResultPlaceholder placeholder: Any) -> CGRect {
        isAwaitingDictation && composition.isEmpty ? compositionLabel.frame : cursorFrame
    }

    // MARK: Positions

    private var documentLength: Int { compositionStart + composition.length }

    var beginningOfDocument: UITextPosition { TextOffset(0) }
    var endOfDocument: UITextPosition { TextOffset(documentLength) }

    func textRange(from fromPosition: UITextPosition, to toPosition: UITextPosition) -> UITextRange? {
        guard let from = fromPosition as? TextOffset, let to = toPosition as? TextOffset else { return nil }
        return TextOffsetRange(from.value, to.value)
    }

    func position(from position: UITextPosition, offset: Int) -> UITextPosition? {
        guard let position = position as? TextOffset else { return nil }
        let moved = position.value + offset
        return (0...documentLength).contains(moved) ? TextOffset(moved) : nil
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
