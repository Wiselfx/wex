import Foundation
import Observation
import WexProtocol

/// What the home list's controls ask for, and the prompts they raise. Each command names the
/// server it acts on, so one instance serves every host in the list. Errors of a command
/// show in an alert (``HomeAlerts``).
@MainActor
@Observable
final class HomeCommands {
    /// The terminal the list shows: set by a tap on a row, or by a command that starts one.
    var openTerminal: OpenTerminal?

    // Host menu.
    var editingHost: SavedHost?
    var removingHost: SavedHost?
    var isShowingConnectionInfo = false
    private(set) var infoSession: ServerSession?

    // Prompts: one alert each, with the text it edits.
    var isRenamingBlock = false
    var blockName = ""
    var isRenamingWindow = false
    var windowLabel = ""
    var isRenamingSession = false
    var sessionLabel = ""
    var isClosingSession = false
    private(set) var closingSession: ServerSession?
    private(set) var closingItem: SessionView?
    var isShowingError = false
    private(set) var errorMessage = ""

    /// Sessions whose tabs could not be loaded; their card shows a retry.
    private(set) var failedLoads: Set<SessionKey> = []

    @ObservationIgnored private var renamingBlock: (block: BlockInfo, session: ServerSession)?
    @ObservationIgnored private var renamingWindow: (window: WindowView, item: SessionView, session: ServerSession)?
    @ObservationIgnored private var renamingSession: (item: SessionView, session: ServerSession)?

    // MARK: Opening

    func open(_ block: BlockInfo, on session: ServerSession) {
        openTerminal = OpenTerminal(host: session.host.id, block: block)
    }

    func showConnectionInfo(of session: ServerSession) {
        infoSession = session
        isShowingConnectionInfo = true
    }

    // MARK: Creating

    func createTerminal(on session: ServerSession) {
        run {
            let block = try await session.createBlock()
            self.open(block, on: session)
        }
    }

    func createSession(on session: ServerSession) {
        run {
            let block = try await session.createSession()
            self.open(block, on: session)
        }
    }

    func newWindow(in item: SessionView, on session: ServerSession) {
        run {
            let block = try await session.newWindow(in: item.id)
            self.open(block, on: session)
        }
    }

    /// Starts the terminal a shortcut asked for, then types its command.
    func start(_ request: TerminalRequest, on session: ServerSession) {
        run {
            let block = try await session.createBlock(cwd: request.folder)
            self.open(block, on: session)
            if let command = request.command {
                try await session.type(command + "\r", into: block.id)
            }
        }
    }

    // MARK: Renaming and closing

    func beginRename(_ block: BlockInfo, on session: ServerSession) {
        renamingBlock = (block, session)
        blockName = block.name
        isRenamingBlock = true
    }

    func commitRenameBlock() {
        guard let target = renamingBlock else { return }
        renamingBlock = nil
        let name = blockName.trimmingCharacters(in: .whitespaces)
        run { try await target.session.renameBlock(target.block.id, to: name) }
    }

    func beginRename(_ window: WindowView, in item: SessionView, on session: ServerSession) {
        renamingWindow = (window, item, session)
        windowLabel = window.label
        isRenamingWindow = true
    }

    func commitRenameWindow() {
        guard let target = renamingWindow else { return }
        renamingWindow = nil
        let label = windowLabel.trimmingCharacters(in: .whitespaces)
        run { try await target.session.renameWindow(target.window.id, in: target.item.id, to: label) }
    }

    func beginRename(_ item: SessionView, on session: ServerSession) {
        renamingSession = (item, session)
        sessionLabel = item.label
        isRenamingSession = true
    }

    func commitRenameSession() {
        guard let target = renamingSession else { return }
        renamingSession = nil
        let label = sessionLabel.trimmingCharacters(in: .whitespaces)
        run { try await target.session.renameSession(target.item.id, to: label) }
    }

    func confirmClose(_ item: SessionView, on session: ServerSession) {
        closingItem = item
        closingSession = session
        isClosingSession = true
    }

    func commitCloseSession() {
        guard let item = closingItem, let session = closingSession else { return }
        closingItem = nil
        closingSession = nil
        run { try await session.destroySession(item.id) }
    }

    func close(_ block: BlockInfo, on session: ServerSession) {
        run { try await session.closeBlock(block.id) }
    }

    func close(_ window: WindowView, in item: SessionView, on session: ServerSession) {
        run { try await session.closeWindow(window.id, in: item.id) }
    }

    func detach(_ block: BlockInfo, on session: ServerSession) {
        run { try await session.detach(block.id) }
    }

    // MARK: Loading

    /// Fetches `item` again. A failure marks its card (``failedLoads``) instead of raising an alert.
    func reload(_ item: SessionView, on session: ServerSession) {
        let key = SessionKey(host: session.host.id, session: item.id)
        failedLoads.remove(key)
        Task {
            do {
                try await session.reloadSession(item.id)
            } catch {
                self.failedLoads.insert(key)
            }
        }
    }

    /// A card that waited too long for its tabs counts as failed.
    func markLoadFailed(_ key: SessionKey) {
        failedLoads.insert(key)
    }

    // MARK: Errors

    func show(_ error: any Error) {
        errorMessage = error.localizedDescription
        isShowingError = true
    }

    private func run(_ work: @escaping @MainActor @Sendable () async throws -> Void) {
        Task {
            do {
                try await work()
            } catch {
                self.show(error)
            }
        }
    }
}
