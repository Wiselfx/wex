import SwiftUI

/// SwiftUI host for the UIKit terminal (UIKit is needed for keyboard input and the
/// keyboard layout guide).
struct TerminalView: UIViewRepresentable {
    let session: TerminalSession
    let settings: TerminalSettings

    func makeUIView(context: Context) -> TerminalContainerView {
        let container = TerminalContainerView()
        let view = container.terminal
        view.mirror = session.mirror
        view.onText = { [session] in session.type($0) }
        view.onKey = { [session] in session.press($0) }
        view.onGridSize = { [session] in session.gridChanged(to: $0) }
        view.onPaste = { [session] in session.paste($0) }
        view.onInput = { [session] in session.send(input: $0) }
        view.font = settings.font
        view.onFontSize = { [settings] in settings.fontSize = $0 }
        session.onActivity = { [weak view] in view?.contentChanged() }
        container.installKeyBar(KeyBar(session: session) { [weak view] in
            _ = view?.resignFirstResponder()
        })
        return container
    }

    func updateUIView(_ container: TerminalContainerView, context: Context) {
        container.terminal.font = settings.font
    }

    static func dismantleUIView(_ container: TerminalContainerView, coordinator: ()) {
        container.terminal.mirror = nil
    }
}
