import SwiftUI
import UniformTypeIdentifiers
import WexProtocol

/// Accepts a pane dragged by its header (its block ID as text) and tracks the zone under
/// the pointer for the highlight.
struct PaneDropDelegate: DropDelegate {
    let target: BlockID
    let size: CGSize
    @Binding var zone: PaneDropZone?
    let drop: @MainActor (BlockID, PaneDropZone) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: [.plainText])
    }

    func dropEntered(info: DropInfo) {
        zone = PaneDropZone(location: info.location, in: size)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let next = PaneDropZone(location: info.location, in: size)
        if next != zone { zone = next }
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        zone = nil
    }

    func performDrop(info: DropInfo) -> Bool {
        let landed = PaneDropZone(location: info.location, in: size)
        zone = nil
        guard let provider = info.itemProviders(for: [.plainText]).first else { return false }
        let target = target
        let drop = drop
        _ = provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let raw = object as? NSString, let block = BlockID(raw as String), block != target else { return }
            Task { @MainActor in drop(block, landed) }
        }
        return true
    }
}
