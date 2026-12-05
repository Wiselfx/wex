import SwiftUI

/// The key bar's character keys: add, remove, reorder.
struct KeyBarCharactersEditor: View {
    @Environment(TerminalSettings.self) private var settings
    @State private var new = ""

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("Character or Text", text: $new)
                        .font(.body.monospaced())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit(add)
                    Button("Add", action: add)
                        .disabled(trimmed.isEmpty || settings.keyBarLayout.characters.contains(trimmed))
                }
            } footer: {
                Text("A key types its text as written. Several characters make one key.")
            }
            Section {
                ForEach(settings.keyBarLayout.characters, id: \.self) { character in
                    Text(verbatim: character)
                        .font(.body.monospaced())
                }
                .onDelete { settings.keyBarLayout.characters.remove(atOffsets: $0) }
                .onMove { settings.keyBarLayout.characters.move(fromOffsets: $0, toOffset: $1) }
            }
            Section {
                Button("Restore Default Characters") { settings.keyBarLayout.characters = KeyBarLayout.defaultCharacters }
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Characters")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var trimmed: String {
        new.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func add() {
        let text = trimmed
        guard !text.isEmpty, !settings.keyBarLayout.characters.contains(text) else { return }
        settings.keyBarLayout.characters.append(text)
        new = ""
    }
}
