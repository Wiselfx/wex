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
        displayName(preferringGenerated: false)
    }

    /// What to call the block. With `preferringGenerated`, a title set while a shell is in
    /// the foreground (a prompt's title) gives way to the program and its directory; names
    /// given to the block, and titles programs set for themselves, still show.
    public func displayName(preferringGenerated: Bool) -> String {
        if !name.isEmpty { return name }
        if !title.isEmpty, !(preferringGenerated && isShellInForeground) { return title }
        return preferringGenerated ? generatedName : program
    }

    /// The program and the last part of its directory: `vim · project`.
    public var generatedName: String {
        let directory = pwd.split(separator: "/").last.map(String.init) ?? (pwd.isEmpty ? "" : "/")
        return directory.isEmpty ? program : "\(program) · \(directory)"
    }

    private var program: String {
        process.isEmpty ? (command.first.map { String($0.split(separator: "/").last ?? "") } ?? "") : process
    }

    /// The foreground process is a shell: a title now is the prompt's.
    private var isShellInForeground: Bool {
        Self.shells.contains(process.hasPrefix("-") ? String(process.dropFirst()) : process)
    }

    private static let shells: Set<String> = [
        "sh", "bash", "zsh", "fish", "dash", "ksh", "mksh", "tcsh", "csh", "nu", "elvish", "xonsh", "pwsh", "ash",
    ]
}
