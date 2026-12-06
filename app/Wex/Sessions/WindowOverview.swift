import SwiftUI
import WexProtocol

/// Every window of the server's sessions as cards, by session. Tapping a card shows its
/// focused pane.
struct WindowOverview: View {
    let sessions: [SessionView]
    let blocks: [BlockInfo]
    let current: BlockID
    let open: (BlockID) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], alignment: .leading, spacing: 18) {
                    ForEach(sessions) { session in
                        Section {
                            ForEach(session.windows) { window in
                                Button {
                                    dismiss()
                                    open(window.focusedBlock)
                                } label: {
                                    WindowCard(window: window, blocks: blocks, isCurrent: window.layout.blocks.contains(current))
                                }
                                .buttonStyle(.plain)
                            }
                        } header: {
                            Text(session.label)
                                .font(.headline)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 6)
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("Windows")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
