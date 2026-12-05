public struct BlockInfo: Hashable, Sendable, Codable, Identifiable {
    public var id: BlockID
    public var command: [String]
    /// Set by a client; shown instead of the title when not empty.
    public var name: String
    public var title: String
    public var pwd: String
    /// The PTY's foreground process (the shell, or the program it runs).
    public var process: String
    public var activity: Activity
    /// TCP ports the block's programs listen on, ascending; reachable through a tunnel.
    public var ports: [UInt16]
    public var cols: UInt16
    public var rows: UInt16
    public var state: BlockState
    public var exitCode: Int32?
    /// Unix time in milliseconds.
    public var createdAt: UInt64

    enum CodingKeys: String, CodingKey {
        case id, command, name, title, pwd, process, activity, ports, cols, rows, state
        case exitCode = "exit_code"
        case createdAt = "created_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(BlockID.self, forKey: .id)
        command = try c.decode([String].self, forKey: .command)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        title = try c.decode(String.self, forKey: .title)
        pwd = try c.decode(String.self, forKey: .pwd)
        process = try c.decodeIfPresent(String.self, forKey: .process) ?? ""
        activity = try c.decodeIfPresent(Activity.self, forKey: .activity) ?? Activity()
        ports = try c.decodeIfPresent([UInt16].self, forKey: .ports) ?? []
        cols = try c.decode(UInt16.self, forKey: .cols)
        rows = try c.decode(UInt16.self, forKey: .rows)
        state = try c.decode(BlockState.self, forKey: .state)
        exitCode = try c.decodeIfPresent(Int32.self, forKey: .exitCode)
        createdAt = try c.decode(UInt64.self, forKey: .createdAt)
    }

    /// What to call the block: its name, else its title, else its program.
    public var displayName: String {
        if !name.isEmpty { return name }
        if !title.isEmpty { return title }
        return process.isEmpty ? (command.first ?? "") : process
    }
}
