import Testing
@testable import Ghostty

@Suite("Terminal search")
struct TerminalSearchTests {
    @Test func findsMatchesInScrollbackNewestFirst() throws {
        let terminal = try Terminal(cols: 40, rows: 5)
        for n in 0..<30 {
            terminal.write(Array("line \(n)\(n % 10 == 3 ? " Needle" : "")\r\n".utf8))
        }
        let search = try TerminalSearch(terminal: terminal)
        search.needle = "needle"
        search.run()
        #expect(search.total == 3)
        #expect(search.selectedIndex == nil)
        search.select(.older)
        #expect(search.selectedIndex == 0)
        let newest = try #require(search.selectedRow)
        #expect(terminal.selectedText() == "Needle")
        search.select(.older)
        let older = try #require(search.selectedRow)
        #expect(older == newest - 10)
        search.select(.newer)
        #expect(search.selectedRow == newest)
        search.needle = ""
        search.run()
        #expect(search.total == 0)
    }

    @Test func advancesInSteps() throws {
        let terminal = try Terminal(cols: 40, rows: 5)
        for n in 0..<2000 { terminal.write(Array("row \(n) abc\r\n".utf8)) }
        let search = try TerminalSearch(terminal: terminal)
        search.needle = "ABC"
        var turns = 0
        while !search.advance(steps: 1), turns < 10_000 { turns += 1 }
        #expect(search.total == 2000)
    }
}
