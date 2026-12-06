import SwiftUI

/// Makes or edits a key bar key: label, modifiers, a special key or text, Return after.
struct CustomKeyEditor: View {
    @State var key: CustomKey
    let isNew: Bool
    let save: (CustomKey) -> Void
    @Environment(\.dismiss) private var dismiss

    private enum Sends: Hashable { case text, special }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Label", text: $key.label, prompt: Text(verbatim: key.title))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                } footer: {
                    Text("Without a label, the key shows what it sends.")
                }
                Section("Modifiers") {
                    Toggle("Control", isOn: $key.control)
                    Toggle("Option", isOn: $key.alt)
                    Toggle("Shift", isOn: $key.shift)
                }
                Section {
                    Picker("Sends", selection: sends) {
                        Text("Text").tag(Sends.text)
                        Text("Special Key").tag(Sends.special)
                    }
                    .pickerStyle(.segmented)
                    if key.special == nil {
                        TextField("Text", text: $key.text, axis: .vertical)
                            .font(.body.monospaced())
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    } else {
                        Picker("Key", selection: special) {
                            ForEach(CustomKey.Special.allCases) { special in
                                Text(verbatim: "\(special.symbol)  \(special.name)").tag(special)
                            }
                        }
                    }
                    Toggle("Press Return After", isOn: $key.runsCommand)
                } footer: {
                    Text("Modifiers apply to every character of the text.")
                }
            }
            .navigationTitle(isNew ? "New Key" : "Edit Key")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save(key)
                        dismiss()
                    }
                    .disabled(key.isEmpty)
                }
            }
        }
    }

    private var sends: Binding<Sends> {
        Binding {
            key.special == nil ? .text : .special
        } set: { value in
            key.special = value == .text ? nil : (key.special ?? .escape)
        }
    }

    private var special: Binding<CustomKey.Special> {
        Binding { key.special ?? .escape } set: { key.special = $0 }
    }
}
