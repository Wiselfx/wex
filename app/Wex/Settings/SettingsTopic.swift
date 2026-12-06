import Foundation

/// A section of Settings and the words that find it in the settings search: its title,
/// every setting in it, and the settings of the page it opens.
enum SettingsTopic: CaseIterable {
    case appearance, panes, closing, font, theme, cursor, titles, scrolling, links, keyboard, activity, about

    var words: [String] {
        switch self {
        case .appearance:
            [String(localized: "Appearance"), String(localized: "Color Scheme"), String(localized: "Light"), String(localized: "Dark"),
             String(localized: "Tint with Theme"), String(localized: "Animation"), String(localized: "Motion"),
             String(localized: "Match Program Backgrounds"), String(localized: "Hide Status Bar"), String(localized: "Status Bar")]
        case .panes:
            [String(localized: "Panes"), String(localized: "Even Out Panes"), String(localized: "Splits"), String(localized: "Balance"),
             String(localized: "Dividers")]
        case .closing:
            [String(localized: "Closing"), String(localized: "Undo Length"), String(localized: "Undo Close"), String(localized: "Reopen"),
             String(localized: "Closed Terminal"), String(localized: "Notice")]
        case .font:
            [String(localized: "Font"), String(localized: "Size"), String(localized: "Text"), String(localized: "Zoom")]
        case .theme:
            [String(localized: "Theme"), String(localized: "Colors"), String(localized: "Contrast"), String(localized: "Palette")]
        case .cursor:
            [String(localized: "Cursor"), String(localized: "Style"), String(localized: "Blink"), String(localized: "Block"),
             String(localized: "Bar"), String(localized: "Underline"), String(localized: "Glide"), String(localized: "Trail")]
        case .titles:
            [String(localized: "Titles"), String(localized: "Prefer Generated Titles"), String(localized: "Names"), String(localized: "Program"),
             String(localized: "Directory")]
        case .scrolling:
            [String(localized: "Smooth Scrolling"), String(localized: "Scroll"), String(localized: "Selection"), String(localized: "Copy")]
        case .links:
            [String(localized: "Links"), String(localized: "URL"), String(localized: "Open Apps"), String(localized: "Localhost")]
        case .keyboard:
            [String(localized: "Keyboard"), String(localized: "Key Bar"), String(localized: "Keys"), String(localized: "Joystick"),
             String(localized: "Arrows"), String(localized: "Repeat"), String(localized: "Modifiers"), String(localized: "Control"),
             String(localized: "Function Keys"), String(localized: "Characters"), String(localized: "Haptic"), String(localized: "Hardware Keyboard")]
        case .activity:
            [String(localized: "Activity"), String(localized: "Notifications"), String(localized: "Badge"), String(localized: "Sound"),
             String(localized: "Waiting"), String(localized: "Failed"), String(localized: "Done"), String(localized: "Alerts")]
        case .about:
            [String(localized: "About"), String(localized: "Version"), String(localized: "Licenses"), String(localized: "Debug"),
             String(localized: "Copy Debug Info")]
        }
    }

    /// Whether the topic answers `query`: every word of it starts a word of the topic.
    func matches(_ query: String) -> Bool {
        let terms = query.split(whereSeparator: \.isWhitespace)
        guard !terms.isEmpty else { return true }
        let haystack = words.joined(separator: " ")
        return terms.allSatisfy { haystack.localizedStandardContains($0) }
    }
}
