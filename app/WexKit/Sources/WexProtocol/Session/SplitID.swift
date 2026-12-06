/// A division of a window's space between two parts of its layout.
public struct SplitID: PrefixedID {
    public static let prefix = "split:"

    public let rawValue: String

    public init(unchecked rawValue: String) {
        self.rawValue = rawValue
    }
}
