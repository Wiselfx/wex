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
