import UIKit

/// Scroll physics for the terminal: a transparent, empty `UIScrollView` over it, for the
/// system's tracking, deceleration and indicator. No bounce: a fling stops at the ends of
/// history, and the live bottom never rubber-bands under arriving output. The terminal view
/// reads it once per frame.
///
/// - History mode: content height maps history rows to points; the offset is the viewport
///   position (``position(cellHeight:)``).
/// - Wheel mode (full-screen programs, mouse tracking): an effectively endless content,
///   read as deltas (``takeLines(cellHeight:)``) and recentered while idle.
final class ScrollSurface: UIScrollView, UIScrollViewDelegate {
    enum Mode {
        case history
        case wheel
    }

    /// Called on every offset change (the terminal view wakes its display link).
    var onScroll: (() -> Void)?
    private(set) var mode: Mode = .history
    private var wheelAnchor: CGFloat = 0
    private var wheelRemainder: CGFloat = 0
    /// History row height, for resting on whole rows.
    private var rowHeight: CGFloat = 0
    /// When a fling last moved the content.
    private var lastFlingFrame: CFTimeInterval = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        delegate = self
        bounces = false
        showsHorizontalScrollIndicator = false
        scrollsToTop = false
        contentInsetAdjustmentBehavior = .never
        indicatorStyle = .white
        accessibilityElementsHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// A finger or a fling is moving the content.
    var isMoving: Bool { isTracking || isDecelerating }

    /// A fling is moving the content, or was a moment ago: a touch now stops it. (Whether
    /// the scroll view has already ended deceleration when a new touch's recognizers
    /// see it depends on delivery order; the last fling frame does not.)
    var isFlinging: Bool {
        isDecelerating || CACurrentMediaTime() - lastFlingFrame < 0.05
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if isDecelerating { lastFlingFrame = CACurrentMediaTime() }
        onScroll?()
    }

    /// History comes to rest on a whole row: the fling's own deceleration ends there, so no
    /// row is left cut off at the top and no settle step follows.
    func scrollViewWillEndDragging(
        _ scrollView: UIScrollView, withVelocity velocity: CGPoint,
        targetContentOffset target: UnsafeMutablePointer<CGPoint>
    ) {
        guard mode == .history, rowHeight > 0 else { return }
        let maxY = max(contentSize.height - bounds.height, 0)
        let y = target.pointee.y
        guard y > 0, y < maxY else { return }
        target.pointee.y = min((y / rowHeight).rounded() * rowHeight, maxY)
    }

    // MARK: History

    /// Sizes the content for viewport tops `0 ... maxTop`. With `top`, moves there and ends
    /// any deceleration.
    func showHistory(maxTop: Int, cellHeight: CGFloat, moveTo top: Int?) {
        if mode != .history {
            mode = .history
            showsVerticalScrollIndicator = true
        }
        rowHeight = cellHeight
        let size = CGSize(width: bounds.width, height: CGFloat(max(maxTop, 0)) * cellHeight + bounds.height)
        if contentSize != size { contentSize = size }
        if let top {
            setContentOffset(CGPoint(x: 0, y: CGFloat(top) * cellHeight), animated: false)
        }
    }

    /// Moves the content by `rows` without ending a drag or fling: the terminal's rows were
    /// renumbered (history trimmed, text reflowed) under a moving finger.
    func shift(rows: Int, cellHeight: CGFloat) {
        guard rows != 0 else { return }
        contentOffset.y += CGFloat(rows) * cellHeight
    }

    /// Fractional viewport top row.
    func position(cellHeight: CGFloat) -> Double {
        Double(contentOffset.y / cellHeight)
    }

    // MARK: Wheel

    func showWheel() {
        let size = CGSize(width: bounds.width, height: max(bounds.height, 1) * 400)
        guard mode != .wheel || contentSize != size else { return }
        mode = .wheel
        showsVerticalScrollIndicator = false
        contentSize = size
        wheelRemainder = 0
        recenter(force: true)
    }

    /// Whole lines scrolled since the last call (negative: up), keeping the remainder.
    func takeLines(cellHeight: CGFloat) -> Int {
        wheelRemainder += contentOffset.y - wheelAnchor
        wheelAnchor = contentOffset.y
        let lines = Int(wheelRemainder / cellHeight)
        wheelRemainder -= CGFloat(lines) * cellHeight
        if !isMoving { recenter(force: false) }
        return lines
    }

    private func recenter(force: Bool) {
        let middle = ((contentSize.height - bounds.height) / 2).rounded()
        guard force || abs(contentOffset.y - middle) > bounds.height * 50 else { return }
        contentOffset = CGPoint(x: 0, y: middle)
        wheelAnchor = middle
    }
}
