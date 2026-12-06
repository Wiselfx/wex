import SwiftUI
import WexProtocol

/// One block in the activity view: program mark, title, the session it is in, how long its
/// status has held, its status, and, while it reports them, the program's own sentence and
/// progress. Read by VoiceOver as one element, the sentence as its value.
struct ActivityRow: View {
    let block: BlockInfo
    /// The session the block is in; nil when the list is already grouped by session.
    var sessionLabel: String?
    var needsAttention = false
    var isMuted = false
    /// The block is the one on screen.
    var isOpen = false
    @Environment(TerminalSettings.self) private var settings

    private var showsMessage: Bool {
        !block.activity.message.isEmpty && block.activity.effectiveState != .idle
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ProgramIcon(block: block, size: 18)
                .frame(width: 28, height: 28)
                .background(.quaternary, in: .rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if needsAttention {
                        Circle()
                            .fill(.tint)
                            .frame(width: 8, height: 8)
                            .accessibilityLabel("Unread")
                    }
                    Text(title)
                        .font(.subheadline)
                        .fontWeight(needsAttention ? .semibold : .regular)
                        .lineLimit(1)
                    if isMuted {
                        Image(systemName: "bell.slash")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Muted")
                    }
                    Spacer(minLength: 4)
                    ActivityBadge(activity: block.activity)
                }
                HStack {
                    if let sessionLabel {
                        Text(sessionLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if let since = block.activity.sinceDate {
                        ActivityAgeText(since: since)
                    }
                }
                if showsMessage {
                    ActivityMessageCapsule(message: block.activity.message)
                        .padding(.top, 3)
                }
                if let progress = block.activity.progress {
                    ProgressRail(
                        fraction: Double(progress) / 100, tint: block.activity.failed ? .red : .accentColor,
                        sheen: block.activity.effectiveState == .working
                    )
                    .padding(.top, 3)
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityValue(showsMessage ? Text(block.activity.message) : Text(""))
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }

    private var title: String {
        let name = block.displayName(preferringGenerated: settings.prefersGeneratedTitles)
        return name.isEmpty ? String(localized: "Shell") : name
    }
}
