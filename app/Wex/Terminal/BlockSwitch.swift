/// A request from the terminal view to show another block of the same server.
enum BlockSwitch: Equatable {
    /// Previous (-1) or next (+1) block in list order; wraps around.
    case offset(Int)
    /// Block at a zero-based index; past the end means the last block.
    case index(Int)
}
