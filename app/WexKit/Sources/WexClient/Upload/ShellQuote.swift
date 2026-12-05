/// Quoting for paths typed at a POSIX shell prompt (sh, bash, zsh; fish reads the same
/// single-quoted form for these characters).
public enum ShellQuote {
    /// `path` as one shell word: unchanged when every character is safe, otherwise in single
    /// quotes, with each `'` written as `'\''`.
    public static func quote(_ path: String) -> String {
        if !path.isEmpty, path.unicodeScalars.allSatisfy(isSafe) { return path }
        return "'" + path.replacing("'", with: "'\\''") + "'"
    }

    /// Paths as words separated by spaces, with a trailing space so the next word starts fresh.
    public static func words(_ paths: [String]) -> String {
        paths.isEmpty ? "" : paths.map(quote).joined(separator: " ") + " "
    }

    private static func isSafe(_ c: Unicode.Scalar) -> Bool {
        switch c {
        case "a"..."z", "A"..."Z", "0"..."9", "/", ".", "_", "-", "+", ",", ":", "@", "%", "=": true
        default: false
        }
    }
}
