/// Bytes a terminal program expects for typed text and special keys.
///
/// A first version: plain xterm sequences. libghostty's key encoder (which also follows
/// modes like application cursor keys and the Kitty keyboard protocol) replaces this next.
enum InputEncoder {
    static func text(_ text: String) -> [UInt8] {
        // Return sends carriage return, as a hardware terminal does.
        Array(text.replacing("\n", with: "\r").utf8)
    }

    /// Control+key for a single letter or one of `@[\]^_ `, e.g. `c` → ETX (Ctrl-C).
    static func control(_ text: String) -> [UInt8]? {
        guard text.unicodeScalars.count == 1, let scalar = text.unicodeScalars.first, scalar.isASCII else { return nil }
        let value = UInt8(scalar.value)
        switch value {
        case UInt8(ascii: "a")...UInt8(ascii: "z"): return [value - UInt8(ascii: "a") + 1]
        case UInt8(ascii: "@")...UInt8(ascii: "_"): return [value & 0x1F]
        case UInt8(ascii: " "): return [0]
        default: return nil
        }
    }

    static func key(_ key: SpecialKey) -> [UInt8] {
        switch key {
        case .escape: [0x1B]
        case .tab: [0x09]
        case .backspace: [0x7F]
        case .up: Array("\u{1B}[A".utf8)
        case .down: Array("\u{1B}[B".utf8)
        case .right: Array("\u{1B}[C".utf8)
        case .left: Array("\u{1B}[D".utf8)
        case .home: Array("\u{1B}[H".utf8)
        case .end: Array("\u{1B}[F".utf8)
        case .pageUp: Array("\u{1B}[5~".utf8)
        case .pageDown: Array("\u{1B}[6~".utf8)
        }
    }
}
