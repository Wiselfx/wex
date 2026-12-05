import SwiftUI

/// Shows, hides and orders the key bar's keys.
struct KeyBarLayoutEditor: View {
    @Environment(TerminalSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        List {
            Section {
                ForEach($settings.keyBarLayout.items) { $item in
                    Toggle(isOn: $item.isShown) {
                        HStack {
                            Text(verbatim: item.key.title(symbols: true))
                                .font(.body.monospaced())
                                .frame(minWidth: 32)
                                .foregroundStyle(.secondary)
                            Text(item.key.name)
                        }
                    }
                }
                .onMove { settings.keyBarLayout.items.move(fromOffsets: $0, toOffset: $1) }
            } footer: {
                Text("Drag to reorder. The arrow joystick and the hide-keyboard key stay at the end.")
            }
            Section {
                Button("Restore Default Layout") { settings.keyBarLayout.items = KeyBarLayout.standard.items }
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Key Bar Layout")
        .navigationBarTitleDisplayMode(.inline)
    }
}
