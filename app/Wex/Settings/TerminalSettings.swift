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

    /// The software keyboard corrects and predicts words.
    var autocorrects: Bool {
        didSet { defaults.set(autocorrects, forKey: Key.autocorrects) }
    }

    /// Returning to a terminal whose keyboard was up brings it back.
    var keepsKeyboardOpen: Bool {
        didSet { defaults.set(keepsKeyboardOpen, forKey: Key.keepsKeyboardOpen) }
    }

    /// Hardware keyboards: held special keys and shortcuts repeat.
    var hardwareKeyRepeats: Bool {
        didSet { defaults.set(hardwareKeyRepeats, forKey: Key.hardwareKeyRepeats) }
    }

    /// Held letters repeat instead of showing their accented forms.
    var hardwareRepeatsLetters: Bool {
        didSet { defaults.set(hardwareRepeatsLetters, forKey: Key.hardwareRepeatsLetters) }
    }

    /// Seconds.
    var hardwareRepeatDelay: Double {
        didSet { defaults.set(hardwareRepeatDelay, forKey: Key.hardwareRepeatDelay) }
    }

    /// Seconds.
    var hardwareRepeatInterval: Double {
        didSet { defaults.set(hardwareRepeatInterval, forKey: Key.hardwareRepeatInterval) }
    }

    /// Seconds.
    var joystickDelay: Double {
        didSet { defaults.set(joystickDelay, forKey: Key.joystickDelay) }
    }

    /// Seconds.
    var joystickVerticalInterval: Double {
        didSet { defaults.set(joystickVerticalInterval, forKey: Key.joystickVerticalInterval) }
    }

    /// Seconds.
    var joystickHorizontalInterval: Double {
        didSet { defaults.set(joystickHorizontalInterval, forKey: Key.joystickHorizontalInterval) }
    }

    /// Key caps show symbols (⌃ ⌥ ⇧) instead of abbreviated names.
    var keyBarSymbols: Bool {
        didSet { defaults.set(keyBarSymbols, forKey: Key.keyBarSymbols) }
    }

    var keyBarLayout: KeyBarLayout {
        didSet { defaults.set(try? JSONEncoder().encode(keyBarLayout), forKey: Key.keyBarLayout) }
    }

    var keyRepeat: KeyRepeat {
        KeyRepeat(
            isOn: hardwareKeyRepeats,
            repeatsLetters: hardwareKeyRepeats && hardwareRepeatsLetters,
            delay: .milliseconds(Int(hardwareRepeatDelay * 1000)),
            interval: .milliseconds(Int(hardwareRepeatInterval * 1000))
        )
    }

    var joystick: JoystickTiming {
        JoystickTiming(
            delay: .milliseconds(Int(joystickDelay * 1000)),
            vertical: .milliseconds(Int(joystickVerticalInterval * 1000)),
            horizontal: .milliseconds(Int(joystickHorizontalInterval * 1000))
        )
    }

    var cursorBlinkSpeed: TerminalPreferences.BlinkSpeed {
        didSet { defaults.set(cursorBlinkSpeed.rawValue, forKey: Key.cursorBlinkSpeed) }
    }

    /// The cursor glides between cells, optionally with a trail.
    var cursorMotion: CursorMotion.Style {
        didSet { defaults.set(cursorMotion.rawValue, forKey: Key.cursorMotion) }
    }

    /// Text too close in color to its background is made legible.
    var improvesContrast: Bool {
        didSet { defaults.set(improvesContrast, forKey: Key.improvesContrast) }
    }

    /// Programs' text colors follow the theme: snapped to its nearest color.
    var forcesThemePalette: Bool {
        didSet { defaults.set(forcesThemePalette, forKey: Key.forcesThemePalette) }
    }

    /// The app's appearance: the system's, or always light or dark.
    var colorScheme: AppColorScheme {
        didSet { defaults.set(colorScheme.rawValue, forKey: Key.colorScheme) }
    }

    /// How the interface animates.
    var animationStyle: AnimationStyle {
        didSet { defaults.set(animationStyle.rawValue, forKey: AnimationStyle.key) }
    }

    /// Controls take the theme's accent color.
    var tintsWithTheme: Bool {
        didSet { defaults.set(tintsWithTheme, forKey: Key.tintsWithTheme) }
    }

    /// The screen around a terminal takes the background a full-screen program paints.
    var matchesProgramBackgrounds: Bool {
        didSet { defaults.set(matchesProgramBackgrounds, forKey: Key.matchesProgramBackgrounds) }
    }

    /// A window's panes are evened out when one opens or closes; dragged dividers stay.
    var evensOutPanes: Bool {
        didSet { defaults.set(evensOutPanes, forKey: Key.evensOutPanes) }
    }

    /// A title a shell set gives way to the program and its directory.
    var prefersGeneratedTitles: Bool {
        didSet { defaults.set(prefersGeneratedTitles, forKey: Key.prefersGeneratedTitles) }
    }

    /// Seconds the server holds a closed terminal for Undo Close; 0 keeps none and shows no notice.
    var undoCloseSeconds: Int {
        didSet {
            let clamped = Self.clampedUndoCloseSeconds(undoCloseSeconds)
            if clamped != undoCloseSeconds { undoCloseSeconds = clamped }
            defaults.set(clamped, forKey: Self.undoCloseKey)
        }
    }

    static let undoCloseKey = "closing.undoSeconds"
    static let undoCloseRange = 0...300
    static let defaultUndoCloseSeconds = 60

    static func clampedUndoCloseSeconds(_ seconds: Int) -> Int {
        min(max(seconds, undoCloseRange.lowerBound), undoCloseRange.upperBound)
    }

    /// The stored Undo Length, for code that has no settings object.
    static var storedUndoCloseSeconds: Int {
        clampedUndoCloseSeconds(UserDefaults.standard.object(forKey: undoCloseKey) as? Int ?? defaultUndoCloseSeconds)
    }

    /// The system status bar is hidden over terminals.
    var hidesStatusBar: Bool {
        didSet { defaults.set(hidesStatusBar, forKey: Key.hidesStatusBar) }
    }

    /// Theme names for each system appearance.
    var darkTheme: String {
        didSet { defaults.set(darkTheme, forKey: Key.darkTheme) }
    }

    var lightTheme: String {
        didSet { defaults.set(lightTheme, forKey: Key.lightTheme) }
    }

    /// Imported and edited themes: name to Ghostty theme text.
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

    /// Appearances that used it return to the default themes.
    func removeImportedTheme(named name: String) {
        importedThemes[name] = nil
        if darkTheme == name { darkTheme = TerminalTheme.wexDark.name }
        if lightTheme == name { lightTheme = TerminalTheme.wexLight.name }
    }

    /// Stores an edited theme. `original`: the name it had, removed when the name changed;
    /// appearances that used it follow the new name.
    func saveTheme(_ theme: TerminalTheme, replacing original: String?) {
        if let original, original != theme.name, importedThemes[original] != nil {
            importedThemes[original] = nil
        }
        importedThemes[theme.name] = theme.ghosttyText
        if let original, original != theme.name {
            if darkTheme == original { darkTheme = theme.name }
            if lightTheme == original { lightTheme = theme.name }
        }
    }

    /// Why `name` cannot name an edited theme, or nil. `original`: the name being edited.
    func problem(withThemeName name: String, original: String?) -> String? {
        let name = name.trimmingCharacters(in: .whitespaces)
        if name.isEmpty { return String(localized: "The theme needs a name.") }
        if themes.contains(where: { $0.name != original && $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            return String(localized: "A theme named \(name) exists.")
        }
        return nil
    }

    func isImported(_ theme: TerminalTheme) -> Bool {
        importedThemes[theme.name] != nil
    }

    var preferences: TerminalPreferences {
        TerminalPreferences(
            cursorStyle: cursorStyle, cursorBlink: cursorBlink, smoothScrolling: smoothScrolling,
            opensKeyboardOnTap: opensKeyboardOnTap, copiesOnSelect: copiesOnSelect,
            autocorrects: autocorrects, blinkSpeed: cursorBlinkSpeed, cursorMotion: cursorMotion,
            minimumContrast: improvesContrast ? 3 : 1, forcesThemePalette: forcesThemePalette, keyRepeat: keyRepeat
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
        static let autocorrects = "keyboard.autocorrects"
        static let keepsKeyboardOpen = "keyboard.keepsOpen"
        static let hardwareKeyRepeats = "keyboard.hardwareRepeat"
        static let hardwareRepeatsLetters = "keyboard.hardwareRepeatsLetters"
        static let hardwareRepeatDelay = "keyboard.hardwareRepeatDelay"
        static let hardwareRepeatInterval = "keyboard.hardwareRepeatInterval"
        static let joystickDelay = "keyboard.joystickDelay"
        static let joystickVerticalInterval = "keyboard.joystickVerticalInterval"
        static let joystickHorizontalInterval = "keyboard.joystickHorizontalInterval"
        static let keyBarSymbols = "keyboard.keyBarSymbols"
        static let keyBarLayout = "keyboard.keyBarLayout"
        static let cursorBlinkSpeed = "terminal.cursorBlinkSpeed"
        static let improvesContrast = "terminal.improvesContrast"
        static let forcesThemePalette = "terminal.forcesThemePalette"
        static let cursorMotion = "terminal.cursorMotion"
        static let colorScheme = "appearance.colorScheme"
        static let tintsWithTheme = "appearance.tintsWithTheme"
        static let hidesStatusBar = "appearance.hidesStatusBar"
        static let prefersGeneratedTitles = "terminal.prefersGeneratedTitles"
        static let evensOutPanes = "panes.evenOut"
        static let matchesProgramBackgrounds = "appearance.matchesProgramBackgrounds"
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
            Key.keepsKeyboardOpen: true,
            Key.hardwareKeyRepeats: true,
            Key.hardwareRepeatsLetters: true,
            Key.hardwareRepeatDelay: 0.4,
            Key.hardwareRepeatInterval: 0.04,
            Key.joystickDelay: 0.32,
            Key.joystickVerticalInterval: 0.09,
            Key.joystickHorizontalInterval: 0.055,
        ])
        fontFamily = defaults.string(forKey: Key.fontFamily).flatMap(TerminalFontFamily.init) ?? .jetBrainsMono
        fontSize = defaults.double(forKey: Key.fontSize)
        cursorStyle = defaults.string(forKey: Key.cursorStyle).flatMap(TerminalPreferences.CursorStyle.init) ?? .program
        cursorBlink = defaults.string(forKey: Key.cursorBlink).flatMap(TerminalPreferences.CursorBlink.init) ?? .program
        smoothScrolling = defaults.bool(forKey: Key.smoothScrolling)
        opensKeyboardOnTap = defaults.bool(forKey: Key.opensKeyboardOnTap)
        copiesOnSelect = defaults.bool(forKey: Key.copiesOnSelect)
        keyBarHaptics = defaults.bool(forKey: Key.keyBarHaptics)
        autocorrects = defaults.bool(forKey: Key.autocorrects)
        keepsKeyboardOpen = defaults.bool(forKey: Key.keepsKeyboardOpen)
        hardwareKeyRepeats = defaults.bool(forKey: Key.hardwareKeyRepeats)
        hardwareRepeatsLetters = defaults.bool(forKey: Key.hardwareRepeatsLetters)
        hardwareRepeatDelay = defaults.double(forKey: Key.hardwareRepeatDelay)
        hardwareRepeatInterval = defaults.double(forKey: Key.hardwareRepeatInterval)
        joystickDelay = defaults.double(forKey: Key.joystickDelay)
        joystickVerticalInterval = defaults.double(forKey: Key.joystickVerticalInterval)
        joystickHorizontalInterval = defaults.double(forKey: Key.joystickHorizontalInterval)
        keyBarSymbols = defaults.bool(forKey: Key.keyBarSymbols)
        keyBarLayout = (defaults.data(forKey: Key.keyBarLayout)
            .flatMap { try? JSONDecoder().decode(KeyBarLayout.self, from: $0) } ?? .standard).normalized()
        cursorBlinkSpeed = defaults.string(forKey: Key.cursorBlinkSpeed).flatMap(TerminalPreferences.BlinkSpeed.init) ?? .normal
        improvesContrast = defaults.bool(forKey: Key.improvesContrast)
        forcesThemePalette = defaults.bool(forKey: Key.forcesThemePalette)
        cursorMotion = defaults.string(forKey: Key.cursorMotion).flatMap(CursorMotion.Style.init) ?? .glide
        colorScheme = defaults.string(forKey: Key.colorScheme).flatMap(AppColorScheme.init) ?? .system
        animationStyle = defaults.string(forKey: AnimationStyle.key).flatMap(AnimationStyle.init) ?? .snappy
        tintsWithTheme = defaults.bool(forKey: Key.tintsWithTheme)
        hidesStatusBar = defaults.bool(forKey: Key.hidesStatusBar)
        undoCloseSeconds = Self.clampedUndoCloseSeconds(
            defaults.object(forKey: Self.undoCloseKey) as? Int ?? Self.defaultUndoCloseSeconds
        )
        prefersGeneratedTitles = defaults.bool(forKey: Key.prefersGeneratedTitles)
        evensOutPanes = defaults.object(forKey: Key.evensOutPanes) as? Bool ?? true
        matchesProgramBackgrounds = defaults.object(forKey: Key.matchesProgramBackgrounds) as? Bool ?? true
        darkTheme = defaults.string(forKey: Key.darkTheme) ?? TerminalTheme.wexDark.name
        lightTheme = defaults.string(forKey: Key.lightTheme) ?? TerminalTheme.wexLight.name
        importedThemes = defaults.dictionary(forKey: Key.importedThemes) as? [String: String] ?? [:]
    }
}
