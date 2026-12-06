import Ghostty
import SwiftUI

/// The mark of a program at work: three small dots that rise and brighten in turn, one cycle
/// every 1.2 s, redrawn 30 times a second. Takes the foreground style. Under Reduce Motion
/// or Animation Off the dots stand still at rest. Hidden from VoiceOver: its place says
/// "Working".
struct WorkingDots: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(AnimationStyle.key) private var style = AnimationStyle.snappy

    private static let diameter: CGFloat = 4
    private static let spacing: CGFloat = 2
    private static let rise: CGFloat = 1.5

    var body: some View {
        let isMoving = Motion.scrolls(reduceMotion: reduceMotion, style: style)
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !isMoving)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: Self.spacing) {
                ForEach(0..<WorkingDotsPulse.dotCount, id: \.self) { index in
                    let level = isMoving ? WorkingDotsPulse.level(of: index, at: time) : 0
                    Circle()
                        .frame(width: Self.diameter, height: Self.diameter)
                        .opacity(0.4 + 0.6 * level)
                        .offset(y: -Self.rise * level)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

#Preview {
    WorkingDots()
        .foregroundStyle(.tint)
        .padding()
}
