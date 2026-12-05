import Foundation
import Observation

/// Terminal preferences, stored in user defaults.
@MainActor
@Observable
final class TerminalSettings {
    var fontFamily: TerminalFontFamily {
        didSet { defaults.set(fontFamily.rawValue, forKey: Key.fontFamily) }
    }

    var fontSize: Double {
        didSet { defaults.set(fontSize, forKey: Key.fontSize) }
    }

    var font: TerminalFont { TerminalFont(family: fontFamily, size: fontSize) }

    @ObservationIgnored private let defaults: UserDefaults

    private enum Key {
        static let fontFamily = "terminal.fontFamily"
        static let fontSize = "terminal.fontSize"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        fontFamily = defaults.string(forKey: Key.fontFamily).flatMap(TerminalFontFamily.init) ?? .jetBrainsMono
        let size = defaults.double(forKey: Key.fontSize)
        fontSize = size > 0 ? size : 13
    }
}
