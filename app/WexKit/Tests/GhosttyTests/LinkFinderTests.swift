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

    @Test func joinsALinkAcrossWrappedRows() {
        var first = row("see https://example.c")
        first.wraps = true
        var second = row("om/long/path and more")
        second.y = 1
        let third = { var r = row("https://other.io"); r.y = 2; return r }()
        let rows = [first, second, third]
        #expect(LinkFinder.link(in: rows, y: 0, column: 6)?.url == "https://example.com/long/path")
        #expect(LinkFinder.link(in: rows, y: 1, column: 3)?.url == "https://example.com/long/path")
        #expect(LinkFinder.link(in: rows, y: 1, column: 18) == nil)
        #expect(LinkFinder.link(in: rows, y: 2, column: 2)?.url == "https://other.io")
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

    @Test func findsPathsOutsideURLs() {
        let links = LinkFinder.links(in: row("edit src/main.rs:12:5 and /etc/hosts, see https://a.io/x/y.md"))
        #expect(links.map(\.url) == ["src/main.rs", "/etc/hosts", "https://a.io/x/y.md"])
        #expect(links.map(\.kind) == [.path, .path, .url])
        #expect(links[0].columns == 5...20)
    }

    @Test func pathsNeedAShape() {
        #expect(LinkFinder.path(in: "~/notes.txt") == "~/notes.txt")
        #expect(LinkFinder.path(in: "./run") == "./run")
        #expect(LinkFinder.path(in: "a/b.swift:3") == "a/b.swift")
        #expect(LinkFinder.path(in: "and/or") == nil)
        #expect(LinkFinder.path(in: "1/2.5") == nil)
        #expect(LinkFinder.path(in: "/") == nil)
        #expect(LinkFinder.path(in: "readme.md") == nil)
        #expect(LinkFinder.path(in: "//x") == nil)
    }
}
