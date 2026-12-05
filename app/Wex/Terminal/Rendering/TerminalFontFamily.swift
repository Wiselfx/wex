import UIKit

/// Terminal typefaces. JetBrains Mono ships with the app (OFL, `Resources/Fonts`); the
/// others are system fonts.
enum TerminalFontFamily: String, CaseIterable, Identifiable, Sendable {
    case jetBrainsMono
    case sfMono
    case menlo

    var id: Self { self }

    var name: String {
        switch self {
        case .jetBrainsMono: "JetBrains Mono"
        case .sfMono: "SF Mono"
        case .menlo: "Menlo"
        }
    }

    /// Regular and bold faces; italics derive from these.
    func faces(size: CGFloat) -> (regular: UIFont, bold: UIFont) {
        switch self {
        case .jetBrainsMono:
            if let regular = UIFont(name: "JetBrainsMono-Regular", size: size),
               let bold = UIFont(name: "JetBrainsMono-Bold", size: size) {
                return (regular, bold)
            }
        case .menlo:
            if let regular = UIFont(name: "Menlo-Regular", size: size),
               let bold = UIFont(name: "Menlo-Bold", size: size) {
                return (regular, bold)
            }
        case .sfMono:
            break
        }
        return (.monospacedSystemFont(ofSize: size, weight: .regular), .monospacedSystemFont(ofSize: size, weight: .bold))
    }
}
