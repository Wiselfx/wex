import Ghostty
import UIKit
import WexClient
import WexProtocol

/// Draws a block mirror's terminal and turns key presses into input.
///
/// A display link drives frames: restore a little history, capture changed rows from the
/// terminal (respecting synchronized-output holds), and redraw only when something changed.
final class TerminalUIView: UIView, UIKeyInput {
    var mirror: BlockMirror?
    var onText: ((String) -> Void)?
    var onBytes: (([UInt8]) -> Void)?
    var onGridSize: ((TerminalSize) -> Void)?

    private let painter = CellPainter(font: TerminalFont(size: 13))
    private var renderState: RenderState?
    private weak var boundTerminal: Terminal?
    private var rows: [RenderRow] = []
    private var colors: RenderColors?
    private var cursor: RenderCursor?
    private var holdPolicy = RenderHoldPolicy()
    private var displayLink: CADisplayLink?
    private var lastGrid: TerminalSize?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = true
        contentMode = .redraw
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(focus)))
        isAccessibilityElement = true
        accessibilityLabel = String(localized: "Terminal")
        accessibilityTraits = .allowsDirectInteraction
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Lifecycle

    override func didMoveToWindow() {
        super.didMoveToWindow()
        displayLink?.invalidate()
        displayLink = nil
        guard window != nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        displayLink = link
        becomeFirstResponder()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let font = painter.font
        let scale = traitCollection.displayScale
        let grid = TerminalSize(
            cols: UInt16(clamping: Int(bounds.width / font.cellWidth)),
            rows: UInt16(clamping: Int(bounds.height / font.cellHeight)),
            cellWidthPx: UInt32(font.cellWidth * scale),
            cellHeightPx: UInt32(font.cellHeight * scale)
        )
        guard grid != lastGrid, grid.cols > 0, grid.rows > 0 else { return }
        lastGrid = grid
        onGridSize?(grid)
    }

    // MARK: Frames

    @objc private func tick() {
        guard let mirror else { return }
        _ = try? mirror.restoreHistory(maxSteps: 2)
        guard let terminal = mirror.terminal else { return }
        if terminal !== boundTerminal { bind(terminal) }
        guard holdPolicy.shouldUpdate(at: .now) else { return }
        capture(from: terminal)
    }

    private func bind(_ terminal: Terminal) {
        boundTerminal = terminal
        renderState = try? RenderState()
        rows = []
        holdPolicy = RenderHoldPolicy()
        terminal.onRenderHold = { [weak self, weak terminal] held in
            MainActor.assumeIsolated {
                guard let self, let terminal else { return }
                // At the start of a hold the terminal holds exactly the frame to keep showing.
                if self.holdPolicy.holdChanged(held, at: .now) { self.capture(from: terminal) }
            }
        }
    }

    private func capture(from terminal: Terminal) {
        guard let renderState, let dirty = try? renderState.update(from: terminal), dirty != .clean else { return }
        if dirty == .full || rows.count != renderState.rows {
            rows = renderState.rows(onlyDirty: false)
        } else {
            for row in renderState.rows(onlyDirty: true) where rows.indices.contains(row.y) {
                rows[row.y] = row
            }
        }
        colors = renderState.colors
        cursor = renderState.cursor
        renderState.markClean()
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        guard let colors, let cursor else {
            context.setFillColor(UIColor.black.cgColor)
            context.fill(bounds)
            return
        }
        painter.draw(rows: rows, colors: colors, cursor: cursor, in: context)
    }

    // MARK: Input

    @objc private func focus() {
        becomeFirstResponder()
    }

    override var canBecomeFirstResponder: Bool { true }
    var hasText: Bool { true }

    func insertText(_ text: String) {
        onText?(text)
    }

    func deleteBackward() {
        onBytes?(InputEncoder.key(.backspace))
    }

    var autocorrectionType: UITextAutocorrectionType = .no
    var autocapitalizationType: UITextAutocapitalizationType = .none
    var spellCheckingType: UITextSpellCheckingType = .no
    var smartQuotesType: UITextSmartQuotesType = .no
    var smartDashesType: UITextSmartDashesType = .no
    var smartInsertDeleteType: UITextSmartInsertDeleteType = .no
    var keyboardAppearance: UIKeyboardAppearance = .dark
    var inlinePredictionType: UITextInlinePredictionType = .no

    /// Hardware keyboards: special keys and Control combinations.
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var unhandled = Set<UIPress>()
        for press in presses {
            guard let key = press.key, let bytes = bytes(for: key) else {
                unhandled.insert(press)
                continue
            }
            onBytes?(bytes)
        }
        if !unhandled.isEmpty {
            super.pressesBegan(unhandled, with: event)
        }
    }

    private func bytes(for key: UIKey) -> [UInt8]? {
        switch key.keyCode {
        case .keyboardUpArrow: return InputEncoder.key(.up)
        case .keyboardDownArrow: return InputEncoder.key(.down)
        case .keyboardLeftArrow: return InputEncoder.key(.left)
        case .keyboardRightArrow: return InputEncoder.key(.right)
        case .keyboardEscape: return InputEncoder.key(.escape)
        case .keyboardHome: return InputEncoder.key(.home)
        case .keyboardEnd: return InputEncoder.key(.end)
        case .keyboardPageUp: return InputEncoder.key(.pageUp)
        case .keyboardPageDown: return InputEncoder.key(.pageDown)
        default: break
        }
        if key.modifierFlags.contains(.control) {
            return InputEncoder.control(key.charactersIgnoringModifiers.lowercased())
        }
        return nil
    }
}
