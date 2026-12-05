import Ghostty

extension RGB {
    /// Straight RGBA in 0...1, as the shaders take it.
    func simd(opacity: Float = 1) -> SIMD4<Float> {
        SIMD4(Float(r) / 255, Float(g) / 255, Float(b) / 255, opacity)
    }
}
