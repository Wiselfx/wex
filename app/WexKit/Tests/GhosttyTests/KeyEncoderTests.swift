import Testing
@testable import Ghostty

@Suite("Key encoder")
struct KeyEncoderTests {
    func bytes(_ s: String) -> [UInt8] { Array(s.utf8) }

    @Test func followsApplicationCursorMode() throws {
        let encoder = try KeyEncoder()
        let terminal = try Terminal(cols: 20, rows: 4)
        #expect(encoder.encode(KeyPress(key: .up), for: terminal) == bytes("\u{1b}[A"))
        // vim, less and friends switch arrows to application mode (DECCKM).
        terminal.write(bytes("\u{1b}[?1h"))
        #expect(encoder.encode(KeyPress(key: .up), for: terminal) == bytes("\u{1b}OA"))
    }

    @Test func controlLettersAndSpecialKeys() throws {
        let encoder = try KeyEncoder()
        let terminal = try Terminal(cols: 20, rows: 4)
        #expect(encoder.encode(KeyPress(key: .letter("c"), modifiers: .control), for: terminal) == [0x03])
        #expect(encoder.encode(KeyPress(key: .enter, text: "\r"), for: terminal) == [0x0D])
        #expect(encoder.encode(KeyPress(key: .backspace), for: terminal) == [0x7F])
        #expect(encoder.encode(KeyPress(key: .tab, text: "\t"), for: terminal) == [0x09])
        #expect(encoder.encode(KeyPress(key: .escape), for: terminal) == [0x1B])
        let shiftedRight = encoder.encode(KeyPress(key: .right, modifiers: .shift), for: terminal)
        #expect(shiftedRight == bytes("\u{1b}[1;2C"))
    }

    @Test func functionKeys() throws {
        let encoder = try KeyEncoder()
        let terminal = try Terminal(cols: 20, rows: 4)
        #expect(encoder.encode(KeyPress(key: .function(1)), for: terminal) == bytes("\u{1b}OP"))
        #expect(encoder.encode(KeyPress(key: .function(5)), for: terminal) == bytes("\u{1b}[15~"))
        #expect(encoder.encode(KeyPress(key: .function(12)), for: terminal) == bytes("\u{1b}[24~"))
    }

    @Test func plainTextPassesThrough() throws {
        let encoder = try KeyEncoder()
        #expect(encoder.encode(KeyPress(key: .unidentified, text: "é"), for: nil) == bytes("é"))
        #expect(encoder.encode(KeyPress(key: .letter("a"), text: "a", unshifted: "a"), for: nil) == bytes("a"))
    }

    @Test func kittyKeyboardProtocol() throws {
        let encoder = try KeyEncoder()
        let terminal = try Terminal(cols: 20, rows: 4)
        // A program pushes "disambiguate escape codes": Escape becomes unambiguous.
        terminal.write(bytes("\u{1b}[>1u"))
        #expect(encoder.encode(KeyPress(key: .escape), for: terminal) == bytes("\u{1b}[27u"))
    }
}
