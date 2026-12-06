import Ghostty
import SwiftUI

/// SwiftUI host for the UIKit terminal (UIKit is needed for keyboard input and the
/// keyboard layout guide).
struct TerminalView: UIViewRepresentable {
    let session: TerminalSession
    let settings: TerminalSettings
    var bottomInset: CGFloat = 0
    let theme: TerminalTheme
    /// Takes keyboard focus on appearing; off for canvas panes beside the focused one.
    var takesFocus = true

    func makeUIView(context: Context) -> TerminalContainerView {
        let container = TerminalContainerView()
        let view = container.terminal
        view.mirror = session.mirror
        view.takesFocusOnAppear = takesFocus
        view.onTouchDown = { [session] in session.onTouched?() }
        view.onText = { [session] in session.type($0) }
        view.onKey = { [session] in session.press($0) }
        view.onGridSize = { [session] in session.gridChanged(to: $0) }
        view.onPaste = { [session] in session.pasteClipboard($0) }
        view.onPasteImage = { [session] in session.insertImage($0) }
        view.onOpenFile = { [session] in session.openFile($0) }
        view.onOpenServerLink = { [session] in session.openServerLink(port: $0, url: $1) }
        view.onInput = { [session] in session.send(input: $0) }
        view.font = settings.font
        view.preferences = settings.preferences
        view.theme = theme
        container.backgroundColor = UIColor(theme.background)
        session.showKeyboard = { [weak view] in _ = view?.becomeFirstResponder() }
        session.hasKeyboard = { [weak view] in view?.isFirstResponder ?? false }
        session.perform = { [weak view] in view?.perform($0) }
        session.forgetTyped = { [weak view] in view?.forgetTyped() }
        view.onKeyboardShown = { [session] in session.wantsKeyboard = true }
        view.onSwitchBlock = { [session] in session.onSwitchBlock?($0) }
        view.onShowPalette = { [session] in session.onShowPalette?() }
        view.onReopenClosed = { [session] in session.onReopenClosed?() }
        view.onListCommand = { [session] in session.onListCommand?($0) }
        view.onLayoutCommand = { [session] in session.onLayoutCommand?($0) }
        view.onFontSize = { [settings] in settings.fontSize = $0 }
        session.observeActivity(view) { [weak view] in
            guard let view else { return false }
            view.outputChanged()
            return true
        }
        // Deferred: the view can report while SwiftUI updates it.
        view.onScrolledBack = { [session] value in Task { @MainActor in session.isScrolledBack = value } }
        view.onEdgeBackground = { [session] color in Task { @MainActor in session.edgeBackground = color } }
        session.scrollToLive = { [weak view] in view?.scrollToLive() }
        container.installKeyBar(KeyBar(session: session, settings: settings) { [weak view, session] in
            session.wantsKeyboard = false
            _ = view?.resignFirstResponder()
        })
        return container
    }

    func updateUIView(_ container: TerminalContainerView, context: Context) {
        container.terminal.takesFocusOnAppear = takesFocus
        container.terminal.font = settings.font
        container.terminal.preferences = settings.preferences
        container.bottomInset = bottomInset
        container.terminal.theme = theme
        container.backgroundColor = UIColor(theme.background)
    }

    static func dismantleUIView(_ container: TerminalContainerView, coordinator: ()) {
        container.terminal.mirror = nil
    }
}
