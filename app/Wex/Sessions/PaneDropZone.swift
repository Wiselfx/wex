import CoreGraphics

/// Where a dragged pane lands on another: the center swaps the two, an edge puts the
/// dragged pane beside the target on that side.
enum PaneDropZone: Hashable {
    case swap, left, right, top, bottom

    /// Edges take the outer quarter of each side.
    init(location: CGPoint, in size: CGSize) {
        guard size.width > 0, size.height > 0 else {
            self = .swap
            return
        }
        let x = location.x / size.width
        let y = location.y / size.height
        let edges: [(PaneDropZone, CGFloat)] = [(.left, x), (.right, 1 - x), (.top, y), (.bottom, 1 - y)]
        let nearest = edges.min { $0.1 < $1.1 }!
        self = nearest.1 < 0.25 ? nearest.0 : .swap
    }

    /// The part of the target the dropped pane would take.
    func highlight(in size: CGSize) -> CGRect {
        let full = CGRect(origin: .zero, size: size)
        switch self {
        case .swap: return full
        case .left: return CGRect(x: 0, y: 0, width: size.width / 2, height: size.height)
        case .right: return CGRect(x: size.width / 2, y: 0, width: size.width / 2, height: size.height)
        case .top: return CGRect(x: 0, y: 0, width: size.width, height: size.height / 2)
        case .bottom: return CGRect(x: 0, y: size.height / 2, width: size.width, height: size.height / 2)
        }
    }
}
