/// One rectangle for the GPU; must match `Quad` in Shaders.metal.
struct QuadInstance {
    /// Top-left corner in pixels.
    var origin: SIMD2<Float>
    var size: SIMD2<Float>
    /// Straight (not premultiplied) RGBA.
    var color: SIMD4<Float>
    /// Atlas rectangle in pixels (origin, size); unused for solid quads.
    var atlas: SIMD4<Float>
    var kind: UInt32

    static let solid: UInt32 = 0
    static let maskGlyph: UInt32 = 1
    static let colorGlyph: UInt32 = 2
}
