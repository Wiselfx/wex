import SwiftUI
import WexProtocol

/// The mark of the program running in a block: a brand mark (Simple Icons) for known tools
/// and coding agents, a letter for agents without one, a symbol otherwise.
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
        for (asset, color, names) in ProgramMarks.assets {
            for name in names.split(separator: " ") { m[name.lowercased()] = .asset(asset, color) }
        }
        func add(_ names: [String], _ mark: Mark) { for n in names { m[n] = mark } }
        // Coding agents without a mark in the set.
        add(["pi"], .letter("π"))
        add(["opencode"], .letter("O"))
        add(["aider"], .letter("A"))
        add(["amp"], .letter("A"))
        add(["goose"], .letter("G"))
        add(["crush"], .letter("C"))
        add(["droid"], .letter("D"))
        add(["kiro", "kiro-cli"], .letter("K"))
        add(["kimi"], .letter("K"))
        add(["grok"], .letter("X"))
        add(["qwen"], .letter("Q"))
        add(["junie"], .letter("J"))
        // Tools: SF Symbols.
        add(["btop", "top", "glances", "bottom", "btm"], .symbol("chart.bar.xaxis"))
        add(["ssh", "mosh", "mosh-client", "et"], .symbol("network"))
        add(["less", "more", "man", "bat", "glow"], .symbol("doc.text"))
        add(["tail", "journalctl", "lnav"], .symbol("text.alignleft"))
        add(["just", "ninja", "cmake", "task"], .symbol("hammer"))
        add(["zellij", "screen"], .symbol("rectangle.split.2x2"))
        add(["yazi", "ranger", "lf", "nnn", "mc", "broot"], .symbol("folder"))
        add(["curl", "wget", "xh", "http"], .symbol("arrow.down.circle"))
        add(["sleep", "caffeinate"], .symbol("moon.zzz"))
        add(["nano", "micro", "kak", "emacs"], .symbol("pencil.line"))
        add(["rsync", "rclone", "scp"], .symbol("arrow.triangle.2.circlepath"))
        add(["fish", "sh", "dash", "elvish", "xonsh", "login", "ksh", "tcsh"], .symbol("apple.terminal"))
        return m
    }()
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
