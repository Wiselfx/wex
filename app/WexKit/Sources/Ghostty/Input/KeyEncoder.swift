import GhosttyVt

/// Turns key presses into the bytes the program in a terminal expects, following that
/// terminal's current modes (application cursor keys, Kitty keyboard flags, and so on).
///
/// Encode against the *mirror's* terminal: the server streams every mode change, so the
/// mirror knows what the program asked for.
public final class KeyEncoder {
    private let encoder: OpaquePointer
    private let event: OpaquePointer
    private var buffer = [UInt8](repeating: 0, count: 128)

    public init() throws(GhosttyError) {
        var encoder: OpaquePointer?
        let encoderResult = ghostty_key_encoder_new(nil, &encoder)
        var event: OpaquePointer?
        let eventResult = ghostty_key_event_new(nil, &event)
        guard let encoder, let event else {
            if let encoder { ghostty_key_encoder_free(encoder) }
            if let event { ghostty_key_event_free(event) }
            let failure = [encoderResult, eventResult].first { $0 != GHOSTTY_SUCCESS } ?? GHOSTTY_OUT_OF_MEMORY
            throw GhosttyError(failure, "key_encoder_new")
        }
        self.encoder = encoder
        self.event = event
    }

    deinit {
        ghostty_key_event_free(event)
        ghostty_key_encoder_free(encoder)
    }

    /// The bytes for `press`, or none if the key produces no input (e.g. a lone modifier).
    public func encode(_ press: KeyPress, for terminal: Terminal?) -> [UInt8] {
        if let terminal {
            _ = ghostty_key_encoder_set_from_terminal(encoder, terminal.handle)
        }
        _ = ghostty_key_event_set_action(event, GHOSTTY_KEY_ACTION_PRESS)
        _ = ghostty_key_event_set_key(event, press.key.ghostty)
        _ = ghostty_key_event_set_mods(event, GhosttyMods(press.modifiers.rawValue))
        _ = ghostty_key_event_set_unshifted_codepoint(event, press.unshifted?.value ?? 0)
        var text = press.text
        return text.withUTF8 { utf8 in
            // The event borrows the text only for this call.
            _ = ghostty_key_event_set_utf8(event, GhosttyString(ptr: utf8.baseAddress, len: utf8.count))
            defer { _ = ghostty_key_event_set_utf8(event, GhosttyString(ptr: nil, len: 0)) }
            return encodeEvent()
        }
    }

    private func encodeEvent() -> [UInt8] {
        var written = 0
        var result = buffer.withUnsafeMutableBufferPointer {
            ghostty_key_encoder_encode(encoder, event, $0.baseAddress, $0.count, &written)
        }
        if result == GHOSTTY_OUT_OF_SPACE {
            buffer = [UInt8](repeating: 0, count: max(written, buffer.count * 2))
            result = buffer.withUnsafeMutableBufferPointer {
                ghostty_key_encoder_encode(encoder, event, $0.baseAddress, $0.count, &written)
            }
        }
        guard result == GHOSTTY_SUCCESS else { return [] }
        return Array(buffer.prefix(written))
    }
}
