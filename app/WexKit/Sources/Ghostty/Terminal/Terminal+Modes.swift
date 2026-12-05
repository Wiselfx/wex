import GhosttyVt

/// Mode and screen queries. Against the mirror these reflect what the program asked for.
extension Terminal {
    /// DEC private mode `number` (e.g. 1 cursor keys, 1007 alternate scroll, 2004 bracketed
    /// paste); `nil` if libghostty does not know the mode.
    public func decMode(_ number: UInt16) -> Bool? {
        var config = GhosttyTerminalModeConfig(mode: number, value: false)
        guard ghostty_terminal_get(handle, GHOSTTY_TERMINAL_DATA_MODE, &config) == GHOSTTY_SUCCESS else { return nil }
        return config.value
    }

    /// The program switched to the alternate screen (full-screen programs). It has no
    /// history.
    public var isAlternateScreen: Bool {
        value(of: GHOSTTY_TERMINAL_DATA_ACTIVE_SCREEN, as: GhosttyTerminalScreen.self) == GHOSTTY_TERMINAL_SCREEN_ALTERNATE
    }

    /// The program asked for mouse events (any of modes 9, 1000, 1002, 1003).
    public var isMouseTracking: Bool {
        value(of: GHOSTTY_TERMINAL_DATA_MOUSE_TRACKING, as: Bool.self) ?? false
    }
}
