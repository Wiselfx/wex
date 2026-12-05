import GhosttyVt

/// Turns mouse events into the report bytes the program asked for (tracking mode and
/// format: X10, UTF-8, SGR, urxvt, SGR pixels), following the terminal's current modes.
/// Encode against the mirror's terminal, as with ``KeyEncoder``.
public final class MouseEncoder {
    private let encoder: OpaquePointer
    private let event: OpaquePointer
    private var buffer = [UInt8](repeating: 0, count: 64)

    public init() throws(GhosttyError) {
        var encoder: OpaquePointer?
        let encoderResult = ghostty_mouse_encoder_new(nil, &encoder)
        var event: OpaquePointer?
        let eventResult = ghostty_mouse_event_new(nil, &event)
        guard let encoder, let event else {
            if let encoder { ghostty_mouse_encoder_free(encoder) }
            if let event { ghostty_mouse_event_free(event) }
            let failure = [encoderResult, eventResult].first { $0 != GHOSTTY_SUCCESS } ?? GHOSTTY_OUT_OF_MEMORY
            throw GhosttyError(failure, "mouse_encoder_new")
        }
        self.encoder = encoder
        self.event = event
    }

    deinit {
        ghostty_mouse_event_free(event)
        ghostty_mouse_encoder_free(encoder)
    }

    /// One wheel step at pixel position (`x`, `y`): button 4 (up) or 5 (down). Empty when
    /// the program does not track the mouse.
    public func wheel(up: Bool, x: Float, y: Float, geometry: MouseGeometry, for terminal: Terminal) -> [UInt8] {
        configure(geometry, for: terminal)
        _ = ghostty_mouse_event_set_action(event, GHOSTTY_MOUSE_ACTION_PRESS)
        _ = ghostty_mouse_event_set_button(event, up ? GHOSTTY_MOUSE_BUTTON_FOUR : GHOSTTY_MOUSE_BUTTON_FIVE)
        _ = ghostty_mouse_event_set_mods(event, 0)
        _ = ghostty_mouse_event_set_position(event, GhosttyMousePosition(x: x, y: y))
        return encodeEvent()
    }

    public enum Button: Sendable {
        case left, right
    }

    /// A click at pixel position (`x`, `y`): press, then release. Empty when the program
    /// does not track the mouse.
    public func click(_ button: Button = .left, x: Float, y: Float, geometry: MouseGeometry, for terminal: Terminal) -> [UInt8] {
        configure(geometry, for: terminal)
        _ = ghostty_mouse_event_set_button(event, button == .left ? GHOSTTY_MOUSE_BUTTON_LEFT : GHOSTTY_MOUSE_BUTTON_RIGHT)
        _ = ghostty_mouse_event_set_mods(event, 0)
        _ = ghostty_mouse_event_set_position(event, GhosttyMousePosition(x: x, y: y))
        _ = ghostty_mouse_event_set_action(event, GHOSTTY_MOUSE_ACTION_PRESS)
        var pressed = true
        _ = ghostty_mouse_encoder_set(encoder, GHOSTTY_MOUSE_ENCODER_OPT_ANY_BUTTON_PRESSED, &pressed)
        let press = encodeEvent()
        _ = ghostty_mouse_event_set_action(event, GHOSTTY_MOUSE_ACTION_RELEASE)
        pressed = false
        _ = ghostty_mouse_encoder_set(encoder, GHOSTTY_MOUSE_ENCODER_OPT_ANY_BUTTON_PRESSED, &pressed)
        return press + encodeEvent()
    }

    private func configure(_ geometry: MouseGeometry, for terminal: Terminal) {
        _ = ghostty_mouse_encoder_set_from_terminal(encoder, terminal.handle)
        var size = GhosttyMouseEncoderSize()
        size.size = MemoryLayout<GhosttyMouseEncoderSize>.size
        size.screen_width = geometry.screenWidth
        size.screen_height = geometry.screenHeight
        size.cell_width = max(geometry.cellWidth, 1)
        size.cell_height = max(geometry.cellHeight, 1)
        _ = ghostty_mouse_encoder_set(encoder, GHOSTTY_MOUSE_ENCODER_OPT_SIZE, &size)
    }

    private func encodeEvent() -> [UInt8] {
        var written = 0
        var result = buffer.withUnsafeMutableBufferPointer {
            ghostty_mouse_encoder_encode(encoder, event, $0.baseAddress, $0.count, &written)
        }
        if result == GHOSTTY_OUT_OF_SPACE {
            buffer = [UInt8](repeating: 0, count: max(written, buffer.count * 2))
            result = buffer.withUnsafeMutableBufferPointer {
                ghostty_mouse_encoder_encode(encoder, event, $0.baseAddress, $0.count, &written)
            }
        }
        guard result == GHOSTTY_SUCCESS else { return [] }
        return Array(buffer.prefix(written))
    }
}
