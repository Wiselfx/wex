/// The active selection's first and last cells, in reading order. An end is nil while it
/// is scrolled out of view.
public struct SelectionBounds: Hashable, Sendable {
    public var start: CellPoint?
    public var end: CellPoint?
}
