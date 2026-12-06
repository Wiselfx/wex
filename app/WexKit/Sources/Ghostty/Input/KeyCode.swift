import GhosttyVt

/// A physical key, by its US-layout position.
public enum KeyCode: Hashable, Sendable {
    case escape, tab, backspace, enter, space, delete
    case up, down, left, right, home, end, pageUp, pageDown
    /// `a` through `z`.
    case letter(Character)
    /// 0 through 9.
    case digit(UInt8)
    /// F1 through F12.
    case function(UInt8)
    /// A key with no code of its own; only its text is sent.
    case unidentified

    var ghostty: GhosttyKey {
        switch self {
        case .escape: GHOSTTY_KEY_ESCAPE
        case .tab: GHOSTTY_KEY_TAB
        case .backspace: GHOSTTY_KEY_BACKSPACE
        case .enter: GHOSTTY_KEY_ENTER
        case .space: GHOSTTY_KEY_SPACE
        case .delete: GHOSTTY_KEY_DELETE
        case .up: GHOSTTY_KEY_ARROW_UP
        case .down: GHOSTTY_KEY_ARROW_DOWN
        case .left: GHOSTTY_KEY_ARROW_LEFT
        case .right: GHOSTTY_KEY_ARROW_RIGHT
        case .home: GHOSTTY_KEY_HOME
        case .end: GHOSTTY_KEY_END
        case .pageUp: GHOSTTY_KEY_PAGE_UP
        case .pageDown: GHOSTTY_KEY_PAGE_DOWN
        case let .letter(character):
            // GHOSTTY_KEY_A ... GHOSTTY_KEY_Z are contiguous.
            if let ascii = character.lowercased().unicodeScalars.first?.value,
               (UInt32(UInt8(ascii: "a"))...UInt32(UInt8(ascii: "z"))).contains(ascii) {
                GhosttyKey(rawValue: GHOSTTY_KEY_A.rawValue + (ascii - UInt32(UInt8(ascii: "a"))))
            } else {
                GHOSTTY_KEY_UNIDENTIFIED
            }
        case let .digit(value):
            // GHOSTTY_KEY_DIGIT_0 ... GHOSTTY_KEY_DIGIT_9 are contiguous.
            value <= 9 ? GhosttyKey(rawValue: GHOSTTY_KEY_DIGIT_0.rawValue + UInt32(value)) : GHOSTTY_KEY_UNIDENTIFIED
        case let .function(number):
            // GHOSTTY_KEY_F1 ... GHOSTTY_KEY_F12 are contiguous.
            (1...12).contains(number) ? GhosttyKey(rawValue: GHOSTTY_KEY_F1.rawValue + UInt32(number - 1)) : GHOSTTY_KEY_UNIDENTIFIED
        case .unidentified: GHOSTTY_KEY_UNIDENTIFIED
        }
    }
}
