import Foundation

/// How rows that leave a list together are spread in time: each starts a little after the one
/// above it, so they leave one after another. Pure, so it is tested without rendering.
public enum RowStagger {
    /// Seconds between the starts of neighbouring rows, at most.
    public static let step = 0.045
    /// Seconds from the first row's start to the last's, at most.
    public static let span = 0.35

    /// Seconds before row `index` (0 first) of `count` starts leaving. A lone row, or a
    /// negative index, starts at once.
    public static func delay(index: Int, count: Int) -> Double {
        guard count > 1, index > 0 else { return 0 }
        return Double(index) * min(span / Double(count - 1), step)
    }
}
