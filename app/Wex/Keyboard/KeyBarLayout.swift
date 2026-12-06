import Foundation
import Ghostty

/// The key bar's keys in order, each shown or hidden: built-in keys and keys the user made
/// (``CustomKey``), plus the character keys. The arrow joystick and the hide-keyboard key
/// stay at the trailing end.
struct KeyBarLayout: Codable, Equatable {
    enum Key: String, Codable, CaseIterable, Identifiable {
        case escape, tab, control, alt, shift, characters, home, end, pageUp, pageDown, delete, backspace, enter, paste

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
            case .backspace: String(localized: "Backspace")
            case .enter: String(localized: "Return")
            case .paste: String(localized: "Paste")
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
            case .backspace: symbols ? "⌫" : "bksp"
            case .enter: symbols ? "⏎" : "ret"
            case .paste: symbols ? "⎘" : "paste"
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
            case .backspace: KeyPress(key: .backspace)
            case .enter: KeyPress(key: .enter, text: "\r")
            case .control, .alt, .shift, .characters, .paste: nil
            }
        }
    }

    /// A place in the bar: a built-in key or a key the user made.
    enum Slot: Hashable {
        case key(Key)
        case custom(UUID)

        /// Stored form: the built-in key's name, or `custom:` and the key's id.
        var rawValue: String {
            switch self {
            case let .key(key): key.rawValue
            case let .custom(id): "custom:\(id.uuidString)"
            }
        }

        init?(rawValue: String) {
            if rawValue.hasPrefix("custom:") {
                guard let id = UUID(uuidString: String(rawValue.dropFirst(7))) else { return nil }
                self = .custom(id)
            } else {
                guard let key = Key(rawValue: rawValue) else { return nil }
                self = .key(key)
            }
        }
    }

    struct Item: Equatable, Identifiable {
        var slot: Slot
        var isShown: Bool
        var id: Slot { slot }
    }

    var items: [Item]
    var characters: [String]
    var customKeys: [CustomKey]

    static let defaultCharacters = ["|", "~", "/", "-", "_", "`", "\\", "*", "&", "$", "<", ">", "[", "]", "{", "}"]

    private static let hiddenByDefault: Set<Key> = [.home, .end, .pageUp, .pageDown, .delete, .backspace, .enter, .paste]

    static let standard = KeyBarLayout(
        items: Key.allCases.map { Item(slot: .key($0), isShown: !hiddenByDefault.contains($0)) },
        characters: defaultCharacters,
        customKeys: []
    )

    var shownSlots: [Slot] { items.filter(\.isShown).map(\.slot) }

    func customKey(_ id: UUID) -> CustomKey? {
        customKeys.first { $0.id == id }
    }

    /// Adds a key the user made, shown at the end.
    mutating func add(_ key: CustomKey) {
        customKeys.append(key)
        items.append(Item(slot: .custom(key.id), isShown: true))
    }

    mutating func update(_ key: CustomKey) {
        guard let index = customKeys.firstIndex(where: { $0.id == key.id }) else { return add(key) }
        customKeys[index] = key
    }

    mutating func remove(_ id: UUID) {
        customKeys.removeAll { $0.id == id }
        items.removeAll { $0.slot == .custom(id) }
    }

    /// The default built-in layout; keys the user made stay, hidden.
    mutating func restoreDefaults() {
        items = Self.standard.items + customKeys.map { Item(slot: .custom($0.id), isShown: false) }
    }

    /// Every key once: duplicates and slots of missing custom keys dropped, built-in keys
    /// added since the layout was saved appended hidden, custom keys without a slot
    /// appended shown; characters non-empty and unique.
    func normalized() -> KeyBarLayout {
        let customIDs = Set(customKeys.map(\.id))
        var seen = Set<Slot>()
        var items = items.filter { item in
            if case let .custom(id) = item.slot, !customIDs.contains(id) { return false }
            return seen.insert(item.slot).inserted
        }
        items += Key.allCases.filter { !seen.contains(.key($0)) }.map { Item(slot: .key($0), isShown: false) }
        items += customKeys.filter { !seen.contains(.custom($0.id)) }.map { Item(slot: .custom($0.id), isShown: true) }
        var unique = Set<String>()
        let characters = characters.filter { !$0.isEmpty && unique.insert($0).inserted }
        return KeyBarLayout(items: items, characters: characters, customKeys: customKeys)
    }

    init(items: [Item], characters: [String], customKeys: [CustomKey]) {
        self.items = items
        self.characters = characters
        self.customKeys = customKeys
    }

    private enum CodingKeys: String, CodingKey {
        case items, characters, customKeys
    }

    /// Lenient: an unknown key (from a newer version) drops that item, not the layout.
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try c.decodeIfPresent([RawItem].self, forKey: .items) ?? []
        items = raw.compactMap { item in Slot(rawValue: item.key).map { Item(slot: $0, isShown: item.isShown) } }
        characters = try c.decodeIfPresent([String].self, forKey: .characters) ?? Self.defaultCharacters
        customKeys = (try? c.decodeIfPresent([CustomKey].self, forKey: .customKeys)) ?? []
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(items.map { RawItem(key: $0.slot.rawValue, isShown: $0.isShown) }, forKey: .items)
        try c.encode(characters, forKey: .characters)
        try c.encode(customKeys, forKey: .customKeys)
    }

    private struct RawItem: Codable {
        var key: String
        var isShown: Bool
    }
}
