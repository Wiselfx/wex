import Foundation

/// Downloaded files on disk, one folder per key, with the server's `version` beside each
/// file so a second open costs only a `not_modified` round trip.
public struct DownloadCache: Sendable {
    public struct Entry: Hashable, Sendable {
        public var file: URL
        public var version: String

        public init(file: URL, version: String) {
            self.file = file
            self.version = version
        }
    }

    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public func entry(for key: String) -> Entry? {
        let folder = folder(for: key)
        guard let version = try? String(contentsOf: folder.appending(path: Self.versionFile), encoding: .utf8),
              let name = try? FileManager.default.contentsOfDirectory(atPath: folder.path)
                  .first(where: { $0 != Self.versionFile }) else { return nil }
        return Entry(file: folder.appending(path: name), version: version)
    }

    /// Where to write the file `name` for `key`; clears the key's older copy.
    public func prepare(_ name: String, for key: String) throws -> URL {
        let folder = folder(for: key)
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: Self.safeName(name))
    }

    public func commit(version: String, for key: String) throws {
        try Data(version.utf8).write(to: folder(for: key).appending(path: Self.versionFile), options: .atomic)
    }

    public func remove(_ key: String) {
        try? FileManager.default.removeItem(at: folder(for: key))
    }

    private static let versionFile = ".wex-version"

    private func folder(for key: String) -> URL {
        // FNV-1a, 64 bit: a stable folder name for any key.
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in key.utf8 {
            hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3
        }
        return directory.appending(path: String(hash, radix: 16), directoryHint: .isDirectory)
    }

    private static func safeName(_ name: String) -> String {
        let last = name.split(separator: "/").last.map(String.init) ?? ""
        return last.isEmpty || last == "." || last == ".." || last == versionFile ? "file" : last
    }
}
