import Ghostty
import UIKit

/// The terminal's font faces and the cell grid they imply.
struct TerminalFont {
    let regular: UIFont
    let bold: UIFont
    let italic: UIFont
    let boldItalic: UIFont
    let cellWidth: CGFloat
    let cellHeight: CGFloat
    let ascent: CGFloat

    init(size: CGFloat) {
        regular = .monospacedSystemFont(ofSize: size, weight: .regular)
        bold = .monospacedSystemFont(ofSize: size, weight: .bold)
        italic = Self.withTraits(.traitItalic, of: regular)
        boldItalic = Self.withTraits([.traitItalic, .traitBold], of: bold)
        cellWidth = ceil(("M" as NSString).size(withAttributes: [.font: regular]).width)
        cellHeight = ceil(regular.lineHeight)
        ascent = regular.ascender + (cellHeight - regular.lineHeight) / 2
    }

    func face(for attributes: CellAttributes) -> UIFont {
        switch (attributes.contains(.bold), attributes.contains(.italic)) {
        case (true, true): boldItalic
        case (true, false): bold
        case (false, true): italic
        case (false, false): regular
        }
    }

    private static func withTraits(_ traits: UIFontDescriptor.SymbolicTraits, of font: UIFont) -> UIFont {
        guard let descriptor = font.fontDescriptor.withSymbolicTraits(traits) else { return font }
        return UIFont(descriptor: descriptor, size: font.pointSize)
    }
}
