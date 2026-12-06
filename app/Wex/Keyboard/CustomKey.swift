import Foundation
import Ghostty

/// A key the user made for the key bar: modifiers with a special key or with text, and
/// optionally Return after it, so typed text runs as a command. Modifiers apply to every
/// character of the text.
struct CustomKey: Codable, Equatable, Identifiable {
    enum Special: String, Codable, CaseIterable, Identifiable {
        case escape, tab, enter, backspace, delete, up, down, left, right, home, end, pageUp, pageDown

        var id: Self { self }

        var code: KeyCode {
            switch self {
            case .escape: .escape
            case .tab: .tab
            case .enter: .enter
            case .backspace: .backspace
            case .delete: .delete
            case .up: .up
            case .down: .down
            case .left: .left
            case .right: .right
            case .home: .home
            case .end: .end
            case .pageUp: .pageUp
            case .pageDown: .pageDown
            }
        }

        var name: String {
            switch self {
            case .escape: String(localized: "Escape")
            case .tab: String(localized: "Tab")
            case .enter: String(localized: "Return")
            case .backspace: String(localized: "Backspace")
            case .delete: String(localized: "Forward Delete")
            case .up: String(localized: "Up Arrow")
            case .down: String(localized: "Down Arrow")
            case .left: String(localized: "Left Arrow")
            case .right: String(localized: "Right Arrow")
            case .home: String(localized: "Home")
            case .end: String(localized: "End")
            case .pageUp: String(localized: "Page Up")
            case .pageDown: String(localized: "Page Down")
            }
        }

        var symbol: String {
            switch self {
            case .escape: "⎋"
            case .tab: "⇥"
            case .enter: "⏎"
            case .backspace: "⌫"
            case .delete: "⌦"
            case .up: "↑"
            case .down: "↓"
            case .left: "←"
            case .right: "→"
            case .home: "⇱"
            case .end: "⇲"
            case .pageUp: "⇞"
            case .pageDown: "⇟"
            }
        }

        var press: KeyPress {
            switch self {
            case .enter: KeyPress(key: .enter, text: "\r")
            case .tab: KeyPress(key: .tab, text: "\t")
            default: KeyPress(key: code)
            }
        }
    }

    var id = UUID()
    /// Shown on the cap; empty names the key after what it sends.
    var label = ""
    var control = false
    var alt = false
    var shift = false
    /// Sent instead of ``text`` when set.
    var special: Special?
    var text = ""
    /// Return is pressed after the key.
    var runsCommand = false

    var modifiers: KeyModifiers {
        var modifiers: KeyModifiers = []
        if control { modifiers.insert(.control) }
        if alt { modifiers.insert(.alt) }
        if shift { modifiers.insert(.shift) }
        return modifiers
    }

    /// Sends nothing: no special key and no text.
    var isEmpty: Bool { special == nil && text.isEmpty }

    /// The label, or the modifiers and what the key sends, as symbols.
    var title: String {
        let trimmed = label.trimmingCharacters(in: .whitespaces)
        guard trimmed.isEmpty else { return trimmed }
        let marks = (control ? "⌃" : "") + (alt ? "⌥" : "") + (shift ? "⇧" : "")
        let body = special?.symbol ?? (text.count > 8 ? String(text.prefix(7)) + "…" : text)
        return marks + body + (runsCommand ? "⏎" : "")
    }

    /// Spoken name for VoiceOver.
    var spokenName: String {
        let trimmed = label.trimmingCharacters(in: .whitespaces)
        guard trimmed.isEmpty else { return trimmed }
        var parts: [String] = []
        if control { parts.append(String(localized: "Control")) }
        if alt { parts.append(String(localized: "Option")) }
        if shift { parts.append(String(localized: "Shift")) }
        parts.append(special?.name ?? text)
        return parts.joined(separator: " ")
    }
}
