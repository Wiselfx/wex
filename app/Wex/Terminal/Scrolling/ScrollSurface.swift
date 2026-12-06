import Ghostty
import UIKit

/// Scrolling for the terminal: a one-finger pan (and trackpad or mouse wheel) drives a
/// ``ScrollMotion``, which the terminal view steps once per display frame at the frame's
/// target time and reads. Drawn over the terminal: only the scroll indicator. Touches pass
/// through; the pan lives on the terminal view.
///
/// - History: the motion's position is the fractional viewport top row. Momentum stops
///   dead at either end of history; at rest the view settles on a whole row.
/// - Wheel (full-screen programs, mouse tracking): motion is read as whole lines
///   (``takeLines(cellHeight:)``).
///
/// Only mostly vertical drags begin, so a horizontal swipe reaches whatever pages the
/// terminal (the pane carousel).
final class ScrollSurface: UIView {
    typealias Mode = ScrollMotion.Mode

    /// Called when the motion needs frames (the terminal view wakes its display link).
    var onScroll: (() -> Void)?
    /// Added to the terminal view by its owner.
    let panGestureRecognizer = UIPanGestureRecognizer()
    private var motion = ScrollMotion()
    private let indicator = UIView()
    /// When the indicator last had a reason to show.
    private var indicatorShownAt: CFTimeInterval = -.infinity

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        panGestureRecognizer.maximumNumberOfTouches = 1
        panGestureRecognizer.allowedScrollTypesMask = .all
        panGestureRecognizer.addTarget(self, action: #selector(panned(_:)))
        indicator.backgroundColor = UIColor.white.withAlphaComponent(0.45)
        indicator.layer.cornerRadius = Self.indicatorWidth / 2
        indicator.layer.cornerCurve = .continuous
        indicator.alpha = 0
        addSubview(indicator)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    var mode: Mode { motion.mode }
    /// A finger, fling, settle or animated move is moving the content.
    var isMoving: Bool { motion.isMoving }
    var isTracking: Bool { motion.isTracking }
    /// A fling is moving the content, or was a moment ago: a touch now only stops it.
    var isFlinging: Bool { motion.isFlinging(at: CACurrentMediaTime()) }

    /// Whether a drag should begin: mostly vertical.
    func shouldBegin(_ gesture: UIPanGestureRecognizer) -> Bool {
        let velocity = gesture.velocity(in: gesture.view)
        return abs(velocity.y) >= abs(velocity.x)
    }

    /// A finger came down: a fling, settle or animated move stops where it is.
    func touchDown() {
        motion.touchDown()
        onScroll?()
    }

    /// Advances the motion to the frame shown at `time`. Returns whether it moved.
    @discardableResult
    func step(to time: CFTimeInterval) -> Bool {
        motion.step(to: time)
    }

    @objc private func panned(_ gesture: UIPanGestureRecognizer) {
        switch gesture.state {
        case .began:
            motion.beginDrag()
            gesture.setTranslation(.zero, in: gesture.view)
        case .changed:
            motion.drag(points: gesture.translation(in: gesture.view).y)
            gesture.setTranslation(.zero, in: gesture.view)
        case .ended, .cancelled, .failed:
            let velocity = gesture.state == .ended ? gesture.velocity(in: gesture.view).y : 0
            motion.endDrag(velocity: velocity, at: CACurrentMediaTime())
        default:
            return
        }
        onScroll?()
    }

    // MARK: History

    /// History with viewport tops `0 ... maxTop`. With `top`, moves there and ends any
    /// fling.
    func showHistory(maxTop: Int, cellHeight: CGFloat, moveTo top: Int?) {
        motion.rowHeight = Double(cellHeight)
        motion.showHistory(maxTop: maxTop)
        if let top { motion.jump(to: top) }
    }

    /// Moves with rows the terminal renumbered (history trimmed, text reflowed) under a
    /// moving finger, without ending the drag or fling.
    func shift(rows: Int, cellHeight: CGFloat) {
        motion.shift(rows: rows)
    }

    /// Fractional viewport top row.
    func position(cellHeight: CGFloat) -> Double {
        motion.position
    }

    /// Moves to `row` over a short ease.
    func scroll(toRow row: Int) {
        motion.animate(to: row)
        onScroll?()
    }

    // MARK: Wheel

    func showWheel() {
        motion.showWheel()
        hideIndicator()
    }

    /// Whole lines moved since the last call (negative: up), keeping the remainder.
    func takeLines(cellHeight: CGFloat) -> Int {
        motion.rowHeight = Double(cellHeight)
        return motion.takeLines()
    }

    // MARK: Indicator

    private static let indicatorWidth: CGFloat = 3
    private static let indicatorInset: CGFloat = 3
    private static let indicatorMinimumHeight: CGFloat = 36
    /// How long the indicator stays after motion ends.
    private static let indicatorLinger: CFTimeInterval = 0.6

    /// The indicator still needs frames to fade on time.
    var isIndicatorShowing: Bool {
        CACurrentMediaTime() - indicatorShownAt < Self.indicatorLinger
    }

    /// Places the indicator for a viewport of `count` rows; shows it while history moves,
    /// fades it after.
    func updateIndicator(count: Int) {
        let maxTop = motion.maxTop
        guard motion.mode == .history, maxTop > 0 else { return hideIndicator() }
        if motion.isMoving { indicatorShownAt = CACurrentMediaTime() }
        let track = bounds.height - 2 * Self.indicatorInset
        let fraction = Double(count) / (maxTop + Double(count))
        let height = min(max(track * fraction, Self.indicatorMinimumHeight), track)
        let y = Self.indicatorInset + (track - height) * min(max(motion.position / maxTop, 0), 1)
        indicator.frame = CGRect(
            x: bounds.width - Self.indicatorWidth - Self.indicatorInset, y: y,
            width: Self.indicatorWidth, height: height
        )
        let alpha: CGFloat = isIndicatorShowing ? 1 : 0
        guard indicator.alpha != alpha else { return }
        UIView.animate(withDuration: alpha > 0 ? 0.1 : 0.3) { self.indicator.alpha = alpha }
    }

    private func hideIndicator() {
        guard indicator.alpha != 0 else { return }
        UIView.animate(withDuration: 0.2) { self.indicator.alpha = 0 }
    }
}
