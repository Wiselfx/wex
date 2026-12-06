import Foundation

/// Anything the server sends on the control socket.
public enum ServerMessage: Sendable {
    /// A response; decode a success with ``decodeResult(_:from:)``.
    case response(id: UInt64, outcome: Result<Data, ServerError>)
    case event(seq: UInt64, ServerEvent)

    /// Parses one control-socket text message.
    public static func parse(_ data: Data) throws -> ServerMessage {
        let decoder = JSONDecoder()
        let envelope = try decoder.decode(Envelope.self, from: data)
        if let event = envelope.event, let seq = envelope.seq {
            return .event(seq: seq, try Self.event(named: event, in: data, decoder: decoder))
        }
        guard let id = envelope.id else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "neither a response nor an event"))
        }
        if let error = envelope.error {
            return .response(id: id, outcome: .failure(error))
        }
        return .response(id: id, outcome: .success(data))
    }

    /// Decodes the `result` of a successful response message.
    public static func decodeResult<T: Decodable>(_ type: T.Type, from message: Data) throws -> T {
        try JSONDecoder().decode(ResultEnvelope<T>.self, from: message).result
    }

    private static func event(named name: String, in data: Data, decoder: JSONDecoder) throws -> ServerEvent {
        switch name {
        case "block.created":
            .blockCreated(try decoder.decode(EventEnvelope<BlockRef>.self, from: data).data.block)
        case "block.updated":
            .blockUpdated(try decoder.decode(EventEnvelope<BlockRef>.self, from: data).data.block)
        case "block.closed":
            .blockClosed(try decoder.decode(EventEnvelope<BlockRef>.self, from: data).data.block)
        case "block.notification":
            try decoder.decode(EventEnvelope<NotificationData>.self, from: data).data.event
        case "block.bell":
            .blockBell(try decoder.decode(EventEnvelope<BlockRef>.self, from: data).data.block)
        case "block.focus":
            .blockFocus(try decoder.decode(EventEnvelope<BlockRef>.self, from: data).data.block)
        case "block.exited":
            try decoder.decode(EventEnvelope<ExitedData>.self, from: data).data.event
        case "session.created":
            .sessionCreated(try decoder.decode(EventEnvelope<SessionRef>.self, from: data).data.session)
        case "session.destroyed":
            .sessionDestroyed(try decoder.decode(EventEnvelope<SessionRef>.self, from: data).data.session)
        case "session.view_changed":
            try decoder.decode(EventEnvelope<ViewChangedData>.self, from: data).data.event
        default:
            .unknown(name)
        }
    }

    private struct Envelope: Decodable {
        var id: UInt64?
        var error: ServerError?
        var event: String?
        var seq: UInt64?
    }

    private struct ResultEnvelope<T: Decodable>: Decodable {
        var result: T
    }

    private struct EventEnvelope<T: Decodable>: Decodable {
        var data: T
    }

    private struct NotificationData: Decodable {
        var block: BlockID
        var title: String
        var body: String

        var event: ServerEvent { .blockNotification(block, title: title, body: body) }
    }

    private struct ViewChangedData: Decodable {
        var session: SessionID
        var revision: UInt64

        var event: ServerEvent { .sessionViewChanged(session, revision: revision) }
    }

    private struct ExitedData: Decodable {
        var block: BlockID
        var exitCode: Int32

        var event: ServerEvent { .blockExited(block, exitCode: exitCode) }

        enum CodingKeys: String, CodingKey {
            case block
            case exitCode = "exit_code"
        }
    }
}
