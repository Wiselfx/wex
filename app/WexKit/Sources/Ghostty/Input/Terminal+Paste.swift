import GhosttyVt

extension Terminal {
    /// Bytes to send for pasting `text` into the program: unsafe control bytes become
    /// spaces, and the text is wrapped in bracketed-paste markers if the program asked for
    /// them (mode 2004), otherwise newlines become returns.
    public func encodePaste(_ text: String) -> [UInt8] {
        var bracketedPaste = GhosttyTerminalModeConfig(mode: 2004, value: false)
        let known = ghostty_terminal_get(handle, GHOSTTY_TERMINAL_DATA_MODE, &bracketedPaste) == GHOSTTY_SUCCESS
        return Self.encodePaste(text, bracketed: known && bracketedPaste.value)
    }

    static func encodePaste(_ text: String, bracketed: Bool) -> [UInt8] {
        var data = text.utf8.map { CChar(bitPattern: $0) }
        var needed = 0
        let sizing = data.withUnsafeMutableBufferPointer {
            ghostty_paste_encode($0.baseAddress, $0.count, bracketed, nil, 0, &needed)
        }
        guard sizing == GHOSTTY_SUCCESS || sizing == GHOSTTY_OUT_OF_SPACE else { return [] }
        var encoded = [UInt8](repeating: 0, count: needed)
        var written = 0
        let result = data.withUnsafeMutableBufferPointer { input in
            encoded.withUnsafeMutableBufferPointer { output in
                ghostty_paste_encode(input.baseAddress, input.count, bracketed, output.baseAddress, output.count, &written)
            }
        }
        guard result == GHOSTTY_SUCCESS else { return [] }
        return Array(encoded.prefix(written))
    }
}
