import SwiftUI

/// SwiftUI host for the UIKit terminal view (UIKit is needed for keyboard input).
struct TerminalView: UIViewRepresentable {
    let session: TerminalSession

    func makeUIView(context: Context) -> TerminalUIView {
        let view = TerminalUIView()
        view.mirror = session.mirror
        view.onText = { [session] in session.type($0) }
        view.onKey = { [session] in session.press($0) }
        view.onGridSize = { [session] in session.gridChanged(to: $0) }
        view.onPaste = { [session] in session.paste($0) }
        session.onActivity = { [weak view] in view?.wake() }
        return view
    }

    func updateUIView(_ view: TerminalUIView, context: Context) {}

    static func dismantleUIView(_ view: TerminalUIView, coordinator: ()) {
        view.mirror = nil
    }
}
