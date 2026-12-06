import Foundation
import WexClient
import WexProtocol

/// Session, window and pane requests. Views update from `session.view_changed`; requests
/// that start blocks also fetch the new view and blocks, so callers can show them at once.
extension ServerSession {
    /// A session with one window and one shell; returns that block.
    func createSession(label: String? = nil, cwd: String? = nil) async throws -> BlockInfo {
        let view = try await create({ key in
            .sessionCreate(SessionCreate(
                label: label, layout: .block(BlockSpec(command: host.startupWords, cwd: cwd)), idempotencyKey: key
            ))
        }, returning: SessionView.self)
        store(view)
        guard let block = view.windows.first?.focusedBlock else {
            throw ClientError.protocolViolation("a new session without a window")
        }
        return try await fetchBlock(block)
    }

    /// A window with one shell in `session`, made active; returns the block. The shell
    /// starts in `cwd`, else the server's default.
    func newWindow(in session: SessionID, cwd: String? = nil) async throws -> BlockInfo {
        let result = try await create({ key in
            .sessionNewWindow(NewWindow(
                session: session, layout: .block(BlockSpec(command: host.startupWords, cwd: cwd)), idempotencyKey: key
            ))
        }, returning: NewBlocksResult.self)
        return try await started(result, in: session)
    }

    /// A shell beside `block`, in its directory, focused; returns it.
    func split(_ block: BlockID, _ direction: SplitDirection, side: SplitSide = .after) async throws -> BlockInfo {
        guard let place = self.place(of: block) else {
            throw ClientError.protocolViolation("the terminal is in no window")
        }
        let cwd = directory(of: block)
        let result = try await create({ key in
            .sessionNewSplit(NewSplit(
                session: place.session.id, anchor: block, direction: direction, side: side,
                layout: .block(BlockSpec(command: host.startupWords, cwd: cwd)), focus: true, idempotencyKey: key
            ))
        }, returning: NewBlocksResult.self)
        return try await started(result, in: place.session.id)
    }

    /// Makes `block` its window's focused block and the window active, unless it is already.
    func focus(_ block: BlockID) async throws {
        guard let place = self.place(of: block),
              place.window.focusedBlock != block || place.session.activeWindow != place.window.id
        else { return }
        let control = try requireControl()
        _ = try await control.call(
            .sessionFocusBlock(SessionBlockRef(session: place.session.id, block: block)), returning: EmptyResult.self
        )
    }

    /// Zooms `block` to fill its window, or restores the layout; nil switches.
    func zoom(_ block: BlockID, _ zoom: Bool? = nil) async throws {
        guard let place = self.place(of: block) else { return }
        let control = try requireControl()
        _ = try await control.call(
            .sessionZoomBlock(ZoomBlock(session: place.session.id, block: block, zoom: zoom)), returning: EmptyResult.self
        )
        try await reloadSession(place.session.id)
    }

    /// Sets a divider's split ratio.
    func resize(_ divider: LayoutDivider, to ratio: Double, in session: SessionID) async throws {
        let control = try requireControl()
        _ = try await control.call(
            .sessionResizePane(ResizePane(
                session: session, direction: divider.direction,
                beforeBlock: divider.beforeBlock, afterBlock: divider.afterBlock, ratio: ratio
            )),
            returning: EmptyResult.self
        )
        try await reloadSession(session)
    }

    /// Gives a window's panes equal shares; with `keepingResized`, dragged dividers stay.
    func balance(_ window: WindowID, in session: SessionID, keepingResized: Bool = false) async throws {
        let control = try requireControl()
        let params = BalanceWindow(session: session, window: window, keepResized: keepingResized)
        _ = try await control.call(.sessionBalanceWindow(params), returning: EmptyResult.self)
        try await reloadSession(session)
    }

    /// Swaps two panes' places.
    func swap(_ block: BlockID, with other: BlockID) async throws {
        guard let place = self.place(of: other) else { return }
        let control = try requireControl()
        _ = try await control.call(
            .sessionSwapBlocks(SwapBlocks(session: place.session.id, block: block, otherBlock: other)), returning: EmptyResult.self
        )
        try await reloadSession(place.session.id)
    }

    /// Moves `block`, from any window or detached, beside `anchor`.
    func move(_ block: BlockID, beside anchor: BlockID, _ direction: SplitDirection, side: SplitSide) async throws {
        guard let place = self.place(of: anchor) else { return }
        let from = self.place(of: block)?.session.id
        let control = try requireControl()
        _ = try await control.call(
            .sessionMoveBlock(MoveBlock(session: place.session.id, block: block, anchor: anchor, direction: direction, side: side)),
            returning: EmptyResult.self
        )
        try await reloadSession(place.session.id)
        if let from, from != place.session.id { try await reloadSession(from) }
    }

    /// Closes the window and its blocks.
    func closeWindow(_ window: WindowID, in session: SessionID) async throws {
        let control = try requireControl()
        _ = try await control.call(.sessionCloseWindow(WindowRef(session: session, window: window)), returning: EmptyResult.self)
        try await reloadSession(session)
    }

    /// An empty label restores the server's.
    func renameWindow(_ window: WindowID, in session: SessionID, to label: String) async throws {
        let control = try requireControl()
        _ = try await control.call(
            .sessionSetWindowLabel(WindowSetLabel(session: session, window: window, label: label)), returning: EmptyResult.self
        )
    }

    /// Moves `window` before `before` in its session; nil: to the end.
    func moveWindow(_ window: WindowID, in session: SessionID, before: WindowID?) async throws {
        let control = try requireControl()
        _ = try await control.call(
            .sessionMoveWindow(MoveWindow(session: session, window: window, beforeWindow: before)), returning: EmptyResult.self
        )
        try await reloadSession(session)
    }

    /// An empty label restores the server's.
    func renameSession(_ session: SessionID, to label: String) async throws {
        let control = try requireControl()
        _ = try await control.call(.sessionSetLabel(SessionSetLabel(session: session, label: label)), returning: EmptyResult.self)
    }

    /// Ends the session's windows and blocks.
    func destroySession(_ session: SessionID) async throws {
        let control = try requireControl()
        _ = try await control.call(.sessionDestroy(SessionRef(session: session)), returning: EmptyResult.self)
        try await reloadSession(session)
    }

    /// Takes `block` out of its window; it keeps running, listed with the detached blocks.
    func detach(_ block: BlockID) async throws {
        guard let place = self.place(of: block) else { return }
        let control = try requireControl()
        _ = try await control.call(
            .sessionDetachBlock(SessionBlockRef(session: place.session.id, block: block)), returning: EmptyResult.self
        )
        try await reloadSession(place.session.id)
    }

    /// The working directory `block` reports, if any.
    func directory(of block: BlockID) -> String? {
        guard let pwd = blocks.first(where: { $0.id == block })?.pwd, !pwd.isEmpty else { return nil }
        return pwd
    }

    private func started(_ result: NewBlocksResult, in session: SessionID) async throws -> BlockInfo {
        try await reloadSession(session)
        guard let block = result.blocks.first else {
            throw ClientError.protocolViolation("no block started")
        }
        return try await fetchBlock(block)
    }
}
