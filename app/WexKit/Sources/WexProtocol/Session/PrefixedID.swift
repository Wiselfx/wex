/// An identifier `<prefix><uuidv7>`, kept as the server's exact string.
public protocol PrefixedID: Hashable, Sendable, Codable, CustomStringConvertible {
    /// Such as `session:`.
    static var prefix: String { get }
    var rawValue: String { get }
    /// Takes `rawValue` as it is; ``init(_:)`` checks it.
    init(unchecked rawValue: String)
}

extension PrefixedID {
    /// Accepts only well-formed identifiers with this type's prefix.
    public init?(_ rawValue: String) {
        guard rawValue.hasPrefix(Self.prefix), rawValue.count == Self.prefix.count + 36 else {
            return nil
        }
        self.init(unchecked: rawValue)
    }

    public var description: String { rawValue }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let string = try container.decode(String.self)
        guard let id = Self(string) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "not a \(Self.prefix) id: \(string)")
        }
        self = id
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}
