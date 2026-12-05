import Ghostty
import SwiftUI

/// Creates, edits or copies a theme: name, background, foreground, cursor and the 16 ANSI
/// colors, with a live preview. Saved themes are stored as Ghostty theme text.
struct ThemeEditor: View {
    enum Mode: Hashable, Identifiable {
        case new(dark: Bool)
        case edit(TerminalTheme)
        case duplicate(TerminalTheme)

        var id: Self { self }
    }

    @Environment(TerminalSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    let mode: Mode
    /// Called with the saved theme's name.
    let saved: (String) -> Void
    @State private var draft: TerminalTheme
    @State private var confirmsDelete = false

    init(mode: Mode, saved: @escaping (String) -> Void) {
        self.mode = mode
        self.saved = saved
        var draft: TerminalTheme
        switch mode {
        case let .new(dark):
            draft = dark ? .wexDark : .wexLight
            draft.name = dark ? String(localized: "Untitled Dark Theme") : String(localized: "Untitled Light Theme")
        case let .edit(theme):
            draft = theme
        case let .duplicate(theme):
            draft = theme
            draft.name = String(localized: "\(theme.name) Copy")
        }
        _draft = State(initialValue: draft)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ThemePreview(theme: draft)
                        .listRowInsets(EdgeInsets())
                }
                Section {
                    TextField("Name", text: $draft.name)
                        .autocorrectionDisabled()
                } footer: {
                    if let problem {
                        Text(problem)
                            .foregroundStyle(.red)
                    }
                }
                Section("Colors") {
                    ThemeColorRow("Background", color: $draft.background)
                    ThemeColorRow("Foreground", color: $draft.foreground)
                    Toggle("Cursor Color", isOn: hasCursor)
                    if let cursor = draft.cursor {
                        ThemeColorRow("Cursor", color: Binding { cursor } set: { draft.cursor = $0 })
                    }
                }
                Section {
                    OptionalThemeColorRow("Cursor Text", color: $draft.highlights.cursorText, initial: draft.background)
                    OptionalThemeColorRow("Selection Background", color: $draft.highlights.selectionBackground, initial: draft.palette[4])
                    if draft.highlights.selectionBackground != nil {
                        OptionalThemeColorRow("Selection Text", color: $draft.highlights.selectionForeground, initial: draft.foreground)
                    }
                } header: {
                    Text("Highlights")
                } footer: {
                    Text("Off: the character under a block cursor takes the background color, and selected text swaps its colors.")
                }
                Section {
                    ForEach(0..<8, id: \.self) { index in
                        ThemeColorRow(Self.colorNames[index], index: index, color: $draft.palette[index])
                    }
                } header: {
                    Text("Normal Colors (0–7)")
                }
                Section {
                    ForEach(8..<16, id: \.self) { index in
                        ThemeColorRow(Self.colorNames[index], index: index, color: $draft.palette[index])
                    }
                } header: {
                    Text("Bright Colors (8–15)")
                }
                if case .edit = mode {
                    Section {
                        Button("Delete Theme", role: .destructive) { confirmsDelete = true }
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", role: .confirm, action: save)
                        .disabled(problem != nil)
                }
            }
            .confirmationDialog("Delete \(original ?? draft.name)?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                Button("Delete Theme", role: .destructive, action: delete)
            } message: {
                Text("Appearances using it return to the default theme.")
            }
        }
    }

    private static let colorNames: [LocalizedStringResource] = [
        "Black", "Red", "Green", "Yellow", "Blue", "Magenta", "Cyan", "White",
        "Bright Black", "Bright Red", "Bright Green", "Bright Yellow",
        "Bright Blue", "Bright Magenta", "Bright Cyan", "Bright White",
    ]

    private var title: LocalizedStringKey {
        switch mode {
        case .new: "New Theme"
        case .edit: "Edit Theme"
        case .duplicate: "Duplicate Theme"
        }
    }

    /// The stored theme's name when editing.
    private var original: String? {
        if case let .edit(theme) = mode { theme.name } else { nil }
    }

    private var problem: String? {
        settings.problem(withThemeName: draft.name, original: original)
    }

    private var hasCursor: Binding<Bool> {
        Binding { draft.cursor != nil } set: { draft.cursor = $0 ? draft.foreground : nil }
    }

    private func save() {
        var theme = draft
        theme.name = theme.name.trimmingCharacters(in: .whitespaces)
        settings.saveTheme(theme, replacing: original)
        saved(theme.name)
        dismiss()
    }

    private func delete() {
        if let original { settings.removeImportedTheme(named: original) }
        dismiss()
    }
}
