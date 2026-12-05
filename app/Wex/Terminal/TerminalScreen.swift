import SwiftUI
import UIKit
import WexProtocol

/// The terminal of one block, switchable to the server's other blocks: title menu, two-finger
/// swipe, ⌘[ ⌘] and ⌘1 to ⌘9. Pages slide in the direction of travel.
struct TerminalScreen: View {
    private let server: ServerSession
    @State private var blockID: BlockID
    @State private var forward = true
    @State private var opensKeyboard = false
    private let initial: BlockInfo

    init(server: ServerSession, block: BlockInfo) {
        self.server = server
        initial = block
        _blockID = State(initialValue: block.id)
    }

    var body: some View {
        ZStack {
            TerminalPage(server: server, block: block, opensKeyboard: opensKeyboard) { request, hadKeyboard in
                switchBlock(request, keepingKeyboard: hadKeyboard)
            }
            .id(blockID)
            .transition(.asymmetric(
                insertion: .move(edge: forward ? .trailing : .leading),
                removal: .move(edge: forward ? .leading : .trailing)
            ))
        }
        .clipped()
        .toolbarTitleMenu {
            if server.blocks.count > 1 {
                Picker("Terminal", selection: selection) {
                    ForEach(server.blocks) { block in
                        Text(Self.name(of: block)).tag(block.id)
                    }
                }
                .pickerStyle(.inline)
            }
        }
    }

    private var block: BlockInfo {
        server.blocks.first { $0.id == blockID } ?? initial
    }

    private var selection: Binding<BlockID> {
        Binding { blockID } set: { show($0, keepingKeyboard: false) }
    }

    private func switchBlock(_ request: BlockSwitch, keepingKeyboard: Bool) {
        let ids = server.blocks.map(\.id)
        guard ids.count > 1 else { return }
        let target: BlockID
        switch request {
        case let .offset(step):
            let current = ids.firstIndex(of: blockID) ?? 0
            target = ids[((current + step) % ids.count + ids.count) % ids.count]
        case let .index(index):
            target = ids[min(index, ids.count - 1)]
        }
        show(target, keepingKeyboard: keepingKeyboard)
    }

    private func show(_ id: BlockID, keepingKeyboard: Bool) {
        guard id != blockID else { return }
        let ids = server.blocks.map(\.id)
        forward = (ids.firstIndex(of: id) ?? 0) > (ids.firstIndex(of: blockID) ?? 0)
        opensKeyboard = keepingKeyboard
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(.smooth(duration: 0.3)) { blockID = id }
    }

    private static func name(of block: BlockInfo) -> String {
        block.displayName.isEmpty ? String(localized: "Terminal") : block.displayName
    }
}
