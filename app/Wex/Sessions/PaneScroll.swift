import Observation

/// How far a pane carousel has paged: 0 at the first pane, 1 at the second, fractional in
/// between. Written every frame while paging; only views that draw the position read it.
/// A finger scrubbing the pane segments sets `scrub` (a fractional page); the carousel
/// follows it until the finger lifts.
@Observable
@MainActor
final class PaneScroll {
    var progress: Double = 0
    var scrub: Double?
}
