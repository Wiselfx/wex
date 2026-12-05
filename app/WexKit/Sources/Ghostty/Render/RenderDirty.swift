public enum RenderDirty: Hashable, Sendable {
    /// Nothing changed; skip the frame.
    case clean
    /// Some rows changed; redraw only rows reported as dirty.
    case partial
    /// Global state (size, colors, screen) changed; redraw everything.
    case full
}
