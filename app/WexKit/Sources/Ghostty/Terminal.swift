import GhosttyVt

/// A libghostty-vt terminal: the app's mirror of one server block.
///
/// Not thread-safe: confine each terminal to one isolation domain (the app keeps it on the
/// actor that applies the block's stream). The mirror never answers terminal queries; only
/// the server's terminal does, so programs get exactly one reply.
public final class Terminal {
    let handle: OpaquePointer

    /// A blank terminal.
    public init(cols: UInt16, rows: UInt16) throws(GhosttyError) {
        var handle: OpaquePointer?
        try check(ghostty_terminal_new(nil, &handle, cols, rows), "terminal_new")
        guard let handle else { throw GhosttyError(GHOSTTY_OUT_OF_MEMORY, "terminal_new") }
        self.handle = handle
    }

    /// Takes ownership of a terminal created by libghostty (e.g. by a snapshot decoder).
    init(adopting handle: OpaquePointer) {
        self.handle = handle
    }

    deinit {
        ghostty_terminal_free(handle)
    }

    /// Feeds program output through the VT parser.
    public func write(_ bytes: some Collection<UInt8>) {
        let wroteInPlace = bytes.withContiguousStorageIfAvailable { buffer in
            ghostty_terminal_vt_write(handle, buffer.baseAddress, buffer.count)
        } != nil
        if !wroteInPlace {
            let copy = Array(bytes)
            copy.withUnsafeBufferPointer { ghostty_terminal_vt_write(handle, $0.baseAddress, $0.count) }
        }
    }

    public func resize(cols: UInt16, rows: UInt16, cellWidthPx: UInt32, cellHeightPx: UInt32) throws(GhosttyError) {
        try check(ghostty_terminal_resize(handle, cols, rows, cellWidthPx, cellHeightPx), "terminal_resize")
    }

    public var cols: UInt16 { value(of: GHOSTTY_TERMINAL_DATA_COLS, as: UInt16.self) ?? 0 }
    public var rows: UInt16 { value(of: GHOSTTY_TERMINAL_DATA_ROWS, as: UInt16.self) ?? 0 }
    public var cursorX: UInt16 { value(of: GHOSTTY_TERMINAL_DATA_CURSOR_X, as: UInt16.self) ?? 0 }
    public var cursorY: UInt16 { value(of: GHOSTTY_TERMINAL_DATA_CURSOR_Y, as: UInt16.self) ?? 0 }
    public var scrollbackRows: Int { value(of: GHOSTTY_TERMINAL_DATA_SCROLLBACK_ROWS, as: Int.self) ?? 0 }

    /// The title set by the program (OSC 0/2), or empty.
    public var title: String {
        guard let s = value(of: GHOSTTY_TERMINAL_DATA_TITLE, as: GhosttyString.self), let ptr = s.ptr, s.len > 0 else {
            return ""
        }
        return String(decoding: UnsafeBufferPointer(start: ptr, count: s.len), as: UTF8.self)
    }

    /// History and screen as plain text, trailing whitespace trimmed.
    public func plainText() throws(GhosttyError) -> String {
        var formatter: OpaquePointer?
        try check(ghostty_formatter_terminal_new(nil, &formatter, handle), "formatter_new")
        guard let formatter else { throw GhosttyError(GHOSTTY_OUT_OF_MEMORY, "formatter_new") }
        defer { ghostty_formatter_free(formatter) }
        var needed = 0
        let sizing = ghostty_formatter_format_buf(formatter, nil, 0, &needed)
        guard sizing == GHOSTTY_SUCCESS || sizing == GHOSTTY_OUT_OF_SPACE else {
            throw GhosttyError(sizing, "formatter_format")
        }
        var buffer = [UInt8](repeating: 0, count: needed)
        var written = 0
        let result = buffer.withUnsafeMutableBufferPointer {
            ghostty_formatter_format_buf(formatter, $0.baseAddress, $0.count, &written)
        }
        try check(result, "formatter_format")
        return String(decoding: buffer.prefix(written), as: UTF8.self)
    }

    private func value<T>(of key: GhosttyTerminalData, as: T.Type) -> T? {
        let value = UnsafeMutablePointer<T>.allocate(capacity: 1)
        defer { value.deallocate() }
        guard ghostty_terminal_get(handle, key, value) == GHOSTTY_SUCCESS else { return nil }
        return value.pointee
    }
}
