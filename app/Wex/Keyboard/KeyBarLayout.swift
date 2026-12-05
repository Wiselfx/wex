import Foundation
import Ghostty

/// The key bar's keys in order, each shown or hidden, and its character keys. The arrow
/// joystick and the hide-keyboard key stay at the trailing end.
struct KeyBarLayout: Codable, Equatable {
    enum Key: String, Codable, CaseIterable, Identifiable {
        case escape, tab, control, alt, shift, characters, home, end, pageUp, pageDown, delete

        var id: Self { self }

        var name: String {
            switch self {
            case .escape: String(localized: "Escape")
            case .tab: String(localized: "Tab")
            case .control: String(localized: "Control")
            case .alt: String(localized: "Option")
            case .shift: String(localized: "Shift")
            case .characters: String(localized: "Characters")
            case .home: String(localized: "Home")
            case .end: String(localized: "End")
            case .pageUp: String(localized: "Page Up")
            case .pageDown: String(localized: "Page Down")
            case .delete: String(localized: "Forward Delete")
            }
        }

        /// The cap's text: a symbol, or an abbreviated name.
        func title(symbols: Bool) -> String {
            switch self {
            case .escape: symbols ? "⎋" : "esc"
            case .tab: symbols ? "⇥" : "tab"
            case .control: symbols ? "⌃" : "ctrl"
            case .alt: symbols ? "⌥" : "alt"
            case .shift: symbols ? "⇧" : "shift"
            case .characters: symbols ? "~/|" : "chars"
            case .home: symbols ? "⇱" : "home"
            case .end: symbols ? "⇲" : "end"
            case .pageUp: symbols ? "⇞" : "pgup"
            case .pageDown: symbols ? "⇟" : "pgdn"
            case .delete: symbols ? "⌦" : "del"
            }
        }

        var modifier: KeyModifiers? {
            switch self {
            case .control: .control
            case .alt: .alt
            case .shift: .shift
            default: nil
            }
        }

        var press: KeyPress? {
            switch self {
            case .escape: KeyPress(key: .escape)
            case .tab: KeyPress(key: .tab, text: "\t")
            case .home: KeyPress(key: .home)
            case .end: KeyPress(key: .end)
            case .pageUp: KeyPress(key: .pageUp)
            case .pageDown: KeyPress(key: .pageDown)
            case .delete: KeyPress(key: .delete)
            case .control, .alt, .shift, .characters: nil
            }
        }
    }

    struct Item: Codable, Equatable, Identifiable {
        var key: Key
        var isShown: Bool
        var id: Key { key }
    }

    var items: [Item]
    var characters: [String]

    static let defaultCharacters = ["|", "~", "/", "-", "_", "`", "\\", "*", "&", "$", "<", ">", "[", "]", "{", "}"]

    static let standard = KeyBarLayout(
        items: Key.allCases.map { Item(key: $0, isShown: ![.home, .end, .pageUp, .pageDown, .delete].contains($0)) },
        characters: defaultCharacters
    )

    var shownKeys: [Key] { items.filter(\.isShown).map(\.key) }

    /// Every key once: duplicates dropped, keys added since the layout was saved appended
    /// hidden; characters non-empty and unique.
    func normalized() -> KeyBarLayout {
        var seen = Set<Key>()
        var items = items.filter { seen.insert($0.key).inserted }
        items += Key.allCases.filter { !seen.contains($0) }.map { Item(key: $0, isShown: false) }
        var unique = Set<String>()
        let characters = characters.filter { !$0.isEmpty && unique.insert($0).inserted }
        return KeyBarLayout(items: items, characters: characters)
    }

    /// Lenient: an unknown key (from a newer version) drops that item, not the layout.
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try c.decodeIfPresent([RawItem].self, forKey: .items) ?? []
        items = raw.compactMap { item in Key(rawValue: item.key).map { Item(key: $0, isShown: item.isShown) } }
        characters = try c.decodeIfPresent([String].self, forKey: .characters) ?? Self.defaultCharacters
    }

    init(items: [Item], characters: [String]) {
        self.items = items
        self.characters = characters
    }

    private struct RawItem: Decodable {
        var key: String
        var isShown: Bool
    }
}
