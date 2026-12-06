import SwiftUI
import WexProtocol

/// The server's blocks by what they need: waiting, failed, working, done. Idle blocks are
/// left out. Each row says how long its program has been in that state.
struct ActivityListView: View {
    let blocks: [BlockInfo]
    let open: (BlockInfo) -> Void
    @Environment(\.dismiss) private var dismiss

    private static let groups: [(Activity.State, LocalizedStringKey)] = [
        (.blocked, "Waiting"), (.error, "Failed"), (.working, "Working"), (.done, "Done"),
    ]

    @Environment(TerminalSettings.self) private var settings

    var body: some View {
        NavigationStack {
            List {
                ForEach(Self.groups.indices, id: \.self) { index in
                    let (state, title) = Self.groups[index]
                    let members = blocks
                        .filter { $0.activity.state == state }
                        .sorted { ($0.activity.since ?? 0) > ($1.activity.since ?? 0) }
                    if !members.isEmpty {
                        Section(title) {
                            ForEach(members) { block in
                                Button {
                                    dismiss()
                                    open(block)
                                } label: {
                                    row(block)
                                }
                                .foregroundStyle(.primary)
                            }
                        }
                    }
                }
            }
            .overlay {
                if !blocks.contains(where: { ($0.activity.state ?? .idle) != .idle }) {
                    ContentUnavailableView("Nothing to Report", systemImage: "checkmark.circle", description: Text("No program is working, waiting, done or failed."))
                }
            }
            .navigationTitle("Activity")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func row(_ block: BlockInfo) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(shownName(block))
                    .lineLimit(1)
                Spacer(minLength: 4)
                ActivityBadge(activity: block.activity)
            }
            if !block.activity.message.isEmpty {
                Text(block.activity.message)
                    .font(.caption)
                    .lineLimit(2)
                    .foregroundStyle(.secondary)
            }
            if let since = block.activity.sinceDate {
                Text(since, format: .relative(presentation: .named))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func shownName(_ block: BlockInfo) -> String {
        let name = block.displayName(preferringGenerated: settings.prefersGeneratedTitles)
        return name.isEmpty ? String(localized: "Terminal") : name
    }
}
