import Foundation
import Observation
import WexClient
import WexProtocol

/// One server's control connection and its list of blocks.
@MainActor
@Observable
final class ServerSession {
    /// Set at connect time; tailnet hosts get a session routed through the in-app node.
    private(set) var endpoint: ServerEndpoint
    private(set) var state: ConnectionState = .connecting
    private(set) var blocks: [BlockInfo] = []
    private var control: ControlClient?
    private let host: SavedHost

    init(host: SavedHost) {
        self.host = host
        endpoint = ServerEndpoint(baseURL: host.url)
    }

    /// Connects, lists blocks and follows server events until cancelled or disconnected.
    func run(tailnet: Tailnet) async {
        state = .connecting
        do {
            if host.viaTailnet {
                endpoint = ServerEndpoint(baseURL: host.url, session: try await tailnet.connectedSession())
            }
            let control = try ControlClient(endpoint: endpoint)
            self.control = control
            let hello = try await control.connect(as: Software(name: "wex-ios", version: Self.appVersion))
            state = .connected(hostname: hello.hostname)
            try await refresh()
            for await event in control.events {
                try await apply(event)
            }
            state = .failed(String(localized: "Disconnected"))
        } catch {
            state = .failed(error.localizedDescription)
        }
        await control?.close()
        control = nil
    }

    func createBlock(cols: UInt16 = 80, rows: UInt16 = 24) async throws -> BlockInfo {
        let control = try requireControl()
        let info = try await control.call(.blockCreate(BlockCreate(cols: cols, rows: rows)), returning: BlockInfo.self)
        upsert(info)
        return info
    }

    func closeBlock(_ id: BlockID) async throws {
        let control = try requireControl()
        _ = try await control.call(.blockClose(BlockRef(block: id)), returning: EmptyResult.self)
        blocks.removeAll { $0.id == id }
    }

    func attach(_ id: BlockID, size: TerminalSize) async throws -> AttachResult {
        let control = try requireControl()
        return try await control.call(.blockAttach(BlockAttach(block: id, size: size)), returning: AttachResult.self)
    }

    private func refresh() async throws {
        let control = try requireControl()
        blocks = try await control.call(.blockList, returning: BlockListResult.self).blocks
    }

    private func apply(_ event: ServerEvent) async throws {
        switch event {
        case let .blockCreated(id), let .blockUpdated(id), let .blockExited(id, _):
            let control = try requireControl()
            upsert(try await control.call(.blockGet(BlockRef(block: id)), returning: BlockInfo.self))
        case let .blockClosed(id):
            blocks.removeAll { $0.id == id }
        case .unknown:
            break
        }
    }

    private func upsert(_ info: BlockInfo) {
        if let index = blocks.firstIndex(where: { $0.id == info.id }) {
            blocks[index] = info
        } else {
            blocks.append(info)
        }
    }

    private func requireControl() throws -> ControlClient {
        guard let control else { throw ClientError.disconnected("not connected") }
        return control
    }

    private static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }
}
