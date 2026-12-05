import GhosttyVt

/// Find in a terminal's screen and scrollback, by libghostty's incremental search. Matches
/// are ordered newest first: index 0 is the one nearest the bottom. Matching is byte-exact
/// except ASCII letters, which compare case-insensitively.
///
/// The search never scrolls the terminal itself; ``selectedRow`` tells the view where the
/// match is. ``select(_:)`` makes the match the terminal's selection, so it is drawn
/// highlighted and Copy takes it.
public final class TerminalSearch {
    public let terminal: Terminal
    private let handle: OpaquePointer

    public init(terminal: Terminal) throws(GhosttyError) {
        self.terminal = terminal
        var search: OpaquePointer?
        try check(ghostty_search_new(nil, &search, terminal.handle), "search_new")
        guard let search else { throw GhosttyError(GHOSTTY_OUT_OF_MEMORY, "search_new") }
        handle = search
        var scroll = GHOSTTY_SEARCH_SCROLL_NONE
        _ = ghostty_search_set(handle, GHOSTTY_SEARCH_OPT_SELECT_SCROLL, &scroll)
    }

    deinit {
        ghostty_search_free(handle)
    }

    /// Restarts the search when it changes; empty stops it.
    public var needle = "" {
        didSet {
            guard needle != oldValue else { return }
            if needle.isEmpty {
                _ = ghostty_search_set(handle, GHOSTTY_SEARCH_OPT_NEEDLE, nil)
                return
            }
            var bytes = Array(needle.utf8)
            bytes.withUnsafeMutableBufferPointer { buffer in
                var string = GhosttyString(ptr: buffer.baseAddress, len: buffer.count)
                _ = ghostty_search_set(handle, GHOSTTY_SEARCH_OPT_NEEDLE, &string)
            }
        }
    }

    /// Catches up with the terminal, working at most `steps` bounded steps. Returns true once
    /// complete; call again (on a later turn of the run loop) while it returns false.
    @discardableResult
    public func advance(steps: Int = 64) -> Bool {
        for _ in 0..<steps {
            var status = GHOSTTY_SEARCH_STATUS_COMPLETE
            guard ghostty_search_tick(handle, &status) == GHOSTTY_SUCCESS else { return true }
            switch status {
            case GHOSTTY_SEARCH_STATUS_RUNNING: continue
            case GHOSTTY_SEARCH_STATUS_FEED_REQUIRED:
                guard ghostty_search_feed(handle) == GHOSTTY_SUCCESS else { return true }
            default:
                return true
            }
        }
        return false
    }

    /// Searches everything now, blocking until done.
    public func run() {
        _ = ghostty_search_run(handle)
    }

    public var total: Int {
        var count = 0
        guard ghostty_search_get(handle, GHOSTTY_SEARCH_DATA_TOTAL_MATCHES, &count) == GHOSTTY_SUCCESS else { return 0 }
        return count
    }

    /// Index of the selected match, newest first.
    public var selectedIndex: Int? {
        var index = 0
        guard ghostty_search_get(handle, GHOSTTY_SEARCH_DATA_SELECTED_INDEX, &index) == GHOSTTY_SUCCESS else { return nil }
        return index
    }

    public enum Direction {
        /// Toward history (up); wraps from the oldest to the newest.
        case older
        /// Toward the bottom.
        case newer
    }

    /// Selects the next match in `direction` and makes it the terminal's selection.
    public func select(_ direction: Direction) {
        switch direction {
        case .older: _ = ghostty_search_select_next(handle)
        case .newer: _ = ghostty_search_select_prev(handle)
        }
        guard var match = selectedMatch else { return }
        _ = ghostty_terminal_set(terminal.handle, GHOSTTY_TERMINAL_OPT_SELECTION, &match)
    }

    /// The selected match's first cell, in screen coordinates (row 0: the top of history).
    public var selectedRow: Int? {
        guard var match = selectedMatch else { return nil }
        var coordinate = GhosttyPointCoordinate()
        guard ghostty_terminal_point_from_grid_ref(terminal.handle, &match.start, GHOSTTY_POINT_TAG_SCREEN, &coordinate) == GHOSTTY_SUCCESS else {
            return nil
        }
        return Int(coordinate.y)
    }

    private var selectedMatch: GhosttySelection? {
        var match = GhosttySelection()
        guard ghostty_search_get(handle, GHOSTTY_SEARCH_DATA_SELECTED_MATCH, &match) == GHOSTTY_SUCCESS else { return nil }
        return match
    }
}
