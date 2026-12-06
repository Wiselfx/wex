/// A new block in a layout. Empty `command`: the login shell.
public struct BlockSpec: Hashable, Sendable, Encodable {
    public var command: [String]
    public var cwd: String?
    public var env: [String: String]
    /// The block's name.
    public var name: String?

    public init(command: [String] = [], cwd: String? = nil, env: [String: String] = [:], name: String? = nil) {
        self.command = command
        self.cwd = cwd
        self.env = env
        self.name = name
    }

    enum CodingKeys: String, CodingKey {
        case command, cwd, env, name
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if !command.isEmpty { try c.encode(command, forKey: .command) }
        try c.encodeIfPresent(cwd, forKey: .cwd)
        if !env.isEmpty { try c.encode(env, forKey: .env) }
        try c.encodeIfPresent(name, forKey: .name)
    }
}
