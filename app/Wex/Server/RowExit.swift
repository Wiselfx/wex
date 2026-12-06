import SwiftUI

/// The transition of a row that leaves a list: it slides right by its own width and fades out.
/// Insertion is left to the list. Without `slides` (Reduce Motion) it only fades.
struct RowExit: Transition {
    var slides = true

    func body(content: Content, phase: TransitionPhase) -> some View {
        let leaves = switch phase {
        case .didDisappear: true
        default: false
        }
        let slides = slides
        return content
            .visualEffect { effect, proxy in
                effect.offset(x: leaves && slides ? proxy.size.width : 0)
            }
            .opacity(leaves ? 0 : 1)
    }
}
