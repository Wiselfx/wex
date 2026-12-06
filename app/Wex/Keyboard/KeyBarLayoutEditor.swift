import SwiftUI

/// Shows, hides and orders the key bar's keys; makes, edits and deletes the user's keys.
struct KeyBarLayoutEditor: View {
    @Environment(TerminalSettings.self) private var settings
    @State private var editing: CustomKey?
    @State private var isConfirmingReset = false

    var body: some View {
        @Bindable var settings = settings
        List {
            Section {
                ForEach($settings.keyBarLayout.items) { $item in
                    row($item)
                }
                .onMove { settings.keyBarLayout.items.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { offsets in
                    for index in offsets {
                        if case let .custom(id) = settings.keyBarLayout.items[index].slot {
                            settings.keyBarLayout.remove(id)
                        }
                    }
                }
            } footer: {
                Text("Drag to reorder. The arrow joystick and the hide-keyboard key stay at the end.")
            }
            Section {
                Button("New Key…", systemImage: "plus") { editing = CustomKey() }
            } footer: {
                Text("A key sends a special key or text, with modifiers. With Return after it, typed text runs as a command.")
            }
            Section {
                Button("Restore Default Layout", role: .destructive) { isConfirmingReset = true }
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Key Bar Layout")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { key in
            CustomKeyEditor(key: key, isNew: settings.keyBarLayout.customKey(key.id) == nil) { saved in
                settings.keyBarLayout.update(saved)
            }
        }
        .confirmationDialog("Restore the default key bar layout?", isPresented: $isConfirmingReset, titleVisibility: .visible) {
            Button("Restore Default Layout", role: .destructive) { settings.keyBarLayout.restoreDefaults() }
        } message: {
            Text("Built-in keys return to their places. Keys made here are kept, hidden.")
        }
    }

    @ViewBuilder private func row(_ item: Binding<KeyBarLayout.Item>) -> some View {
        switch item.wrappedValue.slot {
        case let .key(key):
            Toggle(isOn: item.isShown) {
                label(key.title(symbols: true), key.name)
            }
            .deleteDisabled(true)
        case let .custom(id):
            if let custom = settings.keyBarLayout.customKey(id) {
                Toggle(isOn: item.isShown) {
                    Button {
                        editing = custom
                    } label: {
                        label(custom.title, custom.spokenName)
                    }
                    .foregroundStyle(.primary)
                }
            }
        }
    }

    private func label(_ cap: String, _ name: String) -> some View {
        HStack {
            Text(verbatim: cap)
                .font(.body.monospaced())
                .lineLimit(1)
                .frame(minWidth: 32)
                .foregroundStyle(.secondary)
            Text(verbatim: name)
                .lineLimit(1)
        }
    }
}
