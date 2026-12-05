import Foundation
import Testing
import WexClient

@Suite("Download cache")
struct DownloadCacheTests {
    @Test func entriesRoundTripAndReplace() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "wex-cache-\(UInt32.random(in: 0...UInt32.max))")
        defer { try? FileManager.default.removeItem(at: dir) }
        let cache = DownloadCache(directory: dir)
        #expect(cache.entry(for: "a") == nil)
        let file = try cache.prepare("main.rs", for: "a")
        try Data("x".utf8).write(to: file)
        // No version yet: not an entry.
        #expect(cache.entry(for: "a") == nil)
        try cache.commit(version: "1-2", for: "a")
        #expect(cache.entry(for: "a") == .init(file: file, version: "1-2"))
        let next = try cache.prepare("../b.txt", for: "a")
        #expect(next.lastPathComponent == "b.txt")
        #expect(!FileManager.default.fileExists(atPath: file.path))
        cache.remove("a")
        #expect(cache.entry(for: "a") == nil)
    }
}
