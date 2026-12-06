/// Splits a command line into words the way a POSIX shell does for plain words: whitespace
/// separates words; single quotes keep everything literal; double quotes keep whitespace
/// and allow `\"`, `\\`, `\$` and `` \` `` escapes; a backslash outside quotes escapes the
/// next character. No expansion of any kind.
public enum ShellWords {
    public enum Failure: Error, Equatable {
        case unclosedQuote
        case trailingBackslash
    }

    public static func split(_ line: String) throws(Failure) -> [String] {
        var words: [String] = []
        var word = ""
        var inWord = false
        var iterator = line.makeIterator()
        while let c = iterator.next() {
            switch c {
            case "'":
                inWord = true
                var closed = false
                while let d = iterator.next() {
                    if d == "'" { closed = true; break }
                    word.append(d)
                }
                guard closed else { throw .unclosedQuote }
            case "\"":
                inWord = true
                var closed = false
                while let d = iterator.next() {
                    if d == "\"" { closed = true; break }
                    if d == "\\" {
                        guard let e = iterator.next() else { throw .unclosedQuote }
                        if !["\"", "\\", "$", "`"].contains(e) { word.append("\\") }
                        word.append(e)
                    } else {
                        word.append(d)
                    }
                }
                guard closed else { throw .unclosedQuote }
            case "\\":
                guard let d = iterator.next() else { throw .trailingBackslash }
                inWord = true
                if d != "\n" { word.append(d) }
            case _ where c.isWhitespace:
                if inWord {
                    words.append(word)
                    word = ""
                    inWord = false
                }
            default:
                inWord = true
                word.append(c)
            }
        }
        if inWord { words.append(word) }
        return words
    }
}
