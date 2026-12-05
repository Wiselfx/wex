import Ghostty
import SwiftUI
import UIKit

extension UIColor {
    convenience init(_ color: RGB) {
        self.init(red: CGFloat(color.r) / 255, green: CGFloat(color.g) / 255, blue: CGFloat(color.b) / 255, alpha: 1)
    }
}

extension Color {
    init(_ color: RGB) {
        self.init(uiColor: UIColor(color))
    }
}

extension RGB {
    /// `color` in sRGB, clamped to 0–255 per channel; opacity dropped.
    init(_ color: Color) {
        var (r, g, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        func byte(_ v: CGFloat) -> UInt8 { UInt8((min(max(v, 0), 1) * 255).rounded()) }
        self.init(r: byte(r), g: byte(g), b: byte(b))
    }
}
