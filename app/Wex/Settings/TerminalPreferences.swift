import Ghostty

/// The settings the terminal view applies, as one value.
struct TerminalPreferences: Equatable {
    enum CursorStyle: String, CaseIterable, Identifiable {
        /// What the program asks for.
        case program
        case block
        case bar
        case underline

        var id: Self { self }

        var shape: CursorShape? {
            switch self {
            case .program: nil
            case .block: .block
            case .bar: .bar
            case .underline: .underline
            }
        }
    }

    enum CursorBlink: String, CaseIterable, Identifiable {
        case program
        case on
        case off

        var id: Self { self }
    }

    var cursorStyle = CursorStyle.program
    var cursorBlink = CursorBlink.program
    /// Pixels instead of whole lines through history.
    var smoothScrolling = true
    var opensKeyboardOnTap = true
    var copiesOnSelect = false
    var autocorrects = false
    /// Hardware keyboards.
    var keyRepeat = KeyRepeat()

    /// `cursor` as these preferences show it. `focused`: the terminal has keyboard focus;
    /// without it a block cursor is drawn hollow.
    func apply(to cursor: RenderCursor, focused: Bool) -> RenderCursor {
        var cursor = cursor
        if let shape = cursorStyle.shape { cursor.shape = shape }
        switch cursorBlink {
        case .program: break
        case .on: cursor.blinking = true
        case .off: cursor.blinking = false
        }
        if !focused {
            cursor.blinking = false
            if cursor.shape == .block { cursor.shape = .hollowBlock }
        }
        return cursor
    }
}
