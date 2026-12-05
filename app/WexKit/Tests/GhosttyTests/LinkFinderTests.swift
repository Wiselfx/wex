import Testing
@testable import Ghostty

@Suite("Link finder")
struct LinkFinderTests {
    func row(_ text: String) -> RenderRow {
        let cells = text.unicodeScalars.map { scalar in
            var cell = RenderCell.blank
            cell.scalars = scalar == " " ? [] : [scalar]
            return cell
        }
        return RenderRow(y: 0, id: RenderRowID(high: 0, low: 0), cells: cells)
    }

    @Test func findsURLsWithColumns() {
        let links = LinkFinder.links(in: row("see https://example.com/a?b=1 and ftp://x.org/f"))
        #expect(links == [
            RowLink(columns: 4...28, url: "https://example.com/a?b=1"),
            RowLink(columns: 34...46, url: "ftp://x.org/f"),
        ])
    }

    @Test func trimsSentencePunctuationAndUnbalancedBrackets() {
        #expect(LinkFinder.links(in: row("(https://a.io/x).")).map(\.url) == ["https://a.io/x"])
        #expect(LinkFinder.links(in: row("https://en.wikipedia.org/wiki/A_(b)")).map(\.url) == ["https://en.wikipedia.org/wiki/A_(b)"])
        #expect(LinkFinder.links(in: row("\"https://q.dev\",")).map(\.url) == ["https://q.dev"])
    }

    @Test func ignoresBareSchemes() {
        #expect(LinkFinder.links(in: row("a :// b https:// c")).isEmpty)
    }

    @Test func linkAtColumn() {
        let r = row("go https://w.ex now")
        #expect(LinkFinder.link(in: r, at: 3)?.url == "https://w.ex")
        #expect(LinkFinder.link(in: r, at: 14)?.url == "https://w.ex")
        #expect(LinkFinder.link(in: r, at: 15) == nil)
    }

    @Test func readsOSC8Hyperlinks() throws {
        let terminal = try Terminal(cols: 20, rows: 2)
        terminal.write(Array("\u{1B}]8;;https://wex.dev\u{1B}\\link\u{1B}]8;;\u{1B}\\ x".utf8))
        #expect(terminal.hyperlink(at: CellPoint(column: 1, row: 0)) == "https://wex.dev")
        #expect(terminal.hyperlink(at: CellPoint(column: 5, row: 0)) == nil)
    }
}
