import Ghostty
import UIKit

/// A selection end the finger can drag: a bar one cell high at the selection's edge, with a
/// knob above the start or below the end. The view is wider than it draws, for touch.
final class SelectionHandle: UIView {
    enum Edge {
        case start
        case end
    }

    let edge: Edge
    private let bar = CALayer()
    private let knob = CALayer()
    static let knobSize: CGFloat = 10
    static let touchWidth: CGFloat = 44

    init(edge: Edge) {
        self.edge = edge
        super.init(frame: .zero)
        isHidden = true
        layer.addSublayer(bar)
        layer.addSublayer(knob)
        knob.cornerRadius = Self.knobSize / 2
        accessibilityElementsHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Places the handle on `cell`'s outer edge (left of the start cell, right of the end
    /// cell), in the superview's coordinates.
    func place(cell: CGRect) {
        let x = edge == .start ? cell.minX : cell.maxX
        let height = cell.height + Self.knobSize
        let top = edge == .start ? cell.minY - Self.knobSize : cell.minY
        frame = CGRect(x: x - Self.touchWidth / 2, y: top, width: Self.touchWidth, height: height)
        let color = tintColor.cgColor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bar.backgroundColor = color
        knob.backgroundColor = color
        let barWidth: CGFloat = 2
        let barTop = edge == .start ? Self.knobSize : 0
        bar.frame = CGRect(x: (Self.touchWidth - barWidth) / 2, y: barTop, width: barWidth, height: cell.height)
        let knobTop = edge == .start ? 0 : cell.height
        knob.frame = CGRect(x: (Self.touchWidth - Self.knobSize) / 2, y: knobTop, width: Self.knobSize, height: Self.knobSize)
        CATransaction.commit()
    }

    /// The point on the text the handle stands for: the middle of its cell edge.
    var anchor: CGPoint {
        CGPoint(x: frame.midX, y: edge == .start ? frame.minY + Self.knobSize + (frame.height - Self.knobSize) / 2 : frame.minY + (frame.height - Self.knobSize) / 2)
    }
}

/// A handle drag in progress: the selection end that stays, and the finger's offset from
/// the handle's anchor.
struct SelectionHandleDrag {
    var fixed: CellPoint
    var offset: CGPoint
}
