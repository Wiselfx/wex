import SwiftUI

/// A quarter of a circle centred on one arrow's direction (45° either side), for lighting
/// the joystick's dial.
struct JoystickWedge: Shape {
    /// Direction the wedge points, in radians clockwise from the right.
    var angle: Double

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        var path = Path()
        path.move(to: center)
        path.addArc(
            center: center, radius: radius,
            startAngle: .radians(angle - .pi / 4), endAngle: .radians(angle + .pi / 4), clockwise: false
        )
        path.closeSubpath()
        return path
    }
}
