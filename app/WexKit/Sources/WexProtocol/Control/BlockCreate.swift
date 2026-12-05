public struct BlockCreate: Hashable, Sendable, Codable {
    /// Program and arguments; empty means the user's login shell.
    public var command: [String]
    public var cwd: String?
    public var env: [String: String]
    public var cols: UInt16
    public var rows: UInt16

    public init(command: [String] = [], cwd: String? = nil, env: [String: String] = [:], cols: UInt16, rows: UInt16) {
        self.command = command
        self.cwd = cwd
        self.env = env
        self.cols = cols
        self.rows = rows
    }

    enum CodingKeys: String, CodingKey {
        case command, cwd, env, cols, rows
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        command = try c.decodeIfPresent([String].self, forKey: .command) ?? []
        cwd = try c.decodeIfPresent(String.self, forKey: .cwd)
        env = try c.decodeIfPresent([String: String].self, forKey: .env) ?? [:]
        cols = try c.decode(UInt16.self, forKey: .cols)
        rows = try c.decode(UInt16.self, forKey: .rows)
    }

    // Matches the server: empty fields are omitted.
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if !command.isEmpty { try c.encode(command, forKey: .command) }
        try c.encodeIfPresent(cwd, forKey: .cwd)
        if !env.isEmpty { try c.encode(env, forKey: .env) }
        try c.encode(cols, forKey: .cols)
        try c.encode(rows, forKey: .rows)
    }
}
