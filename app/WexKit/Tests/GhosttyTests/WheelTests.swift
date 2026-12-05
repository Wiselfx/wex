import Testing
@testable import Ghostty

@Suite("Mouse input")
struct WheelTests {
    let geometry = MouseGeometry(screenWidth: 800, screenHeight: 480, cellWidth: 10, cellHeight: 20)

    func terminal(_ setup: String) throws -> Terminal {
        let terminal = try Terminal(cols: 80, rows: 24)
        terminal.write(Array(setup.utf8))
        return terminal
    }

    @Test func primaryScreenScrollsTheViewport() throws {
        let encoder = try MouseEncoder()
        #expect(try terminal("").wheelInput(lines: -3, x: 0, y: 0, geometry: geometry, encoder: encoder) == nil)
    }

    @Test func alternateScreenSendsCursorKeys() throws {
        let encoder = try MouseEncoder()
        let alt = try terminal("\u{1B}[?1049h")
        #expect(alt.isAlternateScreen)
        #expect(alt.wheelInput(lines: -2, x: 0, y: 0, geometry: geometry, encoder: encoder) == Array("\u{1B}[A\u{1B}[A".utf8))
        alt.write(Array("\u{1B}[?1h".utf8))
        #expect(alt.wheelInput(lines: 1, x: 0, y: 0, geometry: geometry, encoder: encoder) == Array("\u{1B}OB".utf8))
        alt.write(Array("\u{1B}[?1007l".utf8))
        #expect(alt.wheelInput(lines: 1, x: 0, y: 0, geometry: geometry, encoder: encoder) == nil)
    }

    @Test func mouseTrackingSendsWheelReports() throws {
        let encoder = try MouseEncoder()
        let tracked = try terminal("\u{1B}[?1000h\u{1B}[?1006h")
        #expect(tracked.isMouseTracking)
        // Column 3, row 2 (1-based in SGR) for pixel (25, 30) with 10x20 cells.
        #expect(tracked.wheelInput(lines: -1, x: 25, y: 30, geometry: geometry, encoder: encoder) == Array("\u{1B}[<64;3;2M".utf8))
        #expect(tracked.wheelInput(lines: 2, x: 25, y: 30, geometry: geometry, encoder: encoder) == Array("\u{1B}[<65;3;2M\u{1B}[<65;3;2M".utf8))
    }

    @Test func tapsAreClicksOnlyWhenTracked() throws {
        let encoder = try MouseEncoder()
        #expect(encoder.click(x: 25, y: 30, geometry: geometry, for: try terminal("")).isEmpty)
        let tracked = try terminal("\u{1B}[?1000h\u{1B}[?1006h")
        #expect(encoder.click(x: 25, y: 30, geometry: geometry, for: tracked) == Array("\u{1B}[<0;3;2M\u{1B}[<0;3;2m".utf8))
        #expect(encoder.click(.right, x: 5, y: 5, geometry: geometry, for: tracked) == Array("\u{1B}[<2;1;1M\u{1B}[<2;1;1m".utf8))
    }
}
