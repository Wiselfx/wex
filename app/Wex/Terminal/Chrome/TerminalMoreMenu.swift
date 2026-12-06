import SwiftUI

/// The terminal screen's one menu, in the order of reach: panes, windows, input, Settings,
/// then the session. A detached terminal has no panes, windows or session.
struct TerminalMoreMenu: View {
    /// The block is in a session window.
    let inWindow: Bool
    let paneCount: Int
    let windowIndex: Int
    let windowCount: Int
    let ports: [UInt16]
    /// Tapping the terminal doesn't open the keyboard, so the menu offers it.
    let offersKeyboard: Bool
    let act: (TerminalMenuAction) -> Void

    var body: some View {
        Menu {
            if inWindow {
                Section {
                    Menu("Split Pane", systemImage: "rectangle.split.2x1") {
                        Button("Split Right", systemImage: "rectangle.split.2x1") { act(.splitRight) }
                        Button("Split Down", systemImage: "rectangle.split.1x2") { act(.splitDown) }
                    }
                    if paneCount > 1 {
                        Button("Close Pane", systemImage: "xmark") { act(.closePane) }
                    }
                }
                Section {
                    Button("New Window", systemImage: "plus") { act(.newWindow) }
                    Button("Rename Window…", systemImage: "pencil") { act(.renameWindow) }
                    Button("Mark as Unread", systemImage: "circle.fill") { act(.markUnread) }
                    if windowCount > 1 {
                        Menu("Move Window", systemImage: "arrow.left.arrow.right") {
                            Button("Move Left", systemImage: "arrow.left") { act(.moveWindow(by: -1)) }
                                .disabled(windowIndex == 0)
                            Button("Move Right", systemImage: "arrow.right") { act(.moveWindow(by: 1)) }
                                .disabled(windowIndex >= windowCount - 1)
                        }
                    }
                    Button("Close Window", systemImage: "xmark") { act(.closeWindow) }
                }
            } else {
                Section {
                    Button("New Terminal", systemImage: "plus") { act(.newWindow) }
                    Button("Rename Terminal…", systemImage: "pencil") { act(.renameTerminal) }
                    Button("Mark as Unread", systemImage: "circle.fill") { act(.markUnread) }
                    Button("Close Terminal", systemImage: "xmark") { act(.closeTerminal) }
                }
            }
            Section {
                if offersKeyboard {
                    Button("Show Keyboard", systemImage: "keyboard") { act(.showKeyboard) }
                }
                Button("Compose", systemImage: "square.and.pencil") { act(.compose) }
                Menu("Insert", systemImage: "paperclip") {
                    Button("Photo…", systemImage: "photo") { act(.insertPhoto) }
                    Button("File…", systemImage: "doc") { act(.insertFile) }
                }
                Button("Find…", systemImage: "magnifyingglass") { act(.find) }
                if !ports.isEmpty {
                    Menu("Open Port", systemImage: "globe") {
                        ForEach(ports, id: \.self) { port in
                            Button(String(port)) { act(.openPort(port)) }
                        }
                    }
                }
            }
            Section {
                Button("Settings", systemImage: "gear") { act(.settings) }
            }
            if inWindow {
                Section {
                    Button("Rename Session…", systemImage: "pencil") { act(.renameSession) }
                    Button("Close Session…", systemImage: "xmark.square", role: .destructive) { act(.closeSession) }
                }
            }
        } label: {
            Label("More", systemImage: "ellipsis")
        }
        .menuOrder(.fixed)
    }
}
