import Ghostty
import SwiftUI

/// Chooses a theme for one appearance. Imported themes can be removed by swiping.
struct ThemePicker: View {
    @Environment(TerminalSettings.self) private var settings
    @Binding var selection: String
    @State private var isImporting = false

    var body: some View {
        List {
            ForEach(settings.themes) { theme in
                Button { selection = theme.name } label: {
                    HStack {
                        ThemeSwatch(theme: theme)
                        Text(theme.name)
                            .foregroundStyle(.primary)
                        Spacer()
                        if theme.name == selection {
                            Image(systemName: "checkmark")
                                .foregroundStyle(.tint)
                                .accessibilityLabel("Selected")
                        }
                    }
                }
                .swipeActions {
                    if settings.isImported(theme) {
                        Button("Remove", role: .destructive) { settings.removeImportedTheme(named: theme.name) }
                    }
                }
            }
        }
        .navigationTitle("Theme")
        .toolbar {
            Button("Import Ghostty Theme", systemImage: "square.and.arrow.down") { isImporting = true }
        }
        .sheet(isPresented: $isImporting) {
            ThemeImportView { selection = $0 }
        }
    }
}

/// Background with a strip of the eight normal ANSI colors.
struct ThemeSwatch: View {
    let theme: TerminalTheme

    var body: some View {
        HStack(spacing: 2) {
            ForEach(1..<7, id: \.self) { index in
                Circle()
                    .fill(Color(theme.palette[index]))
                    .frame(width: 6, height: 6)
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 24)
        .background(Color(theme.background), in: .rect(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(.separator, lineWidth: 0.5))
        .accessibilityHidden(true)
    }
}

/// Pastes the text of a Ghostty theme file.
private struct ThemeImportView: View {
    @Environment(TerminalSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    let imported: (String) -> Void
    @State private var name = ""
    @State private var text = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                Section {
                    TextEditor(text: $text)
                        .font(.footnote.monospaced())
                        .frame(minHeight: 200)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Theme File")
                } footer: {
                    Text(error ?? "Ghostty format: background, foreground, cursor-color, palette = N=#rrggbb.")
                        .foregroundStyle(error == nil ? Color.secondary : Color.red)
                }
            }
            .navigationTitle("Import Theme")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import", action: save)
                        .disabled(name.isEmpty || text.isEmpty)
                }
                ToolbarItem(placement: .bottomBar) {
                    Button("Paste", systemImage: "doc.on.clipboard") { text = UIPasteboard.general.string ?? text }
                }
            }
        }
    }

    private func save() {
        do throws(TerminalTheme.ParseError) {
            try settings.importTheme(text, name: name)
            imported(name)
            dismiss()
        } catch {
            switch error {
            case let .missing(key): self.error = "Missing \(key)."
            case let .badLine(line): self.error = "Line \(line) is not key = value."
            }
        }
    }
}
