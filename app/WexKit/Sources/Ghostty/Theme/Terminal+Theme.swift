import GhosttyVt

extension Terminal {
    /// Makes `theme` the terminal's default colors.
    public func apply(_ theme: TerminalTheme) {
        var background = GhosttyColorRgb(theme.background)
        var foreground = GhosttyColorRgb(theme.foreground)
        _ = ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_COLOR_BACKGROUND, &background)
        _ = ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_COLOR_FOREGROUND, &foreground)
        if var cursor = theme.cursor.map(GhosttyColorRgb.init) {
            _ = ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_COLOR_CURSOR, &cursor)
        } else {
            _ = ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_COLOR_CURSOR, nil)
        }
        var palette = theme.fullPalette.map(GhosttyColorRgb.init)
        palette.withUnsafeMutableBufferPointer { buffer in
            _ = ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_COLOR_PALETTE, buffer.baseAddress)
        }
    }
}

extension GhosttyColorRgb {
    init(_ color: RGB) {
        self.init(r: color.r, g: color.g, b: color.b)
    }
}
