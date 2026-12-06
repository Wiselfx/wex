/// A link found in the text of a row.
public struct RowLink: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        /// `scheme://…`.
        case url
        /// A file path: absolute, `~/`, `./`, `../`, or a relative path with a directory and
        /// an extension. `url` holds the path without any `:line:column` suffix.
        case path
    }

    /// First and last column, inclusive.
    public var columns: ClosedRange<Int>
    public var url: String
    public var kind: Kind = .url
}

/// Finds URLs (`scheme://…`) and file paths in the text of terminal rows.
///
/// A URL ends at whitespace, quotes or angle brackets. Trailing sentence punctuation is not
/// part of it, nor is a closing bracket without an opening one inside the URL (a link in
/// parentheses). Paths are words outside URLs that look like paths; see ``RowLink/Kind``.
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
        var taken: [ClosedRange<Int>] = []
        var index = 0
        while index < characters.count {
            guard let (start, end) = url(in: characters, from: index) else { break }
            links.append(RowLink(columns: columns[start]...columns[end], url: String(characters[start...end])))
            taken.append(start...end)
            index = end + 1
        }
        for (start, end, path) in paths(in: characters) where !taken.contains(where: { $0.overlaps(start...end) }) {
            links.append(RowLink(columns: columns[start]...columns[end], url: path, kind: .path))
        }
        return links.sorted { $0.columns.lowerBound < $1.columns.lowerBound }
    }

    /// Words that look like paths: first and last character, and the path without a
    /// `:line:column` suffix.
    private static func paths(in text: [Character]) -> [(Int, Int, String)] {
        var found: [(Int, Int, String)] = []
        var i = 0
        while i < text.count {
            guard !separates(text[i]) else {
                i += 1
                continue
            }
            var start = i
            var end = i
            while end + 1 < text.count, !separates(text[end + 1]) { end += 1 }
            i = end + 1
            while start < end, "([{".contains(text[start]) { start += 1 }
            end = trimmed(text, start: start, end: end)
            let word = String(text[start...end])
            guard let path = path(in: word) else { continue }
            found.append((start, start + word.count - 1, path))
        }
        return found
    }

    /// The path a word names, without `:line` or `:line:column`; nil if it is no path.
    static func path(in word: String) -> String? {
        var path = Substring(word)
        // file.swift:12:5 → file.swift
        for _ in 0..<2 {
            if let colon = path.lastIndex(of: ":"), !path[path.index(after: colon)...].isEmpty,
               path[path.index(after: colon)...].allSatisfy(\.isNumber) {
                path = path[..<colon]
            }
        }
        guard path.count >= 2, !path.contains("://"), !path.hasPrefix("//") else { return nil }
        if path.hasPrefix("/") || path.hasPrefix("~/") || path.hasPrefix("./") || path.hasPrefix("../") {
            return path.dropFirst().contains(where: { $0.isLetter || $0.isNumber }) ? String(path) : nil
        }
        // dir/name.ext
        guard let slash = path.lastIndex(of: "/"), path.first?.isLetter == true || path.first == "." || path.first == "_" else { return nil }
        let name = path[path.index(after: slash)...]
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return nil }
        let ext = name[name.index(after: dot)...]
        guard (1...10).contains(ext.count), ext.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }),
              ext.contains(where: \.isLetter) else { return nil }
        return String(path)
    }

    private static func separates(_ c: Character) -> Bool {
        c.isWhitespace || "\"'`<>|,;".contains(c)
    }

    public static func link(in row: RenderRow, at column: Int) -> RowLink? {
        links(in: row).first { $0.columns.contains(column) }
    }

    /// The link at `column` of the row at viewport `y`, read across the rows the terminal
    /// wrapped that line onto, so a URL longer than the screen is one link. The result's
    /// columns count from the start of the joined line.
    public static func link(in rows: [RenderRow], y: Int, column: Int) -> RowLink? {
        let byY = Dictionary(rows.map { ($0.y, $0) }, uniquingKeysWith: { first, _ in first })
        guard let target = byY[y] else { return nil }
        var first = y
        while let above = byY[first - 1], above.wraps { first -= 1 }
        var last = y
        while let row = byY[last], row.wraps, byY[last + 1] != nil { last += 1 }
        guard first != last else { return link(in: target, at: column) }
        var joined = RenderRow(y: first, id: target.id, cells: [])
        var offset = 0
        for line in first...last {
            guard let row = byY[line] else { break }
            if line < y { offset += row.cells.count }
            joined.cells += row.cells
        }
        return link(in: joined, at: offset + column)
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
