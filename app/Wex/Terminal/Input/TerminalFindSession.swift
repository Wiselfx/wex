import Ghostty
import UIKit

/// The find navigator's session for one ``TerminalUIView``. A query searches in bounded
/// steps across run loop turns, so long histories never stall typing or drawing; the
/// newest match is highlighted first, and "next" walks up into history.
final class TerminalFindSession: UIFindSession {
    private weak var view: TerminalUIView?
    private var count = 0
    private var index: Int?
    private var running: Task<Void, Never>?

    init(view: TerminalUIView) {
        self.view = view
        super.init()
    }

    override var resultCount: Int { count }

    override var highlightedResultIndex: Int { index ?? NSNotFound }

    override var supportsReplacement: Bool { false }

    override func performSearch(query: String, options: UITextSearchOptions?) {
        running?.cancel()
        guard let view, let search = view.search() else { return }
        search.needle = query
        count = 0
        index = nil
        guard !query.isEmpty else {
            view.mirror?.terminal?.clearSelection()
            view.contentChanged()
            view.finder.updateResultCount()
            return
        }
        running = Task { @MainActor [weak self] in
            while !search.advance() {
                await Task.yield()
                if Task.isCancelled { return }
            }
            guard let self, let view = self.view else { return }
            self.count = search.total
            if self.count > 0 {
                search.select(.older)
                self.index = search.selectedIndex
                view.revealSelectedMatch()
            }
            view.finder.updateResultCount()
        }
    }

    override func highlightNextResult(in direction: UITextStorageDirection) {
        guard let view, let search = view.terminalSearch, count > 0 else { return }
        // Matches run newest first; forward in the navigator means up into history.
        search.select(direction == .forward ? .older : .newer)
        index = search.selectedIndex
        view.revealSelectedMatch()
        view.finder.updateResultCount()
    }

    override func invalidateFoundResults() {
        running?.cancel()
        count = 0
        index = nil
        view?.terminalSearch?.needle = ""
        view?.mirror?.terminal?.clearSelection()
        view?.contentChanged()
    }
}
