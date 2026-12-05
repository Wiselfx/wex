import Testing
import WexClient

@Suite("Fuzzy match")
struct FuzzyMatchTests {
    @Test func matchesSubsequencesOnly() {
        #expect(FuzzyMatch.score("nt", in: "New Terminal") != nil)
        #expect(FuzzyMatch.score("zn", in: "New Terminal") == nil)
        #expect(FuzzyMatch.score("lt", in: "New Terminal") == nil)
        #expect(FuzzyMatch.score("", in: "anything") == 0)
    }

    @Test func ignoresCaseAndDiacritics() {
        #expect(FuzzyMatch.score("cafe", in: "Café") != nil)
        #expect(FuzzyMatch.score("SCROLL", in: "scroll to top") != nil)
    }

    @Test func wordStartsAndRunsRankHigher() throws {
        let starts = try #require(FuzzyMatch.score("st", in: "Scroll to Top"))
        let middle = try #require(FuzzyMatch.score("st", in: "Paste"))
        #expect(starts > middle)
        let run = try #require(FuzzyMatch.score("prev", in: "Previous Prompt"))
        let scattered = try #require(FuzzyMatch.score("prev", in: "Paste Recent View"))
        #expect(run > scattered)
    }

    @Test func everyWordMustMatch() {
        #expect(FuzzyMatch.score("next prompt", in: "Jump to Next Prompt") != nil)
        #expect(FuzzyMatch.score("next theme", in: "Jump to Next Prompt") == nil)
    }

    @Test func titlesOutrankKeywords() throws {
        let title = try #require(FuzzyMatch.score("size", in: ["Font Size", "zoom"]))
        let keyword = try #require(FuzzyMatch.score("size", in: ["Zoom", "font size"]))
        #expect(title > keyword)
    }
}
