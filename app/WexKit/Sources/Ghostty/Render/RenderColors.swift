public struct RenderColors: Hashable, Sendable {
    public var background: RGB
    public var foreground: RGB
    /// The cursor color, if the program or theme set one.
    public var cursor: RGB?
    /// The 256-color palette in effect.
    public var palette: [RGB]
}
