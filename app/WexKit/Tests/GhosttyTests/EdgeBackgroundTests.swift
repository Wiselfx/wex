import Testing
@testable import Ghostty

@Suite("Edge background")
struct EdgeBackgroundTests {
    let theme = RGB(r: 0, g: 0, b: 0)
    let editor = RGB(r: 30, g: 30, b: 46)
    let status = RGB(r: 80, g: 80, b: 120)

    func row(_ y: Int, _ edges: RGB?, middle: RGB? = nil) -> RenderRow {
        var edge = RenderCell.blank
        edge.background = edges
        var inner = RenderCell.blank
        inner.background = middle
        return RenderRow(y: y, id: RenderRowID(high: 0, low: UInt64(y)), cells: [edge, inner, inner, edge])
    }

    @Test func shellKeepsTheDefault() {
        let rows = (0 ..< 10).map { row($0, nil, middle: editor) }
        #expect(EdgeBackground.color(of: rows, fallback: theme) == theme)
    }

    @Test func fullScreenProgramWins() {
        // An editor painting every row, with a differently colored status line.
        let rows = (0 ..< 9).map { row($0, editor) } + [row(9, status)]
        #expect(EdgeBackground.color(of: rows, fallback: theme) == editor)
    }

    @Test func halfIsNotAMajority() {
        let rows = (0 ..< 5).map { row($0, editor) } + (5 ..< 10).map { row($0, nil) }
        #expect(EdgeBackground.color(of: rows, fallback: theme) == theme)
    }

    @Test func noRowsKeepTheDefault() {
        #expect(EdgeBackground.color(of: [], fallback: theme) == theme)
    }
}
