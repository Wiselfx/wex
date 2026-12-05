#if os(macOS) || os(Linux)
// Launches a server process, which iOS can't do; runs on macOS and Linux hosts.
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import WexClient

/// A real `wex-server` on a random loopback port, for end-to-end tests. Uses `WEX_SERVER_BIN`,
/// or the repository's `server/target/{release,debug}/wex-server` (run `cargo build` first).
final class TestServer {
    let endpoint: ServerEndpoint
    private let process: Process

    static var binary: URL? {
        if let path = ProcessInfo.processInfo.environment["WEX_SERVER_BIN"] {
            return URL(filePath: path)
        }
        let target = URL(filePath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "server/target")
        return ["release", "debug"]
            .map { target.appending(path: "\($0)/wex-server") }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    static var isAvailable: Bool { binary != nil }

    init() async throws {
        guard let binary = Self.binary else { throw ClientError.badEndpoint }
        let port = Int.random(in: 20_000..<60_000)
        let socket = FileManager.default.temporaryDirectory.appending(path: "wex-test-\(port).sock")
        process = Process()
        process.executableURL = binary
        process.arguments = [
            "--listen", "tcp://127.0.0.1:\(port)", "--listen", "unix://\(socket.path)", "--command", "/bin/sh",
        ]
        process.environment = ["PATH": "/usr/bin:/bin", "HOME": FileManager.default.temporaryDirectory.path, "RUST_LOG": "warn"]
        // Never share the test runner's pipes: a child holding them open would stall it.
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        let base = try require(URL(string: "http://127.0.0.1:\(port)"))
        endpoint = ServerEndpoint(baseURL: base)
        let health = base.appending(path: "api/health")
        for _ in 0..<100 {
            if let (_, response) = try? await URLSession.shared.data(from: health),
               (response as? HTTPURLResponse)?.statusCode == 200 {
                return
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        process.terminate()
        throw ClientError.disconnected("server did not start")
    }

    deinit {
        if process.isRunning { process.terminate() }
    }
}

private func require<T>(_ value: T?) throws -> T {
    guard let value else { throw ClientError.badEndpoint }
    return value
}
#endif
