import Foundation

/// What a block's program says it is doing: program status (OSC 7501) and progress
/// (OSC 9;4). `app` and `message` are untrusted program text, already cleaned of control
/// and formatting characters by the server.
public struct Activity: Hashable, Sendable, Codable {
    public enum State: String, Hashable, Sendable, Codable {
        case idle, working, done, blocked, error
    }

    /// What a blocked program needs.
    public enum Need: String, Hashable, Sendable, Codable {
        case permission, question, auth
    }

    public var state: State?
    public var need: Need?
    public var app: String
    public var message: String
    /// Percent done; nil when none or indeterminate.
    public var progress: UInt8?
    public var busy: Bool
    public var failed: Bool
    /// When `state` last changed, Unix milliseconds on the server's clock.
    public var since: UInt64?

    public init(state: State? = nil, need: Need? = nil, app: String = "", message: String = "", progress: UInt8? = nil, busy: Bool = false, failed: Bool = false, since: UInt64? = nil) {
        self.state = state
        self.need = need
        self.app = app
        self.message = message
        self.progress = progress
        self.busy = busy
        self.failed = failed
        self.since = since
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Unknown states and needs (newer servers) read as absent.
        state = (try? c.decodeIfPresent(State.self, forKey: .state)) ?? nil
        need = (try? c.decodeIfPresent(Need.self, forKey: .need)) ?? nil
        app = try c.decodeIfPresent(String.self, forKey: .app) ?? ""
        message = try c.decodeIfPresent(String.self, forKey: .message) ?? ""
        progress = try c.decodeIfPresent(UInt8.self, forKey: .progress)
        busy = try c.decodeIfPresent(Bool.self, forKey: .busy) ?? false
        failed = try c.decodeIfPresent(Bool.self, forKey: .failed) ?? false
        since = try c.decodeIfPresent(UInt64.self, forKey: .since)
    }

    /// When `state` began, if the server said.
    public var sinceDate: Date? {
        since.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000) }
    }

    public var isEmpty: Bool { self == Activity() }
}
