import SwiftUI
import WexProtocol

/// The mark of the program running in a block: a brand mark (Simple Icons, CC0) for known
/// tools and coding agents, a letter for agents without one, a symbol otherwise.
struct ProgramIcon: View {
    let block: BlockInfo
    var size: CGFloat = 22

    var body: some View {
        Group {
            switch Self.mark(for: block) {
            case let .asset(name, color):
                Image("Programs/\(name)")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(color.map { Color(hex: $0) } ?? .primary)
            case let .letter(text):
                Text(verbatim: text)
                    .font(.system(size: size * 0.8, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)
            case let .symbol(name):
                Image(systemName: name)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    enum Mark: Equatable {
        /// Asset name and brand color (hex), or nil for the primary color.
        case asset(String, UInt32?)
        case letter(String)
        case symbol(String)
    }

    /// Looks at the program's own report (`activity.app`) first, then the foreground process.
    static func mark(for block: BlockInfo) -> Mark {
        for name in [block.activity.app, block.process, block.command.first.map { ($0 as NSString).lastPathComponent } ?? ""] {
            let key = name.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "-"))
            if let mark = marks[key] { return mark }
        }
        return block.state == .exited ? .symbol("stop.circle") : .symbol("apple.terminal")
    }

    private static let marks: [String: Mark] = {
        var m: [String: Mark] = [:]
        func add(_ names: [String], _ mark: Mark) { for n in names { m[n] = mark } }
        add(["claude", "claude-code"], .asset("claude", 0xD97757))
        add(["codex", "codex-cli"], .asset("openai", nil))
        add(["gemini", "gemini-cli"], .asset("googlegemini", 0x8E75B2))
        add(["cursor-agent", "cursor"], .asset("cursor", nil))
        add(["ollama"], .asset("ollama", nil))
        add(["pi"], .letter("π"))
        add(["opencode"], .letter("O"))
        add(["aider"], .letter("A"))
        add(["amp"], .letter("A"))
        add(["goose"], .letter("G"))
        add(["crush"], .letter("C"))
        add(["nvim", "neovim"], .asset("neovim", 0x57A143))
        add(["vim", "vi", "view"], .asset("vim", 0x019733))
        add(["python", "python3", "ipython", "uv"], .asset("python", 0x3776AB))
        add(["node", "npm", "npx", "pnpm", "yarn"], .asset("nodedotjs", 0x5FA04E))
        add(["cargo", "rustc", "rustup"], .asset("rust", nil))
        add(["docker", "docker-compose"], .asset("docker", 0x2496ED))
        add(["git", "lazygit", "tig"], .asset("git", 0xF05032))
        add(["gh"], .asset("github", nil))
        add(["go"], .asset("go", 0x00ADD8))
        add(["htop"], .asset("htop", nil))
        add(["btop", "top", "glances"], .symbol("chart.bar.xaxis"))
        add(["ssh", "mosh", "mosh-client"], .symbol("network"))
        add(["less", "more", "man", "bat"], .symbol("doc.text"))
        add(["make", "just", "ninja", "cmake"], .symbol("hammer"))
        add(["tmux", "zellij", "screen"], .symbol("rectangle.split.2x2"))
        add(["bash", "zsh", "fish", "sh", "dash", "nu", "elvish", "xonsh", "login"], .symbol("apple.terminal"))
        return m
    }()
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
