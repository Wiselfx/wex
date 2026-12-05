import CoreText
import Ghostty
import UIKit

/// Draws render-state rows into a Core Graphics context, one grid cell at a time.
///
/// A first renderer that gets the whole pipeline onto devices; the Metal renderer (glyph
/// atlas, instanced cells, per-row caching by row id) replaces it.
@MainActor
final class CellPainter {
    let font: TerminalFont
    private var lines: [GlyphKey: CTLine] = [:]

    init(font: TerminalFont) {
        self.font = font
    }

    func draw(rows: [RenderRow], colors: RenderColors, cursor: RenderCursor, in context: CGContext) {
        context.setFillColor(colors.background.cgColor())
        context.fill(context.boundingBoxOfClipPath)
        // UIKit contexts are flipped; flip glyphs back.
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        for row in rows {
            draw(row, colors: colors, in: context)
        }
        drawCursor(cursor, rows: rows, colors: colors, in: context)
    }

    private func draw(_ row: RenderRow, colors: RenderColors, in context: CGContext) {
        let top = CGFloat(row.y) * font.cellHeight
        for (x, cell) in row.cells.enumerated() {
            let (foreground, background) = resolvedColors(cell, colors: colors)
            let frame = CGRect(x: CGFloat(x) * font.cellWidth, y: top, width: font.cellWidth, height: font.cellHeight)
            if let background {
                context.setFillColor(background.cgColor())
                context.fill(frame)
            }
            guard cell.width == .narrow || cell.width == .wide else { continue }
            let alpha: CGFloat = cell.attributes.contains(.faint) ? 0.55 : 1
            if !cell.scalars.isEmpty, !cell.attributes.contains(.invisible) {
                drawGlyph(cell, color: foreground.cgColor(alpha: alpha), at: frame.origin, in: context)
            }
            drawDecorations(cell, foreground: foreground, alpha: alpha, frame: frame, in: context)
        }
    }

    private func drawGlyph(_ cell: RenderCell, color: CGColor, at origin: CGPoint, in context: CGContext) {
        let key = GlyphKey(text: cell.text, bold: cell.attributes.contains(.bold), italic: cell.attributes.contains(.italic))
        let line: CTLine
        if let cached = lines[key] {
            line = cached
        } else {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font.face(for: cell.attributes),
                NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
            ]
            line = CTLineCreateWithAttributedString(NSAttributedString(string: key.text, attributes: attributes))
            if lines.count > 4096 { lines.removeAll(keepingCapacity: true) }
            lines[key] = line
        }
        context.setFillColor(color)
        context.textPosition = CGPoint(x: origin.x, y: origin.y + font.ascent)
        CTLineDraw(line, context)
    }

    private func drawDecorations(_ cell: RenderCell, foreground: RGB, alpha: CGFloat, frame: CGRect, in context: CGContext) {
        let width = cell.width == .wide ? frame.width * 2 : frame.width
        if cell.underline != .none {
            context.setFillColor((cell.underlineColor ?? foreground).cgColor(alpha: alpha))
            let y = frame.minY + font.ascent + 1.5
            context.fill(CGRect(x: frame.minX, y: y, width: width, height: 1))
            if cell.underline == .double {
                context.fill(CGRect(x: frame.minX, y: y + 2, width: width, height: 1))
            }
        }
        if cell.attributes.contains(.strikethrough) {
            context.setFillColor(foreground.cgColor(alpha: alpha))
            context.fill(CGRect(x: frame.minX, y: frame.midY, width: width, height: 1))
        }
        if cell.attributes.contains(.overline) {
            context.setFillColor(foreground.cgColor(alpha: alpha))
            context.fill(CGRect(x: frame.minX, y: frame.minY, width: width, height: 1))
        }
    }

    private func drawCursor(_ cursor: RenderCursor, rows: [RenderRow], colors: RenderColors, in context: CGContext) {
        guard cursor.visible, let x = cursor.x, let y = cursor.y else { return }
        let column = cursor.onWideTail ? max(x - 1, 0) : x
        let cell = rows.first { $0.y == y }.flatMap { $0.cells.indices.contains(column) ? $0.cells[column] : nil }
        let wide = cell?.width == .wide
        let frame = CGRect(
            x: CGFloat(column) * font.cellWidth, y: CGFloat(y) * font.cellHeight,
            width: font.cellWidth * (wide ? 2 : 1), height: font.cellHeight
        )
        let color = colors.cursor ?? colors.foreground
        context.setFillColor(color.cgColor())
        switch cursor.shape {
        case .block:
            context.fill(frame)
            if let cell, !cell.scalars.isEmpty {
                drawGlyph(cell, color: colors.background.cgColor(), at: frame.origin, in: context)
            }
        case .bar:
            context.fill(CGRect(x: frame.minX, y: frame.minY, width: 2, height: frame.height))
        case .underline:
            context.fill(CGRect(x: frame.minX, y: frame.maxY - 2, width: frame.width, height: 2))
        case .hollowBlock:
            context.setStrokeColor(color.cgColor())
            context.stroke(frame.insetBy(dx: 0.5, dy: 0.5), width: 1)
        }
    }

    /// Foreground and (non-default) background, with inverse and selection applied.
    private func resolvedColors(_ cell: RenderCell, colors: RenderColors) -> (RGB, RGB?) {
        var foreground = cell.foreground ?? colors.foreground
        var background = cell.background
        if cell.attributes.contains(.inverse) != cell.selected {
            let swapped = background ?? colors.background
            background = foreground
            foreground = swapped
        }
        return (foreground, background)
    }
}
