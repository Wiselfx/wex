import Foundation

/// The compact age of a program's status: how long ago it began, in one short word.
///
/// Under a minute reads `now`. Beyond, a whole count and one unit letter, no space: `5m`,
/// `3h`, `2d`, `1w`. Counts are floored; weeks have no larger unit.
public enum ActivityAge {
    /// The text for a status that began `seconds` ago. Negative or non-finite ages (a clock
    /// that runs behind the server's) read `now`.
    public static func text(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 60 else { return "now" }
        switch seconds {
        case ..<3600: return "\(Int(seconds / 60))m"
        case ..<86400: return "\(Int(seconds / 3600))h"
        case ..<604_800: return "\(Int(seconds / 86400))d"
        default: return "\(Int(min(seconds, Double(Int.max / 2)) / 604_800))w"
        }
    }
}
