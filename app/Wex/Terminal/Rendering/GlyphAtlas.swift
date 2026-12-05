import CoreText
import Ghostty
import Metal
import UIKit

/// Rasterizes each grapheme once, at screen scale, into a shared texture.
///
/// Every slot is exactly the glyph's cells (one or two wide, one high), so a glyph's quad is
/// its cell rectangle and slots pack into simple rows. Text is drawn white and tinted in the
/// shader; color glyphs (emoji) keep their own colors. When the texture fills up it starts
/// over; glyphs still on screen are rasterized again as they're drawn.
@MainActor
final class GlyphAtlas {
    let texture: MTLTexture
    private static let size = 2048
    private let font: TerminalFont
    private let scale: CGFloat
    private let cellWidth: Int
    private let cellHeight: Int
    private let colorSpace: CGColorSpace
    private var entries: [GlyphKey: AtlasEntry] = [:]
    /// Increases each time the atlas starts over.
    private(set) var generation = 0
    private var nextX = 0
    private var nextY = 0

    init?(device: MTLDevice, font: TerminalFont, scale: CGFloat) {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: Self.size, height: Self.size, mipmapped: false)
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        self.texture = texture
        self.colorSpace = colorSpace
        self.font = font
        self.scale = scale
        cellWidth = Int((font.cellWidth * scale).rounded())
        cellHeight = Int((font.cellHeight * scale).rounded())
    }

    func entry(for glyph: CellGlyph) -> AtlasEntry? {
        let key = GlyphKey(text: glyph.text, columns: glyph.columns, bold: glyph.bold, italic: glyph.italic)
        if let entry = entries[key] { return entry }
        let width = cellWidth * glyph.columns
        if nextX + width > Self.size {
            nextX = 0
            nextY += cellHeight
        }
        if nextY + cellHeight > Self.size {
            entries.removeAll()
            generation += 1
            nextX = 0
            nextY = 0
        }
        guard let colored = rasterize(key, width: width, atX: nextX, y: nextY) else { return nil }
        let entry = AtlasEntry(x: nextX, y: nextY, width: width, height: cellHeight, colored: colored)
        entries[key] = entry
        nextX += width
        return entry
    }

    /// Draws the glyph into its slot and uploads it. Returns whether it is a color glyph.
    private func rasterize(_ key: GlyphKey, width: Int, atX x: Int, y: Int) -> Bool? {
        var attributes = CellAttributes()
        if key.bold { attributes.insert(.bold) }
        if key.italic { attributes.insert(.italic) }
        let face = font.face(for: attributes)
        let scaled = UIFont(descriptor: face.fontDescriptor, size: face.pointSize * scale)
        let line = CTLineCreateWithAttributedString(NSAttributedString(
            string: key.text,
            attributes: [.font: scaled, .foregroundColor: UIColor.white]
        ))
        let height = cellHeight
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.setShouldAntialias(true)
            context.textPosition = CGPoint(x: 0, y: CGFloat(height) - font.ascent * scale)
            CTLineDraw(line, context)
            return true
        }
        guard drawn else { return nil }
        // Drawn in white, a plain glyph's premultiplied pixels all have r = g = b = a (give or
        // take rounding); anything else means the font drew its own colors (emoji).
        let colored = stride(from: 0, to: pixels.count, by: 4).contains { i in
            let alpha = Int(pixels[i + 3])
            return (0..<3).contains { abs(Int(pixels[i + $0]) - alpha) > 2 }
        }
        pixels.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            texture.replace(region: MTLRegionMake2D(x, y, width, height), mipmapLevel: 0, withBytes: base, bytesPerRow: width * 4)
        }
        return colored
    }
}
