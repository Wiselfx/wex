/// A link found in the text of a row.
public struct RowLink: Hashable, Sendable {
    /// First and last column, inclusive.
    public var columns: ClosedRange<Int>
    public var url: String
}

/// Finds URLs (`scheme://…`) in the text of terminal rows.
///
/// A URL ends at whitespace, quotes or angle brackets. Trailing sentence punctuation is not
/// part of it, nor is a closing bracket without an opening one inside the URL (a link in
/// parentheses).
public enum LinkFinder {
    public static func links(in row: RenderRow) -> [RowLink] {
        // One character per column; wide characters' spacer cells carry nothing.
        var characters: [Character] = []
        var columns: [Int] = []
        for (column, cell) in row.cells.enumerated() where cell.width == .narrow || cell.width == .wide {
            characters.append(cell.scalars.isEmpty ? " " : Character(cell.text))
            columns.append(column)
        }
        var links: [RowLink] = []
        var index = 0
        while index < characters.count {
            guard let (start, end) = url(in: characters, from: index) else { break }
            links.append(RowLink(columns: columns[start]...columns[end], url: String(characters[start...end])))
            index = end + 1
        }
        return links
    }

    public static func link(in row: RenderRow, at column: Int) -> RowLink? {
        links(in: row).first { $0.columns.contains(column) }
    }

    /// The next URL at or after `index`: its first and last character.
    private static func url(in text: [Character], from index: Int) -> (Int, Int)? {
        var i = index
        while i + 2 < text.count {
            guard text[i] == ":", text[i + 1] == "/", text[i + 2] == "/" else {
                i += 1
                continue
            }
            var start = i
            while start > index, isSchemeCharacter(text[start - 1]) { start -= 1 }
            while start < i, !text[start].isLetter { start += 1 }
            var end = i + 2
            while end + 1 < text.count, !terminates(text[end + 1]) { end += 1 }
            end = trimmed(text, start: start, end: end)
            if start < i, end > i + 2 { return (start, end) }
            i = end + 1
        }
        return nil
    }

    private static func isSchemeCharacter(_ c: Character) -> Bool {
        c.isASCII && (c.isLetter || c.isNumber || c == "+" || c == "-" || c == ".")
    }

    private static func terminates(_ c: Character) -> Bool {
        c.isWhitespace || "\"'`<>|".contains(c) || !c.isASCII && !c.isLetter
    }

    private static func trimmed(_ text: [Character], start: Int, end: Int) -> Int {
        var end = end
        while end > start {
            let c = text[end]
            if ".,;:!?".contains(c) {
                end -= 1
            } else if let open = ["(": ")", "[": "]", "{": "}"].first(where: { $0.value == String(c) })?.key,
                      count(of: Character(open), in: text[start..<end]) < count(of: c, in: text[start...end]) {
                end -= 1
            } else {
                break
            }
        }
        return end
    }

    private static func count(of c: Character, in text: ArraySlice<Character>) -> Int {
        text.reduce(0) { $1 == c ? $0 + 1 : $0 }
    }
}
