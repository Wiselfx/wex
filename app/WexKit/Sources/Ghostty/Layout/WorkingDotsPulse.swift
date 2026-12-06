import Foundation

/// The arithmetic of the working indicator: three dots that rise and fall in turn. Pure, so
/// it is tested without rendering.
///
/// One cycle of a dot: it rises over the first quarter (smoothstep), falls over the second
/// quarter, and rests for the second half. Each dot trails the one before by a third of the
/// cycle.
public enum WorkingDotsPulse {
    /// Dots in the indicator.
    public static let dotCount = 3
    /// Seconds per cycle.
    public static let period = 1.2

    /// How far a dot is risen, 0 (rest) to 1 (peak), at `phase`, a share of the cycle.
    /// Whole cycles are ignored, so negative phases are valid.
    public static func dotLevel(phase: Double) -> Double {
        guard phase.isFinite else { return 0 }
        let p = phase - phase.rounded(.down)
        switch p {
        case ..<0.25: return smoothstep(p / 0.25)
        case ..<0.5: return 1 - smoothstep((p - 0.25) / 0.25)
        default: return 0
        }
    }

    /// The level of dot `index` (0 first) `time` seconds into the animation.
    public static func level(of index: Int, at time: TimeInterval) -> Double {
        dotLevel(phase: time / period - Double(index) / Double(dotCount))
    }

    private static func smoothstep(_ x: Double) -> Double {
        x * x * (3 - 2 * x)
    }
}
