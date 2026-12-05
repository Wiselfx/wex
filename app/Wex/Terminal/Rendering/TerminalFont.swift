import Ghostty
import UIKit

/// The terminal's font faces and the cell grid they imply.
///
/// Every face falls back to Symbols Nerd Font Mono (bundled, MIT) before the system's
/// fallback, so prompt and status-line icons draw at cell width.
struct TerminalFont: Equatable {
    let family: TerminalFontFamily
    let size: CGFloat
    let regular: UIFont
    let bold: UIFont
    let italic: UIFont
    let boldItalic: UIFont
    let cellWidth: CGFloat
    let cellHeight: CGFloat
    let ascent: CGFloat

    static let sizes: ClosedRange<CGFloat> = 8...28
    static let symbolsFace = "SymbolsNFM"

    init(family: TerminalFontFamily, size: CGFloat) {
        let size = min(max(size, Self.sizes.lowerBound), Self.sizes.upperBound)
        self.family = family
        self.size = size
        let faces = family.faces(size: size)
        regular = Self.withSymbols(faces.regular)
        bold = Self.withSymbols(faces.bold)
        italic = Self.withSymbols(Self.withTraits(.traitItalic, of: faces.regular))
        boldItalic = Self.withSymbols(Self.withTraits([.traitItalic, .traitBold], of: faces.bold))
        cellWidth = ceil(("M" as NSString).size(withAttributes: [.font: regular]).width)
        cellHeight = ceil(regular.lineHeight)
        ascent = regular.ascender + (cellHeight - regular.lineHeight) / 2
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.family == rhs.family && lhs.size == rhs.size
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

    private static func withSymbols(_ font: UIFont) -> UIFont {
        let symbols = UIFontDescriptor(fontAttributes: [.name: symbolsFace])
        let descriptor = font.fontDescriptor.addingAttributes([.cascadeList: [symbols]])
        return UIFont(descriptor: descriptor, size: font.pointSize)
    }
}
