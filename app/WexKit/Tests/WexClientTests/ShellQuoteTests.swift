import Testing
import WexClient

@Suite("Shell quoting")
struct ShellQuoteTests {
    @Test func safePathsStayBare() {
        #expect(ShellQuote.quote("/home/u/.cache/wex/uploads/ab12/shot.png") == "/home/u/.cache/wex/uploads/ab12/shot.png")
    }

    @Test func otherPathsAreSingleQuoted() {
        #expect(ShellQuote.quote("/tmp/photo 1.jpg") == "'/tmp/photo 1.jpg'")
        #expect(ShellQuote.quote("/tmp/it's.txt") == "'/tmp/it'\\''s.txt'")
        #expect(ShellQuote.quote("/tmp/$(rm -rf ~)") == "'/tmp/$(rm -rf ~)'")
        #expect(ShellQuote.quote("/tmp/é") == "'/tmp/é'")
        #expect(ShellQuote.quote("") == "''")
    }

    @Test func wordsEndWithASpace() {
        #expect(ShellQuote.words(["/a", "/b c"]) == "/a '/b c' ")
        #expect(ShellQuote.words([]) == "")
    }
}
