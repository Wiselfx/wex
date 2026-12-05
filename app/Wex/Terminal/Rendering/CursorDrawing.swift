/// Where the cursor is drawn relative to its cell, in device pixels: a glide's offset and
/// a trail's fading copies.
struct CursorDrawing {
    var offset: SIMD2<Float> = .zero
    var trail: [(offset: SIMD2<Float>, opacity: Float)] = []
}
