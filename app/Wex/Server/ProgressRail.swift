import Ghostty
import SwiftUI

/// A program's reported progress as a thin rail: a 4 pt capsule track and a fill that is
/// never narrower than the track is thick. With `sheen`, a soft band sweeps over the fill
/// about every 1.6 s at 30 frames per second; Reduce Motion and Animation Off keep it still.
/// Hidden from VoiceOver: the status label already says the percentage.
struct ProgressRail: View {
    /// Done so far, 0 to 1.
    let fraction: Double
    var tint: Color = .accentColor
    var sheen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(AnimationStyle.key) private var style = AnimationStyle.snappy

    var body: some View {
        Capsule()
            .fill(.quaternary)
            .frame(height: ProgressRailMetrics.thickness)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    fill(width: ProgressRailMetrics.fillWidth(fraction: fraction, track: proxy.size.width))
                }
            }
            .accessibilityHidden(true)
    }

    private func fill(width: Double) -> some View {
        Capsule()
            .fill(tint)
            .frame(width: width)
            .overlay(alignment: .leading) {
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !isSweeping)) { context in
                    let phase = isSweeping ? ProgressRailMetrics.sheenPhase(at: context.date.timeIntervalSinceReferenceDate) : 0
                    LinearGradient(colors: [.clear, .white.opacity(0.45), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: width * ProgressRailMetrics.sheenShare)
                        .offset(x: ProgressRailMetrics.sheenOffset(phase: phase, fill: width))
                        .opacity(isSweeping ? 1 : 0)
                }
            }
            .clipShape(.capsule)
            .animation(Motion.moving(Motion.state), value: width)
    }

    private var isSweeping: Bool {
        sheen && Motion.scrolls(reduceMotion: reduceMotion, style: style)
    }
}

#Preview("Empty, half, full, sheen") {
    VStack(spacing: 16) {
        ProgressRail(fraction: 0)
        ProgressRail(fraction: 0.5)
        ProgressRail(fraction: 1, tint: .red)
        ProgressRail(fraction: 0.6, sheen: true)
    }
    .padding()
}
