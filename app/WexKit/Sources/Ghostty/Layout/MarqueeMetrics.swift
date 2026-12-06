/// The arithmetic of a marquee: one line of content wider than its container travels left
/// once, then rests. Pure, so it is tested without rendering.
///
/// A second copy of the content follows the first at `gap`. After the content has moved by
/// `travel` (its width plus the gap), the second copy sits where the first began, so the
/// snap back to rest is invisible.
public struct MarqueeMetrics: Equatable, Sendable {
    /// Points by which the container may be narrower than the content before it scrolls.
    public static let tolerance = 0.5
    /// Largest share of the container width one edge fade may take.
    public static let maxFadeFraction = 0.5

    /// Natural width of the content.
    public var content: Double
    /// Width the content is shown in.
    public var container: Double
    /// Points per second.
    public var speed: Double
    /// Space between the two copies.
    public var gap: Double
    /// Width of the fade at each edge.
    public var fade: Double

    public init(content: Double, container: Double, speed: Double, gap: Double, fade: Double) {
        self.content = content
        self.container = container
        self.speed = speed
        self.gap = gap
        self.fade = fade
    }

    /// Whether the content is wider than the container by more than ``tolerance``. Empty
    /// content never is.
    public var overflows: Bool {
        content > 0 && container + Self.tolerance < content
    }

    /// Distance of one pass: the content width plus the gap.
    public var travel: Double {
        content + gap
    }

    /// Seconds one pass takes at `speed`; 0 when `speed` is not positive.
    public var duration: Double {
        speed > 0 ? travel / speed : 0
    }

    /// Share of the container width taken by each edge fade, from 0 to ``maxFadeFraction``.
    /// A container narrower than twice the fade gets the maximum; a container with no width
    /// gets it too.
    public var fadeFraction: Double {
        guard container > 0 else { return Self.maxFadeFraction }
        return min(Self.maxFadeFraction, max(0, fade) / container)
    }
}
