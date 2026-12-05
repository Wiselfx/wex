import Foundation
import Ghostty
import Observation

/// Terminal and keyboard preferences, stored in user defaults.
@MainActor
@Observable
final class TerminalSettings {
    var fontFamily: TerminalFontFamily {
        didSet { defaults.set(fontFamily.rawValue, forKey: Key.fontFamily) }
    }

    var fontSize: Double {
        didSet { defaults.set(fontSize, forKey: Key.fontSize) }
    }

    var cursorStyle: TerminalPreferences.CursorStyle {
        didSet { defaults.set(cursorStyle.rawValue, forKey: Key.cursorStyle) }
    }

    var cursorBlink: TerminalPreferences.CursorBlink {
        didSet { defaults.set(cursorBlink.rawValue, forKey: Key.cursorBlink) }
    }

    var smoothScrolling: Bool {
        didSet { defaults.set(smoothScrolling, forKey: Key.smoothScrolling) }
    }

    var opensKeyboardOnTap: Bool {
        didSet { defaults.set(opensKeyboardOnTap, forKey: Key.opensKeyboardOnTap) }
    }

    var copiesOnSelect: Bool {
        didSet { defaults.set(copiesOnSelect, forKey: Key.copiesOnSelect) }
    }

    var keyBarHaptics: Bool {
        didSet { defaults.set(keyBarHaptics, forKey: Key.keyBarHaptics) }
    }

    /// Theme names for each system appearance.
    var darkTheme: String {
        didSet { defaults.set(darkTheme, forKey: Key.darkTheme) }
    }

    var lightTheme: String {
        didSet { defaults.set(lightTheme, forKey: Key.lightTheme) }
    }

    /// Imported themes: name to Ghostty theme text.
    private(set) var importedThemes: [String: String] {
        didSet { defaults.set(importedThemes, forKey: Key.importedThemes) }
    }

    var font: TerminalFont { TerminalFont(family: fontFamily, size: fontSize) }

    /// Built-in themes, then imported ones by name.
    var themes: [TerminalTheme] {
        let imported = importedThemes.keys.sorted().compactMap { name in
            importedThemes[name].flatMap { try? TerminalTheme(ghostty: $0, name: name) }
        }
        return TerminalTheme.builtin + imported.filter { theme in !TerminalTheme.builtin.contains { $0.name == theme.name } }
    }

    func theme(dark: Bool) -> TerminalTheme {
        let name = dark ? darkTheme : lightTheme
        return themes.first { $0.name == name } ?? (dark ? .wexDark : .wexLight)
    }

    /// Stores a Ghostty theme file under `name`, replacing one of that name.
    func importTheme(_ text: String, name: String) throws(TerminalTheme.ParseError) {
        _ = try TerminalTheme(ghostty: text, name: name)
        importedThemes[name] = text
    }

    func removeImportedTheme(named name: String) {
        importedThemes[name] = nil
    }

    func isImported(_ theme: TerminalTheme) -> Bool {
        importedThemes[theme.name] != nil
    }

    var preferences: TerminalPreferences {
        TerminalPreferences(
            cursorStyle: cursorStyle, cursorBlink: cursorBlink, smoothScrolling: smoothScrolling,
            opensKeyboardOnTap: opensKeyboardOnTap, copiesOnSelect: copiesOnSelect
        )
    }

    @ObservationIgnored private let defaults: UserDefaults

    private enum Key {
        static let fontFamily = "terminal.fontFamily"
        static let fontSize = "terminal.fontSize"
        static let cursorStyle = "terminal.cursorStyle"
        static let cursorBlink = "terminal.cursorBlink"
        static let smoothScrolling = "terminal.smoothScrolling"
        static let opensKeyboardOnTap = "keyboard.opensOnTap"
        static let copiesOnSelect = "selection.copiesOnSelect"
        static let keyBarHaptics = "keyboard.keyBarHaptics"
        static let darkTheme = "theme.dark"
        static let lightTheme = "theme.light"
        static let importedThemes = "theme.imported"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.fontSize: 13.0,
            Key.smoothScrolling: true,
            Key.opensKeyboardOnTap: true,
            Key.keyBarHaptics: true,
        ])
        fontFamily = defaults.string(forKey: Key.fontFamily).flatMap(TerminalFontFamily.init) ?? .jetBrainsMono
        fontSize = defaults.double(forKey: Key.fontSize)
        cursorStyle = defaults.string(forKey: Key.cursorStyle).flatMap(TerminalPreferences.CursorStyle.init) ?? .program
        cursorBlink = defaults.string(forKey: Key.cursorBlink).flatMap(TerminalPreferences.CursorBlink.init) ?? .program
        smoothScrolling = defaults.bool(forKey: Key.smoothScrolling)
        opensKeyboardOnTap = defaults.bool(forKey: Key.opensKeyboardOnTap)
        copiesOnSelect = defaults.bool(forKey: Key.copiesOnSelect)
        keyBarHaptics = defaults.bool(forKey: Key.keyBarHaptics)
        darkTheme = defaults.string(forKey: Key.darkTheme) ?? TerminalTheme.wexDark.name
        lightTheme = defaults.string(forKey: Key.lightTheme) ?? TerminalTheme.wexLight.name
        importedThemes = defaults.dictionary(forKey: Key.importedThemes) as? [String: String] ?? [:]
    }
}
