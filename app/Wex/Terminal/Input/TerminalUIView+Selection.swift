import Ghostty
import UIKit

/// Touch selection: long-press selects a word, dragging on extends it, and the edit menu
/// offers Copy and Paste (⌘C and ⌘V on a hardware keyboard reach the same actions). The
/// selection lives in the mirrored terminal, which keeps it on its text as output scrolls.
extension TerminalUIView: @MainActor UIEditMenuInteractionDelegate {
    @objc func selectText(_ gesture: UILongPressGestureRecognizer) {
        guard let terminal = mirror?.terminal else { return }
        let cell = cell(at: gesture.location(in: self))
        switch gesture.state {
        case .began:
            editMenu.dismissMenu()
            if !terminal.selectWord(at: cell) { terminal.select(from: cell, to: cell) }
            selectionAnchor = terminal.selectionBounds
        case .changed:
            guard let start = selectionAnchor?.start, let end = selectionAnchor?.end else { return }
            // Extend away from the word first pressed, in whichever direction the finger goes.
            if (cell.row, cell.column) < (start.row, start.column) {
                terminal.select(from: cell, to: end)
            } else {
                terminal.select(from: start, to: cell)
            }
        case .ended:
            selectionAnchor = nil
            showEditMenu(at: gesture.location(in: self))
        default:
            selectionAnchor = nil
        }
        contentChanged()
    }

    /// A tap clears a selection, or brings up the keyboard.
    @objc func tapped(_ gesture: UITapGestureRecognizer) {
        if let terminal = mirror?.terminal, terminal.hasSelection {
            terminal.clearSelection()
            editMenu.dismissMenu()
            contentChanged()
        } else {
            becomeFirstResponder()
        }
    }

    func showEditMenu(at point: CGPoint) {
        editMenu.presentEditMenu(with: UIEditMenuConfiguration(identifier: nil, sourcePoint: point))
    }

    func editMenuInteraction(
        _ interaction: UIEditMenuInteraction,
        menuFor configuration: UIEditMenuConfiguration,
        suggestedActions: [UIMenuElement]
    ) -> UIMenu? {
        var actions: [UIAction] = []
        if mirror?.terminal?.hasSelection == true {
            actions.append(UIAction(title: String(localized: "Copy"), image: UIImage(systemName: "doc.on.doc")) { [weak self] _ in
                self?.copySelection()
            })
        }
        if UIPasteboard.general.hasStrings {
            actions.append(UIAction(title: String(localized: "Paste"), image: UIImage(systemName: "doc.on.clipboard")) { [weak self] _ in
                self?.pasteClipboard()
            })
        }
        return actions.isEmpty ? nil : UIMenu(children: actions)
    }

    func copySelection() {
        guard let terminal = mirror?.terminal, let text = terminal.selectedText(), !text.isEmpty else { return }
        UIPasteboard.general.string = text
        terminal.clearSelection()
        contentChanged()
    }

    func pasteClipboard() {
        guard let text = UIPasteboard.general.string, !text.isEmpty else { return }
        mirror?.terminal?.clearSelection()
        onPaste?(text)
    }

    private func cell(at point: CGPoint) -> CellPoint {
        let columns = max(Int(grid?.cols ?? 1), 1)
        let rows = max(Int(grid?.rows ?? 1), 1)
        let x = point.x - gridOrigin.x
        let y = point.y - gridOrigin.y + rowShift
        return CellPoint(
            column: min(max(Int(x / font.cellWidth), 0), columns - 1),
            row: min(max(Int(y / font.cellHeight), 0), rows - 1)
        )
    }
}
