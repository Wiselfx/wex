import Accessibility
import Ghostty
import UIKit
import WexClient
import WexProtocol

/// Shows a block mirror's terminal and takes touch and keyboard input.
///
/// A display link drives frames: restore a little history, apply scrolling, capture changed
/// rows from the terminal (respecting synchronized-output holds), and render only when
/// something changed. Rendering is Metal (`Rendering/`); this view only decides when.
/// Scrolling: a ``ScrollSurface`` supplies the physics; history moves pixel-smoothly
/// (``SmoothScroll``), full-screen programs receive wheel input. Keyboard and selection
/// handling are extensions in `Input/`.
final class TerminalUIView: UIView {
    var mirror: BlockMirror?
    var onText: ((String) -> Void)?
    var onKey: ((KeyPress) -> Void)?
    var onGridSize: ((TerminalSize) -> Void)?
    var onPaste: ((String) -> Void)?
    /// Encoded input other than keys and paste (wheel reports, alternate-scroll keys).
    var onInput: (([UInt8]) -> Void)?
    /// Shown above the software keyboard (and at the bottom with a hardware keyboard).
    var keyBar: UIView?

    /// Set by the settings and by pinching; a new font re-lays out the grid.
    var font = TerminalFont(family: .jetBrainsMono, size: 13) {
        didSet {
            guard font != oldValue else { return }
            renderer?.font = font
            smoothScroll.forget()
            // Offsets are in points of the old row height: re-place at the terminal's row.
            requestedTop = nil
            setNeedsLayout()
            render()
        }
    }
    /// Cursor, scrolling, tap and selection settings.
    var preferences = TerminalPreferences() {
        didSet {
            guard preferences != oldValue else { return }
            if preferences.minimumContrast != oldValue.minimumContrast || preferences.forcesThemePalette != oldValue.forcesThemePalette {
                contentChanged()
            }
            cursorAppearanceChanged()
            if preferences.autocorrects != oldValue.autocorrects {
                forgetTyped()
                if isFirstResponder { reloadInputViews() }
            }
        }
    }
    /// Default colors, applied to the mirrored terminal.
    var theme = TerminalTheme.wexDark {
        didSet {
            guard theme != oldValue else { return }
            boundTerminal?.apply(theme)
            contentChanged()
        }
    }
    /// A pinch ended at this font size.
    var onFontSize: ((CGFloat) -> Void)?
    /// An image pasted without text.
    var onPasteImage: ((UIImage) -> Void)?
    /// Quick Look on a file link: the path or `file://` URL as written.
    var onOpenFile: ((String) -> Void)?
    /// A link to the server's loopback: forward its port and open it.
    var onOpenServerLink: ((UInt16, URL) -> Void)?
    /// History is scrolled back more than a few rows from live output, or back at it.
    var onScrolledBack: ((Bool) -> Void)?
    /// The background along the screen's edges changed (``EdgeBackground``).
    var onEdgeBackground: ((RGB) -> Void)?
    private var edgeBackground: RGB?
    private var isScrolledBack = false
    /// The view became first responder.
    var onKeyboardShown: (() -> Void)?
    /// ⌘⇧P, ⌘K.
    var onShowPalette: (() -> Void)?
    /// ⌘⇧T.
    var onReopenClosed: (() -> Void)?
    /// ⌘⇧A, ⌘⇧F: a command for the server list.
    var onListCommand: ((ListCommand) -> Void)?
    /// Two-finger horizontal swipe, ⌘[ ⌘], ⌘1 to ⌘9.
    var onSwitchBlock: ((BlockSwitch) -> Void)?
    /// ⌘D ⌘⇧D ⌘T ⌘⇧[ ⌘⇧], ⌘⌥ arrows, ⌘⇧↩.
    var onLayoutCommand: ((LayoutCommand) -> Void)?
    /// A touch or click began anywhere on the terminal (a pane takes focus).
    var onTouchDown: (() -> Void)?
    /// Takes keyboard focus on entering a window. Off for panes beside the focused one.
    var takesFocusOnAppear = true
    private lazy var pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
    private var pinchStartSize: CGFloat?
    /// Space kept around the grid, in points. Leftover width is split evenly.
    static let padding = UIEdgeInsets(top: 2, left: 4, bottom: 0, right: 4)
    /// Top-left corner of the grid, in points.
    private(set) var gridOrigin: CGPoint = .zero
    private lazy var renderer = TerminalRenderer(font: font)
    private var renderState: RenderState?
    private(set) weak var boundTerminal: Terminal?
    private(set) var rows: [RenderRow] = []
    private var colors: RenderColors?
    private var cursor: RenderCursor?
    private var holdPolicy = RenderHoldPolicy()
    private var displayLink: CADisplayLink?
    private var lastGrid: TerminalSize?
    private let scrollSurface = ScrollSurface()
    private var smoothScroll = SmoothScroll()
    private var isFastFrames = false
    private var placement = SmoothScroll.Placement(top: 0, shift: 0, edge: nil)
    /// The viewport top this view last set; any other value means something else moved it.
    private var requestedTop: Int?
    private var lastBell: CFTimeInterval = 0
    /// See ``anchor(for:)``.
    private var anchorOffset: CGFloat = 0
    private lazy var mouseEncoder = try? MouseEncoder()
    /// Frames in a row with nothing to draw; the display link sleeps after a few.
    private var idleTicks = 0
    /// First row of the active area at the last output, see ``outputChanged()``.
    private var activeStart: Int?
    /// The touch sequence under way began by stopping a fling: it neither taps nor selects.
    private var touchStoppedFling = false
    /// Cursor blink (when the program asks for a blinking cursor): a timer, so a quiet
    /// terminal does not keep the display link running.
    private var blinkTimer: Timer?
    private var cursorBlinkOn = true
    /// The last frame stays up after a full-screen program's resize until it redraws.
    private var resizeHold = ResizeHold()
    /// The drawn cursor's glide between cells.
    private var cursorMotion = CursorMotion()
    /// History position when the cursor was last placed; scrolling snaps instead of gliding.
    private var cursorMotionTop: UInt64?

    // Selection state (see TerminalUIView+Selection.swift).
    var selectionAnchor: SelectionBounds?
    let startHandle = SelectionHandle(edge: .start)
    let endHandle = SelectionHandle(edge: .end)
    var handleDrag: SelectionHandleDrag?
    var loupe: UITextLoupeSession?
    lazy var editMenu = UIEditMenuInteraction(delegate: self)
    /// The system find navigator over history (⌘F).
    lazy var finder = UIFindInteraction(sessionDelegate: self)
    /// The search behind the find navigator, for ``boundTerminal``.
    var terminalSearch: TerminalSearch?

    // Keyboard state (see TerminalUIView+Keyboard.swift).
    var composition = Composition()
    /// Dictation is recognizing speech; an ellipsis holds the place at the cursor.
    var isAwaitingDictation = false
    /// With autocorrect: text typed on the software keyboard since the last newline, special
    /// key, tap or paste. It precedes the composition in the text input document, so the
    /// keyboard can correct the words in it.
    var typed = ""
    /// A held hardware key repeating.
    var keyRepeat: (code: UIKeyboardHIDUsage, task: Task<Void, Never>)?
    let compositionLabel = UILabel()
    weak var inputDelegate: (any UITextInputDelegate)?
    var markedTextStyle: [NSAttributedString.Key: Any]?
    lazy var tokenizer: any UITextInputTokenizer = UITextInputStringTokenizer(textInput: self)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = true
        backgroundColor = .black
        if let metalLayer {
            renderer?.configure(metalLayer)
            // No stretching while the bounds animate (keyboard); see `render()`.
            metalLayer.contentsGravity = .topLeft
        }
        addGestureRecognizer(ClickCountTapRecognizer(target: self, action: #selector(tapped(_:))))
        let twoFingerTap = UITapGestureRecognizer(target: self, action: #selector(twoFingerTapped(_:)))
        twoFingerTap.numberOfTouchesRequired = 2
        addGestureRecognizer(twoFingerTap)
        addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(selectText(_:))))
        addGestureRecognizer(pinch)
        addGestureRecognizer(TouchDownRecognizer { [weak self] in
            guard let self else { return }
            touchStoppedFling = scrollSurface.isFlinging
            scrollSurface.touchDown()
            onTouchDown?()
        })
        for direction in [UISwipeGestureRecognizer.Direction.left, .right] {
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swiped(_:)))
            swipe.direction = direction
            swipe.numberOfTouchesRequired = 2
            swipe.delegate = self
            addGestureRecognizer(swipe)
        }
        pinch.delegate = self
        addInteraction(editMenu)
        addInteraction(finder)
        // Two fingers pinch the font size; only one finger scrolls.
        scrollSurface.panGestureRecognizer.delegate = self
        addGestureRecognizer(scrollSurface.panGestureRecognizer)
        scrollSurface.onScroll = { [weak self] in self?.wake() }
        addSubview(scrollSurface)
        for handle in [startHandle, endHandle] {
            handle.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(dragHandle(_:))))
            addSubview(handle)
        }
        compositionLabel.isHidden = true
        addSubview(compositionLabel)
        isAccessibilityElement = true
        accessibilityLabel = String(localized: "Terminal")
        accessibilityTraits = .allowsDirectInteraction
        accessibilityHint = String(localized: "Shows the keyboard on tap. Scrolls history on drag.")
    }

    override class var layerClass: AnyClass { CAMetalLayer.self }

    private var metalLayer: CAMetalLayer? { layer as? CAMetalLayer }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Lifecycle

    override func didMoveToWindow() {
        super.didMoveToWindow()
        displayLink?.invalidate()
        displayLink = nil
        blinkTimer?.invalidate()
        blinkTimer = nil
        guard window != nil else { return }
        metalLayer?.contentsScale = traitCollection.displayScale
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.preferredFrameRateRange = Self.restingRate
        isFastFrames = false
        link.add(to: .main, forMode: .common)
        displayLink = link
        if takesFocusOnAppear { becomeFirstResponder() }
        cursorAppearanceChanged()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        scrollSurface.frame = bounds
        let scale = traitCollection.displayScale
        let padding = Self.padding
        let usableWidth = bounds.width - padding.left - padding.right
        let usableHeight = bounds.height - padding.top - padding.bottom
        let cols = max(Int(usableWidth / font.cellWidth), 0)
        let leftover = usableWidth - CGFloat(cols) * font.cellWidth
        gridOrigin = CGPoint(x: ((padding.left + leftover / 2) * scale).rounded() / scale, y: padding.top)
        if let metalLayer {
            metalLayer.contentsScale = scale
            let drawable = CGSize(width: bounds.width * scale, height: bounds.height * scale)
            if metalLayer.drawableSize != drawable {
                metalLayer.drawableSize = drawable
                // The resized frame shows in the same commit as the layout change (keyboard,
                // rotation, split): never a stretched or blank frame between them.
                metalLayer.presentsWithTransaction = true
                render()
                metalLayer.presentsWithTransaction = false
            }
        }
        let grid = TerminalSize(
            cols: UInt16(clamping: cols),
            rows: UInt16(clamping: max(Int(usableHeight / font.cellHeight), 0)),
            cellWidthPx: UInt32(font.cellWidth * scale),
            cellHeightPx: UInt32(font.cellHeight * scale)
        )
        guard grid != lastGrid, grid.cols > 0, grid.rows > 0 else { return }
        lastGrid = grid
        smoothScroll.forget()
        onGridSize?(grid)
    }

    // MARK: Frames

    /// Resumes frames after the display link slept (new output, input, scrolling).
    func wake() {
        idleTicks = 0
        displayLink?.isPaused = false
    }

    /// The terminal's content changed (selection, colors, find): captured edge rows are
    /// stale.
    func contentChanged() {
        smoothScroll.forget()
        wake()
    }

    /// Output arrived. It changes only the active area (the last screenful), so captured
    /// history rows stay valid for edge rows while output streams during a scroll. Rows of
    /// the active area as it was before, which may since have scrolled into history, go
    /// too. History moved by trimming shows up as an external viewport move and forgets all.
    func outputChanged() {
        guard let bar = mirror?.terminal?.scrollbar else {
            contentChanged()
            return
        }
        let active = Int(clamping: bar.total) - Int(clamping: bar.length)
        smoothScroll.forget(from: min(active, activeStart ?? active))
        activeStart = active
        wake()
    }

    /// Upward drawing shift in points (smooth scrolling, cursor anchoring), for converting
    /// touches to cells.
    var rowShift: CGFloat { CGFloat(placement.shift) * font.cellHeight + anchorOffset }

    /// The grid size last reported, if laid out.
    var grid: TerminalSize? { lastGrid }

    /// Frame pacing: full rate while history moves under a finger or fling, so the text
    /// keeps up with it; the system may lower it at rest.
    private static let restingRate = CAFrameRateRange(minimum: 30, maximum: 120, preferred: 120)
    private static let movingRate = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)

    @objc private func tick(_ link: CADisplayLink) {
        // Motion for the moment this frame appears, not the moment it is prepared.
        scrollSurface.step(to: link.targetTimestamp)
        if scrollSurface.isMoving != isFastFrames {
            isFastFrames = scrollSurface.isMoving
            displayLink?.preferredFrameRateRange = isFastFrames ? Self.movingRate : Self.restingRate
        }
        guard let mirror else { return }
        let restoring = (try? mirror.restoreHistory(maxSteps: 2)) ?? false
        guard let terminal = mirror.terminal else { return }
        if terminal !== boundTerminal { bind(terminal) }
        let moved = followScroll(terminal)
        var drew = false
        let resized = resizeHold.shouldUpdate(
            cols: terminal.cols, rows: terminal.rows, alternateScreen: terminal.isAlternateScreen,
            offset: mirror.offset, at: .now
        )
        if resized, holdPolicy.shouldUpdate(at: .now) {
            drew = capture(from: terminal)
        }
        if moved, !drew, !holdPolicy.isHolding, !resizeHold.isHolding {
            render()
            drew = true
        }
        if !drew, cursorMotion.isMoving(at: CACurrentMediaTime()) {
            render()
            drew = true
        }
        // Sleep when idle so a quiet terminal costs no battery; output and scrolling wake it.
        if drew || restoring || holdPolicy.isHolding || resizeHold.isHolding || scrollSurface.isMoving
            || scrollSurface.isIndicatorShowing {
            idleTicks = 0
        } else {
            idleTicks += 1
            if idleTicks > 10 { displayLink?.isPaused = true }
        }
    }

    private func bind(_ terminal: Terminal) {
        boundTerminal = terminal
        terminal.apply(theme)
        renderState = try? RenderState()
        rows = []
        holdPolicy = RenderHoldPolicy()
        resizeHold.reset()
        smoothScroll.forget()
        requestedTop = nil
        terminal.onBell = { [weak self] in
            MainActor.assumeIsolated { self?.ringBell() }
        }
        terminal.onRenderHold = { [weak self, weak terminal] held in
            MainActor.assumeIsolated {
                guard let self, let terminal else { return }
                // At the start of a hold the terminal holds exactly the frame to keep showing.
                if self.holdPolicy.holdChanged(held, at: .now) { self.capture(from: terminal) }
            }
        }
    }

    @discardableResult
    private func capture(from terminal: Terminal) -> Bool {
        guard let renderState, let dirty = try? renderState.update(from: terminal), dirty != .clean else { return false }
        if dirty == .full || rows.count != renderState.rows {
            rows = renderState.rows(onlyDirty: false)
        } else {
            for row in renderState.rows(onlyDirty: true) where rows.indices.contains(row.y) {
                rows[row.y] = row
            }
        }
        colors = renderState.colors
        let edge = EdgeBackground.color(of: rows, fallback: renderState.colors.background)
        if edge != edgeBackground {
            edgeBackground = edge
            onEdgeBackground?(edge)
        }
        let cursorMoved = renderState.cursor != cursor
        cursor = renderState.cursor
        if cursorMoved { restartBlink() }
        renderState.markClean()
        if !terminal.isAlternateScreen {
            smoothScroll.store(rows, top: Int(clamping: terminal.scrollbar.offset))
        }
        render()
        return true
    }

    private func render() {
        guard let shownCursor, let colors, let metalLayer, let renderer else { return }
        var cursor = shownCursor
        if cursor.blinking, !cursorBlinkOn { cursor.visible = false }
        anchorOffset = anchor(for: cursor)
        // While the bounds animate (keyboard), the frame already has the final size. Pinned
        // to the bottom edge when the cursor line is at the bottom, it rides on the keyboard;
        // otherwise it stays at the top.
        let fittingRows = Int((bounds.height - gridOrigin.y) / font.cellHeight)
        let atBottom = anchorOffset > 0 || cursor.y.map { $0 >= fittingRows - 1 } ?? false
        metalLayer.contentsGravity = atBottom ? .bottomLeft : .topLeft
        let columns = rows.first?.cells.count ?? 0
        let drawn = smoothScroll.rows(rows, placement: placement)
        // Whole device pixels: glyphs sample the atlas 1:1.
        let scale = traitCollection.displayScale
        let originX = Float((gridOrigin.x * scale).rounded())
        let originY = Float(((gridOrigin.y - rowShift) * scale).rounded())
        let cellWidth = Float((font.cellWidth * scale).rounded())
        let cellHeight = Float((font.cellHeight * scale).rounded())
        let margins = Margins(
            left: originX,
            top: max(originY, 0),
            right: max(Float(metalLayer.drawableSize.width) - originX - Float(columns) * cellWidth, 0),
            bottom: max(Float(metalLayer.drawableSize.height) - originY - Float(rows.count) * cellHeight, 0),
            extendsVertically: boundTerminal?.isAlternateScreen ?? false
        )
        renderer.draw(
            FrameLayout(
                rows: drawn, columns: columns, colors: colors, cursor: cursor,
                minimumContrast: preferences.minimumContrast, forcesThemePalette: preferences.forcesThemePalette,
                highlights: theme.highlights
            ),
            in: metalLayer, shift: SIMD2(originX, originY), margins: margins,
            cursor: cursorDrawing(for: cursor, cell: SIMD2(cellWidth, cellHeight))
        )
        updateSelectionHandles()
    }

    /// The glide (and trail) of the cursor toward its cell, in device pixels. Off with Reduce
    /// Motion; scrolling and a hidden cursor snap instead of gliding.
    private func cursorDrawing(for cursor: RenderCursor, cell: SIMD2<Float>) -> CursorDrawing {
        let style = UIAccessibility.isReduceMotionEnabled ? .off : preferences.cursorMotion
        guard style != .off, let x = cursor.x, let y = cursor.y else { return CursorDrawing() }
        let target = SIMD2(Double(x), Double(y))
        let top = boundTerminal?.scrollbar.offset
        let now = CACurrentMediaTime()
        if top != cursorMotionTop || !cursor.visible && !cursor.blinking {
            cursorMotion.snap(to: target)
            cursorMotionTop = top
        } else {
            cursorMotion.move(to: target, at: now)
        }
        let scale = SIMD2(Double(cell.x), Double(cell.y))
        let offset = SIMD2<Float>(cursorMotion.offset(at: now) * scale)
        guard style == .trail else { return CursorDrawing(offset: offset) }
        let trail = cursorMotion.trail(at: now).map { (offset: SIMD2<Float>($0.offset * scale), opacity: $0.opacity) }
        return CursorDrawing(offset: offset, trail: trail)
    }

    /// While the terminal has more rows than fit (the view just shrank, the server has not
    /// resized yet), draws its bottom instead of its top if that is where the cursor is, so
    /// the line being typed stays in view.
    private func anchor(for cursor: RenderCursor) -> CGFloat {
        let overflow = gridOrigin.y + CGFloat(rows.count) * font.cellHeight - bounds.height
        guard overflow > 0, let y = cursor.y else { return 0 }
        let cursorBottom = gridOrigin.y + CGFloat(y + 1) * font.cellHeight
        return cursorBottom > bounds.height ? overflow : 0
    }

    /// The cursor as drawn: the terminal's, with the preferences and focus applied. The
    /// system's Prefer Non-Blinking Cursor (Accessibility) stops blinking whatever is set.
    private var shownCursor: RenderCursor? {
        cursor.map {
            var shown = preferences.apply(to: $0, focused: isFirstResponder)
            if AccessibilitySettings.prefersNonBlinkingTextInsertionIndicator { shown.blinking = false }
            return shown
        }
    }

    /// Focus or preferences changed how the cursor looks.
    private func cursorAppearanceChanged() {
        restartBlink()
        render()
    }

    /// The cursor moved or changed: show it, then blink if it blinks.
    private func restartBlink() {
        cursorBlinkOn = true
        blinkTimer?.invalidate()
        blinkTimer = nil
        guard let cursor = shownCursor, cursor.blinking, cursor.visible, window != nil else { return }
        let timer = Timer(timeInterval: preferences.blinkSpeed.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.cursorBlinkOn.toggle()
                self.render()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        blinkTimer = timer
    }

    /// The bell: a tap of the haptic engine and a brief flash, at most every 0.3 s.
    private func ringBell() {
        let now = CACurrentMediaTime()
        guard now - lastBell > 0.3 else { return }
        lastBell = now
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        let flash = CALayer()
        flash.frame = bounds
        flash.backgroundColor = UIColor.white.withAlphaComponent(0.12).cgColor
        flash.opacity = 0
        layer.addSublayer(flash)
        CATransaction.begin()
        CATransaction.setCompletionBlock { flash.removeFromSuperlayer() }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = 0.25
        flash.add(fade, forKey: "fade")
        CATransaction.commit()
    }

    // MARK: Scrolling

    /// Applies the scroll surface to the terminal. History: moves the viewport to the
    /// surface's position, drawing the fraction as a shift. Full-screen programs and mouse
    /// tracking: whole lines become wheel input. Returns whether the drawing changed
    /// without the viewport changing (shift or edge row only).
    private func followScroll(_ terminal: Terminal) -> Bool {
        let previous = placement
        if terminal.isAlternateScreen || terminal.isMouseTracking {
            scrollSurface.showWheel()
            placement = SmoothScroll.Placement(top: 0, shift: 0, edge: nil)
            requestedTop = nil
            sendWheel(lines: scrollSurface.takeLines(cellHeight: font.cellHeight), to: terminal)
            reportScrolledBack(false)
            return placement != previous
        }
        let bar = terminal.scrollbar
        let count = Int(clamping: bar.length)
        let maxTop = max(Int(clamping: bar.total) - count, 0)
        let top = Int(clamping: bar.offset)
        // Moved by something else: output while following it, typing, history trimmed.
        // At rest, or back at the bottom (typing) without a finger down: jump there. While a
        // finger or fling moves history, the rows were renumbered under it: shift the surface
        // by as many rows, so the text under the finger stays put. The terminal owns the
        // row; the surface only reports where the user wants to be.
        let external = requestedTop != top
        let snap = external && (!scrollSurface.isMoving || (bar.isAtBottom && !scrollSurface.isTracking))
        let renumbered = external && !snap && !bar.isAtBottom ? requestedTop.map { top - $0 } : nil
        // Captured edge rows are numbered the old way.
        if external { smoothScroll.forget() }
        scrollSurface.showHistory(maxTop: maxTop, cellHeight: font.cellHeight, moveTo: snap ? top : nil)
        if let renumbered { scrollSurface.shift(rows: renumbered, cellHeight: font.cellHeight) }
        let position = scrollSurface.position(cellHeight: font.cellHeight)
        placement = smoothScroll.place(position: preferences.smoothScrolling ? position : position.rounded(), count: count, maxTop: maxTop)
        if placement.edge == nil, placement.shift != 0, !holdPolicy.isHolding {
            fetchEdge(for: placement, count: count, maxTop: maxTop, terminal: terminal)
            placement = smoothScroll.place(position: preferences.smoothScrolling ? position : position.rounded(), count: count, maxTop: maxTop)
        }
        if placement.top >= maxTop {
            // The bottom is "follow live output", not a pinned row.
            if !bar.isAtBottom { terminal.scrollViewport(.bottom) }
        } else if placement.top != top {
            terminal.scrollViewport(.row(UInt64(placement.top)))
        }
        requestedTop = placement.top
        scrollSurface.updateIndicator(count: count)
        reportScrolledBack(maxTop - placement.top > Self.scrolledBackRows)
        return placement != previous
    }

    /// The row a shifted placement uncovers was never in view (a jump, a fast fling): reads
    /// it from the terminal by moving the viewport one row toward it, so the strip shows
    /// text instead of background. The caller moves the viewport back; that move redraws.
    private func fetchEdge(for placement: SmoothScroll.Placement, count: Int, maxTop: Int, terminal: Terminal) {
        guard let renderState else { return }
        let top = placement.shift > 0 ? placement.top + 1 : placement.top - 1
        guard (0 ... maxTop).contains(top), top != placement.top else { return }
        terminal.scrollViewport(.row(UInt64(top)))
        if (try? renderState.update(from: terminal)) != nil {
            smoothScroll.store(renderState.rows(onlyDirty: false), top: top)
        }
        // Back where the frame expects it (the bottom follows live output); the next capture
        // sees the move and reads in full.
        terminal.scrollViewport(placement.top >= maxTop ? .bottom : .row(UInt64(placement.top)))
    }

    /// Rows above live output beyond which the view counts as scrolled back.
    private static let scrolledBackRows = 3

    private func reportScrolledBack(_ value: Bool) {
        guard value != isScrolledBack else { return }
        isScrolledBack = value
        onScrolledBack?(value)
    }

    /// Animates back to live output.
    func scrollToLive() { scrollToBottom() }

    private func sendWheel(lines: Int, to terminal: Terminal) {
        guard lines != 0, let mouseEncoder, let target = mouseTarget(scrollSurface.panGestureRecognizer.location(in: self)) else { return }
        let bytes = terminal.wheelInput(lines: lines, x: target.pixel.x, y: target.pixel.y, geometry: target.geometry, encoder: mouseEncoder)
        if let bytes, !bytes.isEmpty { onInput?(bytes) }
    }

    /// A tap as a mouse click, when the program tracks the mouse. True when sent.
    func sendClick(at location: CGPoint, _ button: MouseEncoder.Button = .left) -> Bool {
        guard let terminal = mirror?.terminal, terminal.isMouseTracking, let mouseEncoder,
              let target = mouseTarget(location)
        else { return false }
        let bytes = mouseEncoder.click(button, x: target.pixel.x, y: target.pixel.y, geometry: target.geometry, for: terminal)
        guard !bytes.isEmpty else { return false }
        onInput?(bytes)
        return true
    }

    /// Surface geometry and the grid-relative pixel position of `location`, for mouse reports.
    private func mouseTarget(_ location: CGPoint) -> (geometry: MouseGeometry, pixel: SIMD2<Float>)? {
        guard let grid = lastGrid, let metalLayer else { return nil }
        let scale = traitCollection.displayScale
        let point = CGPoint(x: max(location.x - gridOrigin.x, 0), y: max(location.y - gridOrigin.y + rowShift, 0))
        let geometry = MouseGeometry(
            screenWidth: UInt32(metalLayer.drawableSize.width),
            screenHeight: UInt32(metalLayer.drawableSize.height),
            cellWidth: grid.cellWidthPx,
            cellHeight: grid.cellHeightPx
        )
        return (geometry, SIMD2(Float(point.x * scale), Float(point.y * scale)))
    }

    /// The terminal's own gestures (tap, long press) leave touches on a selection handle to
    /// the handle.
    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        // A touch that stops a fling only stops it: no keyboard, click or selection.
        if gesture.view === self, touchStoppedFling,
           gesture is UITapGestureRecognizer || gesture is UILongPressGestureRecognizer {
            return false
        }
        if gesture === scrollSurface.panGestureRecognizer, !scrollSurface.shouldBegin(scrollSurface.panGestureRecognizer) {
            return false
        }
        if gesture.view === self, !(gesture is UIPinchGestureRecognizer) {
            let point = gesture.location(in: self)
            if [startHandle, endHandle].contains(where: { !$0.isHidden && $0.frame.contains(point) }) { return false }
        }
        return super.gestureRecognizerShouldBegin(gesture)
    }

    // MARK: Font size

    /// Pinching scales the font live, in whole points; the size is kept when the pinch ends.
    @objc private func pinched(_ gesture: UIPinchGestureRecognizer) {
        switch gesture.state {
        case .began:
            pinchStartSize = font.size
        case .changed:
            guard let start = pinchStartSize else { return }
            setFontSize((start * gesture.scale).rounded())
        case .ended:
            pinchStartSize = nil
            onFontSize?(font.size)
        default:
            pinchStartSize = nil
        }
    }

    private func setFontSize(_ size: CGFloat) {
        let size = min(max(size, TerminalFont.sizes.lowerBound), TerminalFont.sizes.upperBound)
        guard size != font.size else { return }
        font = TerminalFont(family: font.family, size: size)
        UISelectionFeedbackGenerator().selectionChanged()
    }

    override var keyCommands: [UIKeyCommand]? {
        [
            UIKeyCommand(title: String(localized: "Increase Font Size"), action: #selector(increaseFontSize), input: "+", modifierFlags: .command),
            UIKeyCommand(title: String(localized: "Increase Font Size"), action: #selector(increaseFontSize), input: "=", modifierFlags: .command, attributes: .hidden),
            UIKeyCommand(title: String(localized: "Decrease Font Size"), action: #selector(decreaseFontSize), input: "-", modifierFlags: .command),
            UIKeyCommand(title: String(localized: "Reset Font Size"), action: #selector(resetFontSize), input: "0", modifierFlags: .command),
            UIKeyCommand(title: String(localized: "Previous Terminal"), action: #selector(previousBlock), input: "[", modifierFlags: .command),
            UIKeyCommand(title: String(localized: "Next Terminal"), action: #selector(nextBlock), input: "]", modifierFlags: .command),
            UIKeyCommand(title: String(localized: "Previous Window"), action: #selector(previousWindow), input: "[", modifierFlags: [.command, .shift]),
            UIKeyCommand(title: String(localized: "Next Window"), action: #selector(nextWindow), input: "]", modifierFlags: [.command, .shift]),
            UIKeyCommand(title: String(localized: "Split Right"), action: #selector(splitRight), input: "d", modifierFlags: .command),
            UIKeyCommand(title: String(localized: "Split Down"), action: #selector(splitDown), input: "d", modifierFlags: [.command, .shift]),
            UIKeyCommand(title: String(localized: "New Window"), action: #selector(newWindow), input: "t", modifierFlags: .command),
            UIKeyCommand(title: String(localized: "Pane on the Left"), action: #selector(focusLeft), input: UIKeyCommand.inputLeftArrow, modifierFlags: [.command, .alternate]),
            UIKeyCommand(title: String(localized: "Pane on the Right"), action: #selector(focusRight), input: UIKeyCommand.inputRightArrow, modifierFlags: [.command, .alternate]),
            UIKeyCommand(title: String(localized: "Pane Above"), action: #selector(focusUp), input: UIKeyCommand.inputUpArrow, modifierFlags: [.command, .alternate]),
            UIKeyCommand(title: String(localized: "Pane Below"), action: #selector(focusDown), input: UIKeyCommand.inputDownArrow, modifierFlags: [.command, .alternate]),
            UIKeyCommand(title: String(localized: "Zoom Pane"), action: #selector(toggleZoom), input: "\r", modifierFlags: [.command, .shift]),
            UIKeyCommand(title: String(localized: "Go Back"), action: #selector(goBack), input: "[", modifierFlags: [.command, .alternate]),
            UIKeyCommand(title: String(localized: "Go Forward"), action: #selector(goForward), input: "]", modifierFlags: [.command, .alternate]),
            UIKeyCommand(title: String(localized: "Command Palette"), action: #selector(showPalette), input: "p", modifierFlags: [.command, .shift]),
            UIKeyCommand(title: String(localized: "Reopen Closed Terminal"), action: #selector(reopenClosed), input: "t", modifierFlags: [.command, .shift]),
            UIKeyCommand(title: String(localized: "Find…"), action: #selector(find(_:)), input: "f", modifierFlags: .command),
            UIKeyCommand(title: String(localized: "Toggle Activity"), action: #selector(toggleActivity), input: "a", modifierFlags: [.command, .shift]),
            UIKeyCommand(title: String(localized: "Focus Search"), action: #selector(focusSearch), input: "f", modifierFlags: [.command, .shift]),
            UIKeyCommand(title: String(localized: "Command Palette"), action: #selector(showPalette), input: "k", modifierFlags: .command, attributes: .hidden),
            UIKeyCommand(title: String(localized: "Jump to Previous Prompt"), action: #selector(previousPrompt), input: UIKeyCommand.inputUpArrow, modifierFlags: .command),
            UIKeyCommand(title: String(localized: "Jump to Next Prompt"), action: #selector(nextPrompt), input: UIKeyCommand.inputDownArrow, modifierFlags: .command),
            UIKeyCommand(title: String(localized: "Scroll Page Up"), action: #selector(pageUp), input: UIKeyCommand.inputPageUp, modifierFlags: .shift),
            UIKeyCommand(title: String(localized: "Scroll Page Down"), action: #selector(pageDown), input: UIKeyCommand.inputPageDown, modifierFlags: .shift),
            UIKeyCommand(title: String(localized: "Scroll to Top"), action: #selector(scrollToTop), input: UIKeyCommand.inputHome, modifierFlags: .command),
            UIKeyCommand(title: String(localized: "Scroll to Bottom"), action: #selector(scrollToBottom), input: UIKeyCommand.inputEnd, modifierFlags: .command),
        ] + (1...9).map { n in
            UIKeyCommand(
                title: n == 9 ? String(localized: "Last Terminal") : String(localized: "Terminal \(n)"),
                action: #selector(goToBlock(_:)), input: String(n), modifierFlags: .command
            )
        }
    }

    // MARK: Moving through history

    func perform(_ action: TerminalAction) {
        switch action {
        case .previousPrompt: jumpToPrompt(-1)
        case .nextPrompt: jumpToPrompt(1)
        case .pageUp: pageUp()
        case .pageDown: pageDown()
        case .top: scrollToTop()
        case .bottom: scrollToBottom()
        case .find: showFind()
        }
    }

    @objc private func showPalette() { onShowPalette?() }
    @objc private func reopenClosed() { onReopenClosed?() }
    @objc private func toggleActivity() { onListCommand?(.toggleActivity) }
    @objc private func focusSearch() { onListCommand?(.focusSearch) }
    @objc private func previousWindow() { onLayoutCommand?(.previousWindow) }
    @objc private func nextWindow() { onLayoutCommand?(.nextWindow) }
    @objc private func splitRight() { onLayoutCommand?(.splitRight) }
    @objc private func splitDown() { onLayoutCommand?(.splitDown) }
    @objc private func newWindow() { onLayoutCommand?(.newWindow) }
    @objc private func focusLeft() { onLayoutCommand?(.focus(.left)) }
    @objc private func focusRight() { onLayoutCommand?(.focus(.right)) }
    @objc private func focusUp() { onLayoutCommand?(.focus(.up)) }
    @objc private func focusDown() { onLayoutCommand?(.focus(.down)) }
    @objc private func toggleZoom() { onLayoutCommand?(.toggleZoom) }
    @objc private func goBack() { onLayoutCommand?(.back) }
    @objc private func goForward() { onLayoutCommand?(.forward) }
    @objc private func previousPrompt() { jumpToPrompt(-1) }
    @objc private func nextPrompt() { jumpToPrompt(1) }
    @objc private func pageUp() { scrollHistory(byRows: -pageRows) }
    @objc private func pageDown() { scrollHistory(byRows: pageRows) }

    /// A page keeps one row of overlap.
    private var pageRows: Int { max(Int(lastGrid?.rows ?? 2) - 1, 1) }
    @objc private func scrollToTop() { scrollHistory(toRow: 0) }
    @objc private func scrollToBottom() { scrollHistory(toRow: .max) }

    /// Scrolls to the previous (-1) or next (+1) shell prompt, from the shell's prompt marks
    /// (OSC 133). libghostty finds the row; the scroll surface animates there.
    func jumpToPrompt(_ delta: Int) {
        guard let terminal = boundTerminal, scrollSurface.mode == .history else { return }
        let before = terminal.scrollbar
        terminal.scrollViewport(.prompts(delta))
        let target = terminal.scrollbar
        if before.isAtBottom {
            terminal.scrollViewport(.bottom)
        } else {
            terminal.scrollViewport(.row(before.offset))
        }
        guard target.offset != before.offset else {
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            return
        }
        scrollHistory(toRow: Int(clamping: target.offset))
    }

    /// VoiceOver's three-finger swipes page through history: up shows later rows, down
    /// earlier ones.
    override func accessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
        guard scrollSurface.mode == .history else { return false }
        switch direction {
        case .up: scrollHistory(byRows: pageRows)
        case .down: scrollHistory(byRows: -pageRows)
        default: return false
        }
        return true
    }

    /// Scrolls history by whole rows, animated.
    func scrollHistory(byRows delta: Int) {
        guard let terminal = boundTerminal else { return }
        scrollHistory(toRow: Int(clamping: terminal.scrollbar.offset) + delta)
    }

    /// Scrolls history so `row` is the top row, animated; `.max` is the live bottom.
    func scrollHistory(toRow row: Int) {
        guard let terminal = boundTerminal, scrollSurface.mode == .history else { return }
        let bar = terminal.scrollbar
        let maxTop = max(Int(clamping: bar.total) - Int(clamping: bar.length), 0)
        let top = min(max(row, 0), maxTop)
        scrollSurface.scroll(toRow: top)
        wake()
    }

    // MARK: Switching blocks

    @objc private func previousBlock() { onSwitchBlock?(.offset(-1)) }
    @objc private func nextBlock() { onSwitchBlock?(.offset(1)) }

    @objc private func goToBlock(_ command: UIKeyCommand) {
        guard let n = command.input.flatMap(Int.init) else { return }
        onSwitchBlock?(.index(n == 9 ? .max : n - 1))
    }

    /// Fingers moving left show the next block. A swipe that began as a pinch keeps the font.
    @objc private func swiped(_ gesture: UISwipeGestureRecognizer) {
        if let start = pinchStartSize {
            pinch.isEnabled = false
            pinch.isEnabled = true
            setFontSize(start)
            pinchStartSize = nil
        }
        onSwitchBlock?(.offset(gesture.direction == .left ? 1 : -1))
    }

    @objc private func increaseFontSize() { changeFontSize(to: font.size + 1) }
    @objc private func decreaseFontSize() { changeFontSize(to: font.size - 1) }
    @objc private func resetFontSize() { changeFontSize(to: Self.defaultFontSize) }

    static let defaultFontSize: CGFloat = 13

    private func changeFontSize(to size: CGFloat) {
        setFontSize(size)
        onFontSize?(font.size)
    }

    // MARK: Input

    override var canBecomeFirstResponder: Bool { true }

    @discardableResult
    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became {
            cursorAppearanceChanged()
            onKeyboardShown?()
        }
        return became
    }

    @discardableResult
    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned {
            cursorAppearanceChanged()
            stopKeyRepeat()
        }
        return resigned
    }

    override var inputAccessoryView: UIView? { keyBar }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        switch action {
        case #selector(copy(_:)): mirror?.terminal?.hasSelection ?? false
        case #selector(paste(_:)): UIPasteboard.general.hasStrings || UIPasteboard.general.hasImages
        case #selector(find(_:)), #selector(findNext(_:)), #selector(findPrevious(_:)): boundTerminal != nil
        default: false
        }
    }

    override func copy(_ sender: Any?) {
        copySelection()
    }

    override func paste(_ sender: Any?) {
        pasteClipboard()
    }

    override func find(_ sender: Any?) {
        showFind()
    }

    override func findNext(_ sender: Any?) {
        finder.findNext()
    }

    override func findPrevious(_ sender: Any?) {
        finder.findPrevious()
    }

    /// The cursor's cell, in points.
    var cursorFrame: CGRect {
        guard let x = cursor?.x, let y = cursor?.y else {
            return CGRect(origin: gridOrigin, size: CGSize(width: font.cellWidth, height: font.cellHeight))
        }
        return CGRect(
            x: gridOrigin.x + CGFloat(x) * font.cellWidth,
            y: gridOrigin.y + CGFloat(y) * font.cellHeight - rowShift,
            width: font.cellWidth, height: font.cellHeight
        )
    }

    var autocorrectionType: UITextAutocorrectionType {
        get { preferences.autocorrects ? .yes : .no }
        set {}
    }
    var autocapitalizationType: UITextAutocapitalizationType = .none
    var spellCheckingType: UITextSpellCheckingType {
        get { preferences.autocorrects ? .yes : .no }
        set {}
    }
    var smartQuotesType: UITextSmartQuotesType = .no
    var smartDashesType: UITextSmartDashesType = .no
    var smartInsertDeleteType: UITextSmartInsertDeleteType = .no
    var keyboardAppearance: UIKeyboardAppearance = .dark
    var inlinePredictionType: UITextInlinePredictionType {
        get { preferences.autocorrects ? .yes : .no }
        set {}
    }

    /// Hardware keyboards: special keys and Control combinations. Held, they repeat (letters
    /// repeat through the system's text input instead).
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        // While an input method composes, its keys (arrows, return) choose candidates.
        guard composition.isEmpty else {
            super.pressesBegan(presses, with: event)
            return
        }
        var unhandled = Set<UIPress>()
        for press in presses {
            guard let key = press.key else {
                unhandled.insert(press)
                continue
            }
            if let keyPress = keyPress(for: key) {
                sendHardware(keyPress)
                startKeyRepeat(code: key.keyCode) { [weak self] in self?.sendHardware(keyPress) }
            } else if let text = repeatingText(for: key) {
                insertText(text)
                startKeyRepeat(code: key.keyCode) { [weak self] in self?.insertText(text) }
            } else {
                unhandled.insert(press)
            }
        }
        if !unhandled.isEmpty {
            super.pressesBegan(unhandled, with: event)
        }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if let code = keyRepeat?.code, presses.contains(where: { $0.key?.keyCode == code }) { stopKeyRepeat() }
        super.pressesEnded(presses, with: event)
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        stopKeyRepeat()
        super.pressesCancelled(presses, with: event)
    }

    private func sendHardware(_ keyPress: KeyPress) {
        if keyPress.key == .backspace, keyPress.modifiers.isEmpty {
            if !typed.isEmpty { typed.removeLast() }
        } else {
            forgetTyped()
        }
        onKey?(keyPress)
    }

    /// The text of a plain text key taken here so it repeats when held (Repeat Held Letters),
    /// or nil to leave it to the system: Command shortcuts, dead keys, input methods.
    private func repeatingText(for key: UIKey) -> String? {
        guard preferences.keyRepeat.repeatsLetters,
              key.modifierFlags.isDisjoint(with: [.command, .control, .alternate]),
              !usesComposingInputMethod
        else { return nil }
        let text = key.characters
        guard text.count == 1, let scalar = text.unicodeScalars.first,
              !CharacterSet.controlCharacters.contains(scalar), scalar.properties.generalCategory != .privateUse
        else { return nil }
        return text
    }

    /// Chinese, Japanese and Korean keyboards compose text from keystrokes.
    private var usesComposingInputMethod: Bool {
        let language = textInputMode?.primaryLanguage ?? ""
        return ["zh", "ja", "ko", "yue"].contains { language.hasPrefix($0) }
    }

    private func startKeyRepeat(code: UIKeyboardHIDUsage, send: @escaping @MainActor () -> Void) {
        stopKeyRepeat()
        let timing = preferences.keyRepeat
        guard timing.isOn, code != .keyboardEscape else { return }
        let task = Task { @MainActor in
            try? await Task.sleep(for: timing.delay)
            while !Task.isCancelled {
                send()
                try? await Task.sleep(for: timing.interval)
            }
        }
        keyRepeat = (code, task)
    }

    func stopKeyRepeat() {
        keyRepeat?.task.cancel()
        keyRepeat = nil
    }
}

extension TerminalUIView: UIGestureRecognizerDelegate {
    /// Pinch and two-finger swipe both start on two fingers; whichever the motion matches wins.
    func gestureRecognizer(
        _ gesture: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        (gesture is UIPinchGestureRecognizer && other is UISwipeGestureRecognizer)
            || (gesture is UISwipeGestureRecognizer && other is UIPinchGestureRecognizer)
    }
}
