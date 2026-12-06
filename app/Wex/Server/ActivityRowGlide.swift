import SwiftUI
import WexProtocol

/// Lets a row that changes group glide to its new place: rows of one block share an identity
/// in `namespace`. Does nothing when `isActive` is false or under Reduce Motion, where rows
/// cross-fade through the list's own animation instead.
struct ActivityRowGlide: ViewModifier {
    let block: BlockID
    let namespace: Namespace.ID
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if isActive, !reduceMotion {
            content.matchedGeometryEffect(id: block, in: namespace, properties: .position, anchor: .topLeading)
        } else {
            content
        }
    }
}
