/// A group of windows, such as one project's.
public struct SessionID: PrefixedID {
    public static let prefix = "session:"

    public let rawValue: String

    public init(unchecked rawValue: String) {
        self.rawValue = rawValue
    }
}
