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

    enum BlinkSpeed: String, CaseIterable, Identifiable {
        case slow, normal, fast

        var id: Self { self }

        /// Seconds the cursor stays on, and off.
        var interval: Double {
            switch self {
            case .slow: 0.9
            case .normal: 0.6
            case .fast: 0.35
            }
        }
    }

    var cursorStyle = CursorStyle.program
    var cursorBlink = CursorBlink.program
    /// Pixels instead of whole lines through history.
    var smoothScrolling = true
    var opensKeyboardOnTap = true
    var copiesOnSelect = false
    var autocorrects = false
    var blinkSpeed = BlinkSpeed.normal
    var cursorMotion = CursorMotion.Style.glide
    /// Minimum WCAG contrast of text against its background; 1 leaves colors as they are.
    var minimumContrast: Double = 1
    /// Text colors snap to the theme's 16 colors and foreground.
    var forcesThemePalette = false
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
