import Foundation

/// The arithmetic of a progress rail: a thin track, a fill that never shrinks below a dot,
/// and a sheen that sweeps over the fill. Pure, so it is tested without rendering.
public enum ProgressRailMetrics {
    /// Height of the track, and the least width of the fill, in points.
    public static let thickness = 4.0
    /// Seconds one sheen sweep takes.
    public static let sheenPeriod = 1.6
    /// Width of the sheen as a share of the fill.
    public static let sheenShare = 0.4

    /// The fill's width on a track `track` wide: `fraction` of it, at least ``thickness``,
    /// at most the track. Fractions outside 0...1 are clamped; a non-number counts as 0.
    public static func fillWidth(fraction: Double, track: Double) -> Double {
        guard track > 0 else { return 0 }
        let share = fraction.isNaN ? 0 : min(1, max(0, fraction))
        return min(track, max(thickness, share * track))
    }

    /// How far into a sweep the sheen is at `time` (seconds, any origin): 0 up to 1.
    public static func sheenPhase(at time: TimeInterval) -> Double {
        guard time.isFinite else { return 0 }
        let cycles = time / sheenPeriod
        return cycles - cycles.rounded(.down)
    }

    /// The sheen's leading offset from the fill's start: from just before the fill (fully
    /// out of it) to its far end.
    public static func sheenOffset(phase: Double, fill: Double) -> Double {
        let band = fill * sheenShare
        return -band + phase * (fill + band)
    }
}
