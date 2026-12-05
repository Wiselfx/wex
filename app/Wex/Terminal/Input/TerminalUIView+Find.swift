import Ghostty
import UIKit

/// Find: the system find navigator searches the screen and all of history (libghostty's
/// search). The highlighted match becomes the selection, so Copy takes it; history scrolls
/// to bring it into view. ⌘F opens the navigator, ⌘G and ⇧⌘G step through matches.
extension TerminalUIView: UIFindInteractionDelegate {
    func findInteraction(_ interaction: UIFindInteraction, sessionFor view: UIView) -> UIFindSession? {
        TerminalFindSession(view: self)
    }

    func findInteraction(_ interaction: UIFindInteraction, didEnd session: UIFindSession) {
        terminalSearch?.needle = ""
        mirror?.terminal?.clearSelection()
        contentChanged()
    }

    func showFind() {
        finder.presentFindNavigator(showingReplace: false)
    }

    /// The search for the current terminal; a new one after a reconnect replaced it.
    func search() -> TerminalSearch? {
        guard let terminal = boundTerminal else { return nil }
        if let search = terminalSearch, search.terminal === terminal { return search }
        terminalSearch = try? TerminalSearch(terminal: terminal)
        return terminalSearch
    }

    /// Scrolls history so the selected match sits a third of the way down, unless it is
    /// already in view, and redraws its highlight.
    func revealSelectedMatch() {
        defer { contentChanged() }
        guard let row = terminalSearch?.selectedRow, let terminal = boundTerminal else { return }
        let bar = terminal.scrollbar
        let top = Int(clamping: bar.offset)
        let visible = Int(clamping: bar.length)
        guard row < top || row >= top + visible else { return }
        scrollHistory(toRow: row - visible / 3)
    }
}
