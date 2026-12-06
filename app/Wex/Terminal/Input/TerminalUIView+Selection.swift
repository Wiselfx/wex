import Ghostty
import UIKit

/// Touch selection and links.
///
/// Long-press selects a word and dragging on extends it; afterwards a handle at each end
/// moves that end. The system loupe magnifies the text under the finger while dragging.
/// The edit menu offers Copy and Paste (⌘C and ⌘V on a hardware keyboard reach the same
/// actions); a copy flashes the copied cells. A tap on a link (OSC 8 hyperlink, or a URL in
/// the text) offers Open and Copy; on a file (`file://` hyperlink, or a path in the text),
/// Quick Look and Copy Path. The selection lives in the mirrored terminal, which keeps
/// it on its text as output scrolls.
extension TerminalUIView: @MainActor UIEditMenuInteractionDelegate {
    @objc func selectText(_ gesture: UILongPressGestureRecognizer) {
        guard let terminal = mirror?.terminal else { return }
        let location = gesture.location(in: self)
        let cell = cell(at: location)
        switch gesture.state {
        case .began:
            editMenu.dismissMenu()
            if !terminal.selectWord(at: cell) { terminal.select(from: cell, to: cell) }
            selectionAnchor = terminal.selectionBounds
            loupe = UITextLoupeSession.begin(at: location, fromSelectionWidgetView: nil, in: self)
        case .changed:
            guard let start = selectionAnchor?.start, let end = selectionAnchor?.end else { return }
            // Extend away from the word first pressed, in whichever direction the finger goes.
            if (cell.row, cell.column) < (start.row, start.column) {
                terminal.select(from: cell, to: end)
            } else {
                terminal.select(from: start, to: cell)
            }
            loupe?.move(to: location, withCaretRect: cellFrame(cell), trackingCaret: false)
        case .ended:
            selectionAnchor = nil
            endLoupe()
            selectionFinished()
        default:
            selectionAnchor = nil
            endLoupe()
        }
        contentChanged()
    }

    @objc func dragHandle(_ gesture: UIPanGestureRecognizer) {
        guard let handle = gesture.view as? SelectionHandle, let terminal = mirror?.terminal else { return }
        let touch = gesture.location(in: self)
        switch gesture.state {
        case .began:
            guard let bounds = terminal.selectionBounds, let start = bounds.start, let end = bounds.end else { return }
            editMenu.dismissMenu()
            let anchor = handle.anchor
            handleDrag = SelectionHandleDrag(
                fixed: handle.edge == .start ? end : start,
                offset: CGPoint(x: anchor.x - touch.x, y: anchor.y - touch.y)
            )
            loupe = UITextLoupeSession.begin(at: anchor, fromSelectionWidgetView: handle, in: self)
        case .changed:
            guard let drag = handleDrag else { return }
            let point = CGPoint(x: touch.x + drag.offset.x, y: touch.y + drag.offset.y)
            // The anchor is on a cell edge; aim half a cell inside the selection.
            let inward = handle.edge == .start ? font.cellWidth / 2 : -font.cellWidth / 2
            terminal.select(from: drag.fixed, to: cell(at: CGPoint(x: point.x + inward, y: point.y)))
            loupe?.move(to: point, withCaretRect: CGRect(origin: point, size: .zero), trackingCaret: false)
            contentChanged()
        default:
            guard handleDrag != nil else { return }
            handleDrag = nil
            endLoupe()
            selectionFinished()
        }
    }

    /// A tap clears a selection, clicks in a program that tracks the mouse, offers a link,
    /// or brings up the keyboard. A pointer's double click selects a word, a triple click
    /// the line (across the rows the terminal wrapped it onto).
    @objc func tapped(_ gesture: UITapGestureRecognizer) {
        forgetTyped()
        if let clicks = gesture as? ClickCountTapRecognizer, clicks.isPointer, clicks.clickCount >= 2,
           let terminal = mirror?.terminal, !terminal.isMouseTracking {
            selectByClicks(clicks.clickCount, at: gesture.location(in: self), in: terminal)
            return
        }
        if let terminal = mirror?.terminal, terminal.hasSelection {
            terminal.clearSelection()
            editMenu.dismissMenu()
            contentChanged()
            return
        }
        let location = gesture.location(in: self)
        if sendClick(at: location) {
            if preferences.opensKeyboardOnTap, !isFirstResponder { becomeFirstResponder() }
            return
        }
        if let link = link(at: location) {
            if case let .app(url) = link, LinkPolicy.appLinks == .always {
                UIApplication.shared.open(url)
                return
            }
            editMenu.presentEditMenu(with: UIEditMenuConfiguration(identifier: LinkBox(link), sourcePoint: location))
            return
        }
        if preferences.opensKeyboardOnTap { becomeFirstResponder() }
    }

    private func selectByClicks(_ count: Int, at location: CGPoint, in terminal: Terminal) {
        let cell = cell(at: location)
        if count == 2 {
            terminal.selectWord(at: cell)
        } else {
            let byY = Dictionary(rows.map { ($0.y, $0) }, uniquingKeysWith: { first, _ in first })
            var first = cell.row
            while let above = byY[first - 1], above.wraps { first -= 1 }
            var last = cell.row
            while let row = byY[last], row.wraps, byY[last + 1] != nil { last += 1 }
            let columns = byY[last]?.cells.count ?? 1
            terminal.select(from: CellPoint(column: 0, row: first), to: CellPoint(column: max(columns - 1, 0), row: last))
        }
        contentChanged()
        selectionFinished()
    }

    /// A two-finger tap: a right click in a program that tracks the mouse.
    @objc func twoFingerTapped(_ gesture: UITapGestureRecognizer) {
        _ = sendClick(at: gesture.location(in: self), .right)
    }

    /// A selection gesture ended: copy if set to, and offer the edit menu.
    private func selectionFinished() {
        if preferences.copiesOnSelect, let text = mirror?.terminal?.selectedText(), !text.isEmpty {
            UIPasteboard.general.string = text
        }
        showSelectionMenu()
    }

    /// The link under `point`: the program's hyperlink, else a URL or path written in the row.
    func link(at point: CGPoint) -> LinkTarget? {
        guard let terminal = mirror?.terminal else { return nil }
        let cell = cell(at: point)
        if let text = terminal.hyperlink(at: cell) {
            return LinkTarget(text)
        }
        guard let found = LinkFinder.link(in: rows, y: cell.row, column: cell.column) else {
            return nil
        }
        return LinkTarget(found.url, isPath: found.kind == .path)
    }

    /// Shows the edit menu above the start of the selection.
    func showSelectionMenu() {
        guard let start = mirror?.terminal?.selectionBounds?.start else { return }
        let frame = cellFrame(start)
        editMenu.presentEditMenu(with: UIEditMenuConfiguration(identifier: nil, sourcePoint: CGPoint(x: frame.midX, y: frame.minY)))
    }

    func showEditMenu(at point: CGPoint) {
        editMenu.presentEditMenu(with: UIEditMenuConfiguration(identifier: nil, sourcePoint: point))
    }

    func editMenuInteraction(
        _ interaction: UIEditMenuInteraction,
        menuFor configuration: UIEditMenuConfiguration,
        suggestedActions: [UIMenuElement]
    ) -> UIMenu? {
        switch (configuration.identifier as? LinkBox)?.link {
        case let .web(url):
            return UIMenu(title: url.absoluteString, children: [
                UIAction(title: String(localized: "Open Link"), image: UIImage(systemName: "safari")) { _ in
                    UIApplication.shared.open(url)
                },
                copyLink(url),
            ])
        case let .serverLocal(port, url):
            return UIMenu(title: String(localized: "Port \(port) on the server\n\(url.absoluteString)"), children: [
                UIAction(title: String(localized: "Open Through Forward"), image: UIImage(systemName: "arrow.left.arrow.right")) { [weak self] _ in
                    self?.onOpenServerLink?(port, url)
                },
                copyLink(url),
            ])
        case let .app(url):
            guard LinkPolicy.appLinks != .never else {
                return UIMenu(title: String(localized: "Links that open other apps are turned off.\n\(url.absoluteString)"), children: [copyLink(url)])
            }
            return UIMenu(title: String(localized: "This link opens another app.\n\(url.absoluteString)"), children: [
                UIAction(title: String(localized: "Open in Other App"), image: UIImage(systemName: "arrow.up.forward.app")) { _ in
                    UIApplication.shared.open(url)
                },
                copyLink(url),
            ])
        case let .refused(text, reason):
            let why = switch reason {
            case .hiddenCharacters: String(localized: "Not opened: the link contains invisible or line-breaking characters.")
            case .notALink: String(localized: "Not opened: not a valid link.")
            case .noHost: String(localized: "Not opened: the web link has no host.")
            case .noTarget: String(localized: "Not opened: the link names nothing to open.")
            case .unsafeScheme: String(localized: "Not opened: links of this kind run or embed content.")
            }
            return UIMenu(title: why, children: [
                UIAction(title: String(localized: "Copy Text"), image: UIImage(systemName: "doc.on.doc")) { _ in
                    UIPasteboard.general.string = text
                },
            ])
        case let .file(path):
            return UIMenu(title: path, children: [
                UIAction(title: String(localized: "Quick Look"), image: UIImage(systemName: "eye")) { [weak self] _ in
                    self?.onOpenFile?(path)
                },
                UIAction(title: String(localized: "Copy Path"), image: UIImage(systemName: "doc.on.doc")) { _ in
                    UIPasteboard.general.string = path
                },
            ])
        case nil:
            break
        }
        var actions: [UIAction] = []
        if mirror?.terminal?.hasSelection == true {
            actions.append(UIAction(title: String(localized: "Copy"), image: UIImage(systemName: "doc.on.doc")) { [weak self] _ in
                self?.copySelection()
            })
        }
        if UIPasteboard.general.hasStrings || UIPasteboard.general.hasImages {
            actions.append(UIAction(title: String(localized: "Paste"), image: UIImage(systemName: "doc.on.clipboard")) { [weak self] _ in
                self?.pasteClipboard()
            })
        }
        return actions.isEmpty ? nil : UIMenu(children: actions)
    }

    private func copyLink(_ url: URL) -> UIAction {
        UIAction(title: String(localized: "Copy Link"), image: UIImage(systemName: "link")) { _ in
            UIPasteboard.general.url = url
        }
    }

    func copySelection() {
        guard let terminal = mirror?.terminal, let text = terminal.selectedText(), !text.isEmpty else { return }
        UIPasteboard.general.string = text
        flashSelection()
        terminal.clearSelection()
        contentChanged()
    }

    /// Text is pasted; an image without text is uploaded and its path typed.
    func pasteClipboard() {
        forgetTyped()
        let pasteboard = UIPasteboard.general
        if let text = pasteboard.string, !text.isEmpty {
            mirror?.terminal?.clearSelection()
            onPaste?(text)
        } else if let image = pasteboard.image {
            onPasteImage?(image)
        }
    }

    /// Puts the handles on the selection's ends, or hides them.
    func updateSelectionHandles() {
        let bounds = mirror?.terminal?.selectionBounds
        for handle in [startHandle, endHandle] {
            guard let cell = handle.edge == .start ? bounds?.start : bounds?.end else {
                handle.isHidden = true
                continue
            }
            handle.place(cell: cellFrame(cell))
            handle.isHidden = false
        }
    }

    /// Lights the selected cells and fades them out: the copy happened.
    private func flashSelection() {
        guard let bounds = mirror?.terminal?.selectionBounds, let grid else { return }
        let start = bounds.start ?? CellPoint(column: 0, row: 0)
        let end = bounds.end ?? CellPoint(column: Int(grid.cols) - 1, row: Int(grid.rows) - 1)
        guard start.row <= end.row else { return }
        let path = UIBezierPath()
        for row in start.row...end.row {
            let first = row == start.row ? start.column : 0
            let last = row == end.row ? end.column : Int(grid.cols) - 1
            guard last >= first else { continue }
            path.append(UIBezierPath(rect: cellFrame(CellPoint(column: first, row: row)).union(cellFrame(CellPoint(column: last, row: row)))))
        }
        let flash = CAShapeLayer()
        flash.path = path.cgPath
        flash.fillColor = UIColor.white.withAlphaComponent(0.45).cgColor
        flash.opacity = 0
        layer.addSublayer(flash)
        CATransaction.begin()
        CATransaction.setCompletionBlock { flash.removeFromSuperlayer() }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = 0.4
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        flash.add(fade, forKey: "fade")
        CATransaction.commit()
    }

    private func endLoupe() {
        loupe?.invalidate()
        loupe = nil
    }

    /// A viewport cell's rectangle, in points.
    func cellFrame(_ cell: CellPoint) -> CGRect {
        CGRect(
            x: gridOrigin.x + CGFloat(cell.column) * font.cellWidth,
            y: gridOrigin.y + CGFloat(cell.row) * font.cellHeight - rowShift,
            width: font.cellWidth, height: font.cellHeight
        )
    }

    func cell(at point: CGPoint) -> CellPoint {
        let columns = max(Int(grid?.cols ?? 1), 1)
        let rows = max(self.rows.count, 1)
        let x = point.x - gridOrigin.x
        let y = point.y - gridOrigin.y + rowShift
        return CellPoint(
            column: min(max(Int(x / font.cellWidth), 0), columns - 1),
            row: min(max(Int(y / font.cellHeight), 0), rows - 1)
        )
    }
}
