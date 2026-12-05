/// Where a rasterized glyph sits in the atlas texture, in pixels.
struct AtlasEntry {
    let x: Int
    let y: Int
    let width: Int
    let height: Int
    /// Drawn in its own colors (emoji) rather than as a mask tinted by the cell color.
    let colored: Bool
}
