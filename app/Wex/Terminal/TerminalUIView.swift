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
    var onKey: ((KeyPress) -> Void)?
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
    private var panRemainder: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = true
        contentMode = .redraw
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(focus)))
        addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(scrollHistory(_:))))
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

    /// Dragging down reveals older history, a row per cell height.
    @objc private func scrollHistory(_ gesture: UIPanGestureRecognizer) {
        guard let terminal = mirror?.terminal else { return }
        if gesture.state == .began { panRemainder = 0 }
        panRemainder += gesture.translation(in: self).y
        gesture.setTranslation(.zero, in: self)
        let rows = Int(panRemainder / painter.font.cellHeight)
        guard rows != 0 else { return }
        panRemainder -= CGFloat(rows) * painter.font.cellHeight
        terminal.scrollViewport(.rows(-rows))
    }


    override var canBecomeFirstResponder: Bool { true }
    var hasText: Bool { true }

    func insertText(_ text: String) {
        onText?(text)
    }

    func deleteBackward() {
        onKey?(KeyPress(key: .backspace))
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
            guard let key = press.key, let keyPress = keyPress(for: key) else {
                unhandled.insert(press)
                continue
            }
            onKey?(keyPress)
        }
        if !unhandled.isEmpty {
            super.pressesBegan(unhandled, with: event)
        }
    }

    /// Special keys and modified keys; plain typing goes through `insertText` instead.
    private func keyPress(for key: UIKey) -> KeyPress? {
        var modifiers: KeyModifiers = []
        if key.modifierFlags.contains(.shift) { modifiers.insert(.shift) }
        if key.modifierFlags.contains(.control) { modifiers.insert(.control) }
        if key.modifierFlags.contains(.alternate) { modifiers.insert(.alt) }
        let special: KeyCode? = switch key.keyCode {
        case .keyboardUpArrow: .up
        case .keyboardDownArrow: .down
        case .keyboardLeftArrow: .left
        case .keyboardRightArrow: .right
        case .keyboardEscape: .escape
        case .keyboardHome: .home
        case .keyboardEnd: .end
        case .keyboardPageUp: .pageUp
        case .keyboardPageDown: .pageDown
        case .keyboardDeleteForward: .delete
        case .keyboardTab: .tab
        case .keyboardReturnOrEnter: .enter
        case .keyboardDeleteOrBackspace: .backspace
        default: nil
        }
        if let special {
            let text = switch special {
            case .tab: "\t"
            case .enter: "\r"
            default: ""
            }
            return KeyPress(key: special, modifiers: modifiers, text: text)
        }
        // Command shortcuts belong to the system (copy, paste, ...).
        guard !modifiers.isDisjoint(with: [.control, .alt]) else { return nil }
        let base = key.charactersIgnoringModifiers.lowercased()
        let code: KeyCode = switch base {
        case "a"..."z" where base.count == 1: .letter(Character(base))
        case "0"..."9" where base.count == 1: .digit(UInt8(base) ?? 0)
        case " ": .space
        default: .unidentified
        }
        return KeyPress(key: code, modifiers: modifiers, text: key.characters, unshifted: base.unicodeScalars.first)
    }
}
