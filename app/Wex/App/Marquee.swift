import Ghostty
import SwiftUI

/// One line of content that scrolls when it is wider than its place.
///
/// Content that fits is centred and left alone. Wider content waits 0.8 s, travels left by
/// its width plus a gap at a constant speed, then snaps back to rest; a second copy follows
/// the first at the gap, so the snap shows nothing. Both edges fade while it scrolls. One
/// pass runs per start: on appearing, and when the content width, the container width or
/// whether motion is allowed changes. Nothing repeats.
///
/// Under Reduce Motion or Animation Off the content is ordinary tail-truncated text instead.
/// Content stays one line; the second copy is hidden from VoiceOver, which reads it once.
///
/// The marquee takes the width offered to it, which is the width it scrolls in; with no width
/// offered it has none. Content is measured at its natural width, whatever the container.
struct Marquee<Content: View>: View {
    private let content: Content
    @State private var contentWidth: CGFloat = 0
    /// Nil until measured, so no pass is judged against a width of 0.
    @State private var containerWidth: CGFloat?
    @State private var passes = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(AnimationStyle.key) private var style = AnimationStyle.snappy

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    private var metrics: MarqueeMetrics {
        MarqueeMetrics(
            content: contentWidth,
            container: containerWidth ?? contentWidth,
            speed: Motion.marqueeRate(style: style),
            gap: Motion.marqueeGap,
            fade: Motion.marqueeFade
        )
    }

    private var allowed: Bool {
        Motion.scrolls(reduceMotion: reduceMotion, style: style)
    }

    private var isScrolling: Bool {
        metrics.overflows && allowed
    }

    var body: some View {
        Group {
            if isScrolling {
                scrolling
            } else if metrics.overflows {
                truncated
            } else {
                resting
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { containerWidth = $0 }
        .onAppear { restart() }
        .onChange(of: contentWidth) { restart() }
        .onChange(of: containerWidth) { restart() }
        .onChange(of: allowed) { restart() }
    }

    /// The content at its natural width, measured.
    private var natural: some View {
        content
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { contentWidth = $0 }
    }

    /// Fits: plain content in the middle.
    ///
    /// The content sits in a frame of no width and overflows it on both sides, so that its own
    /// width never widens the frame around it: the outer frame always takes the width offered,
    /// which is the container width.
    private var resting: some View {
        natural
            .frame(width: 0, alignment: .center)
            .frame(maxWidth: .infinity, alignment: .center)
    }

    /// Overflows, motion allowed: both copies in a row, offset by the pass, faded at the edges.
    private var scrolling: some View {
        let metrics = metrics
        let fraction = metrics.fadeFraction
        return HStack(spacing: Motion.marqueeGap) {
            natural
            content
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityHidden(true)
        }
        .keyframeAnimator(initialValue: 0.0, trigger: passes) { row, progress in
            row.offset(x: -progress * metrics.travel)
        } keyframes: { _ in
            MoveKeyframe(0)
            LinearKeyframe(0, duration: Motion.marqueeHold)
            LinearKeyframe(1, duration: metrics.duration)
            MoveKeyframe(0)
        }
        .frame(width: 0, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .mask {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: fraction),
                    .init(color: .black, location: 1 - fraction),
                    .init(color: .clear, location: 1),
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        }
        .clipped()
    }

    /// Overflows, motion not allowed: one line cut with an ellipsis. The natural width is
    /// still measured, from a copy that shows nothing.
    private var truncated: some View {
        content
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(alignment: .leading) {
                natural
                    .opacity(0)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
    }

    /// Starts a pass when there is something to scroll and motion is allowed.
    private func restart() {
        guard isScrolling else { return }
        passes += 1
    }
}

#Preview("Fitting, equal, overflowing") {
    VStack(alignment: .leading, spacing: 16) {
        Marquee { Text("Short title") }
        Marquee { Text("Exactly as wide as its place").frame(width: 200) }
            .frame(width: 200)
        Marquee { Text("check repo status for /home/user/projects/example") }
            .frame(width: 200)
    }
    .font(.subheadline.weight(.semibold))
    .padding()
}
