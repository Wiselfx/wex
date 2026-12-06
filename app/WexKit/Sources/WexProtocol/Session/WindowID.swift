/// A tab of a session, holding a split layout of blocks.
public struct WindowID: PrefixedID {
    public static let prefix = "window:"

    public let rawValue: String

    public init(unchecked rawValue: String) {
        self.rawValue = rawValue
    }
}
