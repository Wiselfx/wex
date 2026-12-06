import SwiftUI
import WexProtocol

/// One block in a server's list: program mark, name, activity, directory, listening ports.
struct BlockRow: View {
    let block: BlockInfo
    var forwarded: Set<UInt16> = []
    var needsAttention = false
    var isMuted = false
    /// Panes in the row's window; shown when more than one.
    var panes = 1

    /// The status kind is set to show in lists.
    private var showsStatus: Bool {
        block.activity.state.flatMap { AlertKind($0) }?.showsInList ?? true
    }

    @Environment(TerminalSettings.self) private var settings

    var body: some View {
        HStack(spacing: 12) {
            ProgramIcon(block: block)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if needsAttention {
                        Circle()
                            .fill(.tint)
                            .frame(width: 8, height: 8)
                            .accessibilityLabel("Unread")
                    }
                    Text(title)
                        .lineLimit(1)
                        .fontWeight(needsAttention ? .semibold : .regular)
                    if isMuted {
                        Image(systemName: "bell.slash")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Muted")
                    }
                    Spacer(minLength: 4)
                    if panes > 1 {
                        Label("\(panes)", systemImage: "rectangle.split.2x1")
                            .labelStyle(.titleAndIcon)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("\(panes) panes")
                    }
                    if showsStatus {
                        ActivityBadge(activity: block.activity)
                    }
                }
                if !block.activity.message.isEmpty, block.activity.state != .idle {
                    Text(block.activity.message)
                        .font(.caption)
                        .lineLimit(2)
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Text(directory)
                        .lineLimit(1)
                        .truncationMode(.head)
                    Spacer()
                    if let code = block.exitCode {
                        Text("Exited \(code)")
                    } else if !block.process.isEmpty {
                        Text(block.process)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                if !block.ports.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(block.ports.prefix(4), id: \.self) { port in
                            PortLabel(port: port, isForwarded: forwarded.contains(port))
                        }
                    }
                    .foregroundStyle(.secondary)
                }
                if let progress = block.activity.progress {
                    ProgressRail(
                        fraction: Double(progress) / 100, tint: block.activity.failed ? .red : .accentColor,
                        sheen: block.activity.effectiveState == .working
                    )
                }
            }
        }
        .padding(.vertical, 2)
    }

    private var title: String {
        let name = block.displayName(preferringGenerated: settings.prefersGeneratedTitles)
        return name.isEmpty ? String(localized: "Shell") : name
    }

    /// The working directory with the home directory shortened to `~`.
    private var directory: String {
        let pwd = block.pwd
        for prefix in ["/home/", "/Users/"] where pwd.hasPrefix(prefix) {
            let rest = pwd.dropFirst(prefix.count)
            if let slash = rest.firstIndex(of: "/") { return "~" + rest[slash...] }
            return "~"
        }
        return pwd.isEmpty ? block.command.joined(separator: " ") : pwd
    }
}
