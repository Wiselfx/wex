import Foundation
import Ghostty

/// Turns a ``FrameLayout`` (cells) into GPU quads (pixels), in draw order.
///
/// Pure geometry: `entry` looks glyphs up in the atlas, so this is the only place that knows
/// where in a cell an underline sits or how wide a bar cursor is.
struct QuadBuilder {
    let metrics: CellMetrics
    var margins = Margins()
    let entry: (CellGlyph) -> AtlasEntry?

    /// `cursor` moves the drawn cursor off its cell (a glide) and adds fading copies (a
    /// trail). The character under a block cursor is drawn inverted only once it has landed.
    func quads(for frame: FrameLayout, cursor: CursorDrawing = CursorDrawing()) -> [QuadInstance] {
        var quads: [QuadInstance] = []
        quads.reserveCapacity(frame.backgrounds.count + frame.glyphs.count + frame.decorations.count + 8)
        for rect in frame.backgrounds { addBackground(rect, in: frame, to: &quads) }
        for glyph in frame.glyphs { add(glyph, to: &quads) }
        for rect in frame.decorations { add(rect, to: &quads) }
        for copy in cursor.trail {
            for rect in frame.cursor { add(rect, offset: copy.offset, opacity: copy.opacity, to: &quads) }
        }
        for rect in frame.cursor { add(rect, offset: cursor.offset, to: &quads) }
        if cursor.offset == .zero, let glyph = frame.cursorGlyph { add(glyph, to: &quads) }
        return quads
    }

    /// A background run, stretched into the margins it touches.
    private func addBackground(_ rect: CellRect, in frame: FrameLayout, to quads: inout [QuadInstance]) {
        var left = Float(rect.column) * metrics.width
        var top = Float(rect.row) * metrics.height
        var right = Float(rect.column + rect.columns) * metrics.width
        var bottom = top + metrics.height
        if rect.column == 0 { left -= margins.left }
        if rect.column + rect.columns >= frame.columns { right += margins.right }
        if margins.extendsVertically {
            if rect.row == 0 { top -= margins.top }
            if rect.row == frame.rows - 1 { bottom += margins.bottom }
        }
        quads.append(QuadInstance(
            origin: SIMD2(left, top), size: SIMD2(right - left, bottom - top),
            color: rect.color.simd(opacity: rect.opacity), atlas: .zero, kind: QuadInstance.solid
        ))
    }

    private func add(_ glyph: CellGlyph, to quads: inout [QuadInstance]) {
        guard let slot = entry(glyph) else { return }
        quads.append(QuadInstance(
            origin: SIMD2(Float(glyph.column) * metrics.width, Float(glyph.row) * metrics.height),
            size: SIMD2(Float(slot.width), Float(slot.height)),
            color: glyph.color.simd(opacity: glyph.opacity),
            atlas: SIMD4(Float(slot.x), Float(slot.y), Float(slot.width), Float(slot.height)),
            kind: slot.colored ? QuadInstance.colorGlyph : QuadInstance.maskGlyph
        ))
    }

    private func add(_ rect: CellRect, offset: SIMD2<Float> = .zero, opacity: Float = 1, to quads: inout [QuadInstance]) {
        let left = Float(rect.column) * metrics.width + offset.x
        let top = Float(rect.row) * metrics.height + offset.y
        let width = Float(rect.columns) * metrics.width
        let line = metrics.thickness
        let color = rect.color.simd(opacity: rect.opacity * opacity)
        func solid(_ x: Float, _ y: Float, _ w: Float, _ h: Float) {
            quads.append(QuadInstance(origin: SIMD2(x, y), size: SIMD2(w, h), color: color, atlas: .zero, kind: QuadInstance.solid))
        }
        let underlineY = top + min(metrics.baseline + line * 1.5, metrics.height - line * 2).rounded()
        switch rect.kind {
        case .fill:
            solid(left, top, width, metrics.height)
        case .underline(.none), .underline(.single):
            solid(left, underlineY, width, line)
        case .underline(.double):
            solid(left, underlineY - line, width, line)
            solid(left, underlineY + line, width, line)
        case .underline(.dotted):
            pattern(from: left, width: width, period: line * 2, mark: line) { solid($0, underlineY, $1, line) }
        case .underline(.dashed):
            pattern(from: left, width: width, period: line * 5, mark: line * 3) { solid($0, underlineY, $1, line) }
        case .underline(.curly):
            // A sine wave sampled every `line` pixels, one period per cell.
            pattern(from: left, width: width, period: line, mark: line) { x, w in
                let phase = Double(x / metrics.width) * 2 * .pi
                let offset = Float(sin(phase)).rounded() * line
                solid(x, underlineY + offset, w, line)
            }
        case .strikethrough:
            solid(left, top + (metrics.height / 2).rounded(), width, line)
        case .overline:
            solid(left, top, width, line)
        case .cursorBar:
            solid(left, top, line * 2, metrics.height)
        case .cursorUnderline:
            solid(left, top + metrics.height - line * 2, width, line * 2)
        case .cursorHollow:
            solid(left, top, width, line)
            solid(left, top + metrics.height - line, width, line)
            solid(left, top, line, metrics.height)
            solid(left + width - line, top, line, metrics.height)
        }
    }

    /// Calls `mark` for repeating segments aligned to absolute x, so patterns line up
    /// across neighbouring cells.
    private func pattern(from left: Float, width: Float, period: Float, mark: Float, _ draw: (Float, Float) -> Void) {
        var x = (left / period).rounded(.down) * period
        while x < left + width {
            let start = max(x, left)
            let end = min(x + mark, left + width)
            if end > start { draw(start, end - start) }
            x += period
        }
    }
}
