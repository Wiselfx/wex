/// One key press to encode for the program in the terminal.
public struct KeyPress: Hashable, Sendable {
    public var key: KeyCode
    public var modifiers: KeyModifiers
    /// The text the key produces with its modifiers applied (empty for special keys).
    public var text: String
    /// The character the key produces without Shift, for the Kitty keyboard protocol.
    public var unshifted: Unicode.Scalar?

    public init(key: KeyCode, modifiers: KeyModifiers = [], text: String = "", unshifted: Unicode.Scalar? = nil) {
        self.key = key
        self.modifiers = modifiers
        self.text = text
        self.unshifted = unshifted
    }
}
