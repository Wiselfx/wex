import CoreGraphics
import WexProtocol

extension LayoutRect {
    var cgRect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}
