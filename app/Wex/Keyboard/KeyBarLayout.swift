import Foundation
import Ghostty

/// The key bar's keys in order, each shown or hidden: built-in keys and keys the user made
/// (``CustomKey``), and three groups (characters, Control shortcuts, function keys) whose
/// keys can each be hidden and which collapse to one cap in the bar. The arrow joystick and
/// the hide-keyboard key stay at the trailing end.
struct KeyBarLayout: Codable, Equatable {
    enum Key: String, Codable, CaseIterable, Identifiable {
        case escape, tab, control, alt, shift, characters, shortcuts, functionKeys
        case home, end, pageUp, pageDown, delete, backspace, enter, paste

        var id: Self { self }

        var name: String {
            switch self {
            case .escape: String(localized: "Escape")
            case .tab: String(localized: "Tab")
            case .control: String(localized: "Control")
            case .alt: String(localized: "Option")
            case .shift: String(localized: "Shift")
            case .characters: String(localized: "Characters")
            case .shortcuts: String(localized: "Control Shortcuts")
            case .functionKeys: String(localized: "Function Keys")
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
            case .shortcuts: symbols ? "⌃…" : "ctrl…"
            case .functionKeys: "fn"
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
            case .control, .alt, .shift, .characters, .shortcuts, .functionKeys, .paste: nil
            }
        }

        /// A group of keys that collapses to one cap.
        var isGroup: Bool {
            self == .characters || self == .shortcuts || self == .functionKeys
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
    /// Letters sent with Control, in order.
    var shortcuts: [KeyBarGroupItem]
    /// Function key numbers, in order.
    var functionKeys: [KeyBarGroupItem]
    /// Groups shown as one cap in the bar until tapped.
    var collapsed: Set<Key>

    static let defaultCharacters = ["|", "~", "/", "-", "_", "`", "\\", "*", "&", "$", "<", ">", "[", "]", "{", "}"]

    /// Interrupt, end of input, suspend, clear, history search, then line editing.
    static let defaultShortcuts: [KeyBarGroupItem] = ["c", "d", "z", "l", "r", "a", "e", "u", "w", "k"].enumerated().map {
        KeyBarGroupItem(key: $0.element, isShown: $0.offset < 5)
    }

    static let defaultFunctionKeys: [KeyBarGroupItem] = (1...12).map { KeyBarGroupItem(key: String($0), isShown: true) }

    private static let hiddenByDefault: Set<Key> = [.functionKeys, .home, .end, .pageUp, .pageDown, .delete, .backspace, .enter, .paste]

    static let standard = KeyBarLayout(
        items: Key.allCases.map { Item(slot: .key($0), isShown: !hiddenByDefault.contains($0)) },
        characters: defaultCharacters,
        customKeys: []
    )

    /// Shown shortcut letters and function key numbers.
    var shownShortcuts: [String] { shortcuts.filter(\.isShown).map(\.key) }
    var shownFunctionKeys: [UInt8] { functionKeys.filter(\.isShown).compactMap { UInt8($0.key) } }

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
        var layout = KeyBarLayout(items: items, characters: characters, customKeys: customKeys)
        layout.shortcuts = Self.completed(shortcuts, with: Self.defaultShortcuts)
        layout.functionKeys = Self.completed(functionKeys, with: Self.defaultFunctionKeys)
        layout.collapsed = collapsed.filter(\.isGroup)
        return layout
    }

    /// `items` without duplicates or unknown keys, then the defaults it lacks, hidden.
    private static func completed(_ items: [KeyBarGroupItem], with defaults: [KeyBarGroupItem]) -> [KeyBarGroupItem] {
        let known = Set(defaults.map(\.key))
        var seen = Set<String>()
        let kept = items.filter { known.contains($0.key) && seen.insert($0.key).inserted }
        return kept + defaults.filter { !seen.contains($0.key) }.map { KeyBarGroupItem(key: $0.key, isShown: false) }
    }

    init(
        items: [Item], characters: [String], customKeys: [CustomKey],
        shortcuts: [KeyBarGroupItem] = KeyBarLayout.defaultShortcuts,
        functionKeys: [KeyBarGroupItem] = KeyBarLayout.defaultFunctionKeys,
        collapsed: Set<Key> = []
    ) {
        self.items = items
        self.characters = characters
        self.customKeys = customKeys
        self.shortcuts = shortcuts
        self.functionKeys = functionKeys
        self.collapsed = collapsed
    }

    private enum CodingKeys: String, CodingKey {
        case items, characters, customKeys, shortcuts, functionKeys, collapsed
    }

    /// Lenient: an unknown key (from a newer version) drops that item, not the layout.
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try c.decodeIfPresent([RawItem].self, forKey: .items) ?? []
        items = raw.compactMap { item in Slot(rawValue: item.key).map { Item(slot: $0, isShown: item.isShown) } }
        characters = try c.decodeIfPresent([String].self, forKey: .characters) ?? Self.defaultCharacters
        customKeys = (try? c.decodeIfPresent([CustomKey].self, forKey: .customKeys)) ?? []
        shortcuts = (try? c.decodeIfPresent([KeyBarGroupItem].self, forKey: .shortcuts)) ?? Self.defaultShortcuts
        functionKeys = (try? c.decodeIfPresent([KeyBarGroupItem].self, forKey: .functionKeys)) ?? Self.defaultFunctionKeys
        let collapsedRaw = (try? c.decodeIfPresent([String].self, forKey: .collapsed)) ?? []
        collapsed = Set(collapsedRaw.compactMap(Key.init(rawValue:)))
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(items.map { RawItem(key: $0.slot.rawValue, isShown: $0.isShown) }, forKey: .items)
        try c.encode(characters, forKey: .characters)
        try c.encode(customKeys, forKey: .customKeys)
        try c.encode(shortcuts, forKey: .shortcuts)
        try c.encode(functionKeys, forKey: .functionKeys)
        try c.encode(collapsed.map(\.rawValue).sorted(), forKey: .collapsed)
    }

    private struct RawItem: Codable {
        var key: String
        var isShown: Bool
    }
}
