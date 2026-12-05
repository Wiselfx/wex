import GhosttyVt

/// A libghostty-vt terminal: the app's mirror of one server block.
///
/// Not thread-safe: confine each terminal to one isolation domain (the app keeps it on the
/// actor that applies the block's stream). The mirror never answers terminal queries; only
/// the server's terminal does, so programs get exactly one reply.
public final class Terminal {
    let handle: OpaquePointer

    /// Called during ``write(_:)`` when the program starts (`true`) or ends (`false`) a
    /// render hold (synchronized output, mode 2026). See ``RenderHoldPolicy``.
    public var onRenderHold: ((Bool) -> Void)?
    public private(set) var isRenderHeld = false
    /// Called during ``write(_:)`` when the program rings the bell (BEL).
    public var onBell: (() -> Void)?

    /// A blank terminal.
    public init(cols: UInt16, rows: UInt16) throws(GhosttyError) {
        var handle: OpaquePointer?
        try check(ghostty_terminal_new(nil, &handle, cols, rows), "terminal_new")
        guard let handle else { throw GhosttyError(GHOSTTY_OUT_OF_MEMORY, "terminal_new") }
        self.handle = handle
        installCallbacks()
    }

    /// Takes ownership of a terminal created by libghostty (e.g. by a snapshot decoder).
    init(adopting handle: OpaquePointer) {
        self.handle = handle
        installCallbacks()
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
    /// Screen size in pixels, as last given to ``resize(cols:rows:cellWidthPx:cellHeightPx:)``.
    public var widthPx: UInt32 { value(of: GHOSTTY_TERMINAL_DATA_WIDTH_PX, as: UInt32.self) ?? 0 }
    public var heightPx: UInt32 { value(of: GHOSTTY_TERMINAL_DATA_HEIGHT_PX, as: UInt32.self) ?? 0 }
    public var scrollbackRows: Int { value(of: GHOSTTY_TERMINAL_DATA_SCROLLBACK_ROWS, as: Int.self) ?? 0 }

    /// The title set by the program (OSC 0/2), or empty.
    public var title: String {
        guard let s = value(of: GHOSTTY_TERMINAL_DATA_TITLE, as: GhosttyString.self), let ptr = s.ptr, s.len > 0 else {
            return ""
        }
        return String(decoding: UnsafeBufferPointer(start: ptr, count: s.len), as: UTF8.self)
    }

    public var scrollbar: TerminalScrollbar {
        let bar = value(of: GHOSTTY_TERMINAL_DATA_SCROLLBAR, as: GhosttyTerminalScrollbar.self)
        return TerminalScrollbar(total: bar?.total ?? 0, offset: bar?.offset ?? 0, length: bar?.len ?? 0)
    }

    /// Moves the viewport. Output keeps flowing into the screen either way; the renderer
    /// shows whatever the viewport covers.
    public func scrollViewport(_ scroll: ViewportScroll) {
        var behavior = GhosttyTerminalScrollViewport()
        switch scroll {
        case .top:
            behavior.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_TOP
        case .bottom:
            behavior.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_BOTTOM
        case let .rows(delta):
            behavior.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_DELTA
            behavior.value.delta = delta
        case let .row(row):
            behavior.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_ROW
            behavior.value.row = Int(clamping: row)
        case let .prompts(delta):
            behavior.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_DELTA_PROMPT
            behavior.value.delta_prompt = delta
        }
        _ = ghostty_terminal_scroll_viewport(handle, behavior)
    }

    /// History and screen as plain text, trailing whitespace trimmed.
    public func plainText() throws(GhosttyError) -> String {
        try format(selection: nil)
    }

    /// Plain text of the whole screen, or of `selection` with soft wraps joined.
    func format(selection: UnsafeMutablePointer<GhosttySelection>?) throws(GhosttyError) -> String {
        var formatter: OpaquePointer?
        try check(ghostty_formatter_terminal_new(nil, &formatter, handle), "formatter_new")
        guard let formatter else { throw GhosttyError(GHOSTTY_OUT_OF_MEMORY, "formatter_new") }
        defer { ghostty_formatter_free(formatter) }
        if let selection {
            var unwrap = true
            try check(ghostty_formatter_set(formatter, GHOSTTY_FORMATTER_OPT_UNWRAP, &unwrap), "formatter_set")
            try check(ghostty_formatter_set(formatter, GHOSTTY_FORMATTER_OPT_SELECTION, selection), "formatter_set")
        }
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

    private func installCallbacks() {
        let renderHold: @convention(c) (OpaquePointer?, UnsafeMutableRawPointer?, Bool) -> Void = { _, userdata, held in
            guard let userdata else { return }
            let terminal = Unmanaged<Terminal>.fromOpaque(userdata).takeUnretainedValue()
            terminal.isRenderHeld = held
            terminal.onRenderHold?(held)
        }
        // libghostty takes callbacks and userdata as the pointer values themselves. The
        // terminal owns the handle, so the unretained reference can't outlive it.
        _ = ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_USERDATA, Unmanaged.passUnretained(self).toOpaque())
        _ = ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_RENDER_HOLD, unsafeBitCast(renderHold, to: UnsafeRawPointer.self))
        let bell: @convention(c) (OpaquePointer?, UnsafeMutableRawPointer?) -> Void = { _, userdata in
            guard let userdata else { return }
            Unmanaged<Terminal>.fromOpaque(userdata).takeUnretainedValue().onBell?()
        }
        _ = ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_BELL, unsafeBitCast(bell, to: UnsafeRawPointer.self))
    }

    func value<T: BitwiseCopyable>(of key: GhosttyTerminalData, as: T.Type) -> T? {
        let value = UnsafeMutablePointer<T>.allocate(capacity: 1)
        defer { value.deallocate() }
        guard ghostty_terminal_get(handle, key, value) == GHOSTTY_SUCCESS else { return nil }
        return value.pointee
    }
}
