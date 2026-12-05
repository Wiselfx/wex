public struct RenderCursor: Hashable, Sendable {
    public var shape: CursorShape
    public var visible: Bool
    public var blinking: Bool
    /// Position in the viewport, or nil when the cursor is scrolled out of view.
    public var x: Int?
    public var y: Int?
    /// The cursor sits on the second half of a wide character.
    public var onWideTail: Bool
    /// The program is reading a password (e.g. `sudo`): don't autocorrect or record input.
    public var passwordInput: Bool
}
