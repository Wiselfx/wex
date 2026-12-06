import SwiftUI
import WexProtocol

/// The title's menu: the session's windows (the shown one checked), the shown window's
/// panes when it has several, New Window, and every session's windows.
struct TerminalTitleMenu: View {
    let block: BlockInfo
    let title: String
    let subtitle: String
    /// The shown block's session and window; nil when detached.
    let place: (session: SessionView, window: WindowView)?
    /// Detached blocks, listed instead of windows when the block is detached.
    let detached: [BlockInfo]
    let name: (BlockID) -> String
    let act: (TerminalTitleAction) -> Void

    var body: some View {
        Menu {
            if let place {
                Section(place.session.label) {
                    ForEach(place.session.windows) { window in
                        Toggle(isOn: shown(window)) {
                            Label(window.label, systemImage: window.layout.blocks.count > 1 ? "rectangle.split.2x1" : "rectangle")
                        }
                    }
                }
                if place.window.layout.blocks.count > 1 {
                    Section("Panes") {
                        ForEach(Array(place.window.layout.blocks.enumerated()), id: \.element) { index, id in
                            Toggle(isOn: shown(id)) {
                                Text("\(index + 1). \(name(id))")
                            }
                        }
                    }
                }
            } else if detached.count > 1 {
                Section("Terminals") {
                    ForEach(detached) { item in
                        Toggle(isOn: shown(item.id)) { Text(name(item.id)) }
                    }
                }
            }
            Section {
                Button(place == nil ? "New Terminal" : "New Window", systemImage: "plus") { act(.newWindow) }
                Button("All Windows…", systemImage: "square.grid.2x2") { act(.overview) }
            }
        } label: {
            TerminalTitleLabel(block: block, title: title, subtitle: subtitle)
        }
        .menuOrder(.fixed)
        .buttonStyle(.plain)
    }

    private func shown(_ window: WindowView) -> Binding<Bool> {
        Binding { window.id == place?.window.id } set: { if $0 { act(.show(window.focusedBlock)) } }
    }

    private func shown(_ id: BlockID) -> Binding<Bool> {
        Binding { id == block.id } set: { if $0 { act(.show(id)) } }
    }
}
