import SwiftUI

/// The keys of a key bar group: show or hide each, reorder, restore the group's defaults.
struct KeyBarGroupEditor: View {
    let title: LocalizedStringKey
    @Binding var items: [KeyBarGroupItem]
    let defaults: [KeyBarGroupItem]
    /// The cap and the spoken name of a key.
    let describe: (String) -> (cap: String, name: String)
    @State private var isConfirmingReset = false

    var body: some View {
        List {
            Section {
                ForEach($items) { $item in
                    let description = describe(item.key)
                    Toggle(isOn: $item.isShown) {
                        HStack {
                            Text(verbatim: description.cap)
                                .font(.body.monospaced())
                                .frame(minWidth: 40, alignment: .leading)
                                .foregroundStyle(.secondary)
                            Text(verbatim: description.name)
                        }
                    }
                }
                .onMove { items.move(fromOffsets: $0, toOffset: $1) }
            } footer: {
                Text("Shown keys follow the group's cap in the key bar, in this order. Tapping the cap collapses the group.")
            }
            Section {
                Button("Restore Default Keys", role: .destructive) { isConfirmingReset = true }
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Restore the group's default keys?", isPresented: $isConfirmingReset, titleVisibility: .visible) {
            Button("Restore Default Keys", role: .destructive) { items = defaults }
        }
    }
}
