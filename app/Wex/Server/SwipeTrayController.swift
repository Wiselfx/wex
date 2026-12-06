import Observation

/// Which row of a list has its tray open; at most one does. Rows close themselves when it names another.
@MainActor
@Observable
final class SwipeTrayController {
    private(set) var openRow: AnyHashable?

    func open(_ row: AnyHashable) {
        openRow = row
    }

    /// Closes the open tray, whichever row it belongs to.
    func close() {
        openRow = nil
    }

    func isOpen(_ row: AnyHashable) -> Bool {
        openRow == row
    }
}
