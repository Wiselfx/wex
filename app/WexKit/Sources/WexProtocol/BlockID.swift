/// A terminal's identifier: `block:<uuidv7>`, kept as the server's exact string.
public struct BlockID: Hashable, Sendable, Codable, CustomStringConvertible {
    public static let prefix = "block:"

    public let rawValue: String

    /// Accepts only well-formed `block:` identifiers.
    public init?(_ rawValue: String) {
        guard rawValue.hasPrefix(Self.prefix), rawValue.count == Self.prefix.count + 36 else {
            return nil
        }
        self.rawValue = rawValue
    }

    public var description: String { rawValue }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let string = try container.decode(String.self)
        guard let id = BlockID(string) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "not a block id: \(string)")
        }
        self = id
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}
