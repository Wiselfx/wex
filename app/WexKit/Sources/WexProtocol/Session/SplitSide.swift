/// Which part of a split: the left or top part, or the right or bottom part.
public enum SplitSide: String, Hashable, Sendable, Codable {
    case before
    case after
}
