import Ghostty
import SwiftUI

/// Chooses a theme for one appearance. Themes can be copied; imported and edited ones can
/// also be edited and deleted (context menu, swipe).
struct ThemePicker: View {
    @Environment(TerminalSettings.self) private var settings
    @Binding var selection: String
    /// The appearance this picker is for: new themes start dark or light.
    let dark: Bool
    @State private var isImporting = false
    @State private var editing: ThemeEditor.Mode?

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
                        Button("Delete", systemImage: "trash", role: .destructive) { settings.removeImportedTheme(named: theme.name) }
                        Button("Edit", systemImage: "slider.horizontal.3") { editing = .edit(theme) }
                    }
                }
                .contextMenu {
                    if settings.isImported(theme) {
                        Button("Edit", systemImage: "slider.horizontal.3") { editing = .edit(theme) }
                    }
                    Button("Duplicate", systemImage: "plus.square.on.square") { editing = .duplicate(theme) }
                    if settings.isImported(theme) {
                        Button("Delete", systemImage: "trash", role: .destructive) { settings.removeImportedTheme(named: theme.name) }
                    }
                }
            }
        }
        .navigationTitle("Theme")
        .toolbar {
            Menu("Add Theme", systemImage: "plus") {
                Button("New Theme", systemImage: "paintpalette") { editing = .new(dark: dark) }
                Button("Import Ghostty Theme", systemImage: "square.and.arrow.down") { isImporting = true }
            }
        }
        .sheet(isPresented: $isImporting) {
            ThemeImportView { selection = $0 }
        }
        .sheet(item: $editing) { mode in
            ThemeEditor(mode: mode) { name in
                // New and copied themes are chosen; an edit keeps the current choice.
                if case .edit = mode { return }
                selection = name
            }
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
