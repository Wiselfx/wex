import Foundation

/// Golden files in `protocol/fixtures/`, written by the Rust tests.
enum Fixtures {
    static let root = URL(filePath: #filePath)
        .deletingLastPathComponent() // WexProtocolTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // WexKit
        .deletingLastPathComponent() // app
        .deletingLastPathComponent() // repository
        .appending(path: "protocol/fixtures")

    static func data(_ path: String) throws -> Data {
        try Data(contentsOf: root.appending(path: path))
    }

    static func bytes(_ path: String) throws -> [UInt8] {
        [UInt8](try data(path))
    }

    /// JSON re-serialized with sorted keys, so semantically equal documents compare equal.
    static func canonicalJSON(_ data: Data) throws -> Data {
        let object = try JSONSerialization.jsonObject(with: data)
        return try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }

    static let blockID: BlockIDFixture = .init()
}

struct BlockIDFixture {
    let raw = "block:0193a5e2-7c4f-7d2a-9b1e-3f6a8c0d1e2f"
}
