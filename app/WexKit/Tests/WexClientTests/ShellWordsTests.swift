import Testing
@testable import WexClient

@Suite("Shell words")
struct ShellWordsTests {
    @Test func splitsLikeAShell() throws {
        #expect(try ShellWords.split("  tmux  new -A -s main ") == ["tmux", "new", "-A", "-s", "main"])
        #expect(try ShellWords.split(#"fish -C 'cd ~/my dir' "a\"b" c\ d ''"#) == ["fish", "-C", "cd ~/my dir", #"a"b"#, "c d", ""])
        #expect(try ShellWords.split(#""\n\$""#) == [#"\n$"#])
        #expect(try ShellWords.split("") == [])
    }

    @Test func reportsBadQuotes() {
        #expect(throws: ShellWords.Failure.unclosedQuote) { try ShellWords.split("echo 'oops") }
        #expect(throws: ShellWords.Failure.unclosedQuote) { try ShellWords.split(#"echo "oops"#) }
        #expect(throws: ShellWords.Failure.trailingBackslash) { try ShellWords.split(#"echo \"#) }
    }
}
