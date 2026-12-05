/// Ranks text against a typed query, for pickers: every query character must appear in
/// order (case and diacritics ignored). Matches at word starts and runs of adjacent
/// characters rank higher; gaps and longer texts rank lower. Several words in the query
/// must each match.
public enum FuzzyMatch {
    /// The score of `text` for `query`, or nil when it does not match. Higher is better.
    /// An empty query matches everything with score 0.
    public static func score(_ query: String, in text: String) -> Int? {
        let words = query.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return 0 }
        let haystack = Array(fold(text))
        var total = 0
        for word in words {
            guard let s = score(Array(fold(String(word))), in: haystack) else { return nil }
            total += s
        }
        return total - haystack.count / 4
    }

    /// Best of several texts (a title and its keywords), titles weighted first.
    public static func score(_ query: String, in texts: [String]) -> Int? {
        texts.enumerated().compactMap { index, text in
            score(query, in: text).map { $0 - index * 5 }
        }.max()
    }

    private static func score(_ needle: [Character], in haystack: [Character]) -> Int? {
        guard let scattered = scatteredScore(needle, in: haystack) else { return nil }
        return max(scattered, contiguousScore(needle, in: haystack) ?? .min)
    }

    /// The best placement of the needle as one run, preferring word starts.
    private static func contiguousScore(_ needle: [Character], in haystack: [Character]) -> Int? {
        guard !needle.isEmpty, needle.count <= haystack.count else { return nil }
        var best: Int?
        for start in 0...(haystack.count - needle.count) where haystack[start..<start + needle.count].elementsEqual(needle) {
            let boundary = start == 0 || isBoundary(haystack[start - 1])
            // A word prefix is the strongest signal; a run inside a word only a little more
            // than its scattered score, so initials ("st" for Scroll to Top) still win.
            let s = 10 * needle.count + 8 * (needle.count - 1) + (boundary ? 25 : 0) + 5
            best = max(best ?? .min, s)
        }
        return best
    }

    /// First occurrence of each character in order.
    private static func scatteredScore(_ needle: [Character], in haystack: [Character]) -> Int? {
        var score = 0
        var at = 0
        var previous = -2
        for c in needle {
            guard let found = haystack[at...].firstIndex(of: c) else { return nil }
            score += 10
            if found == 0 || isBoundary(haystack[found - 1]) { score += 15 }
            if found == previous + 1 { score += 8 } else if previous >= 0 { score -= min(found - previous - 1, 10) }
            previous = found
            at = found + 1
        }
        return score
    }

    private static func isBoundary(_ c: Character) -> Bool {
        c == " " || c == "-" || c == "_" || c == "/" || c == "." || c == ":"
    }

    private static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
