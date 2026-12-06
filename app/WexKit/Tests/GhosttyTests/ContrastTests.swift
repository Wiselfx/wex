import Testing
@testable import Ghostty

@Suite("Text contrast")
struct ContrastTests {
    let black = RGB(r: 0, g: 0, b: 0)
    let white = RGB(r: 255, g: 255, b: 255)

    @Test func ratiosMatchWCAG() {
        #expect(abs(black.contrast(with: white) - 21) < 0.01)
        #expect(abs(white.contrast(with: white) - 1) < 0.01)
    }

    @Test func lowContrastTextIsPushedApart() {
        let navy = RGB(r: 0, g: 0, b: 64)
        let dark = RGB(r: 10, g: 10, b: 40)
        let fixed = navy.ensuringContrast(3, against: dark)
        #expect(fixed.contrast(with: dark) >= 3)
        #expect(fixed.luminance > navy.luminance)
        // On a light background, toward black.
        let paleGray = RGB(r: 230, g: 230, b: 230)
        let onLight = paleGray.ensuringContrast(3, against: white)
        #expect(onLight.contrast(with: white) >= 3)
        #expect(onLight.luminance < paleGray.luminance)
    }

    @Test func colorsSnapToTheNearestThemeColor() {
        let red = RGB(r: 205, g: 49, b: 49)
        let blue = RGB(r: 36, g: 114, b: 200)
        let palette = [black, red, blue, white]
        #expect(RGB(r: 230, g: 40, b: 60).nearest(in: palette) == red)
        #expect(RGB(r: 20, g: 90, b: 240).nearest(in: palette) == blue)
        #expect(RGB(r: 240, g: 240, b: 235).nearest(in: palette) == white)
        #expect(red.nearest(in: []) == red)
    }

    @Test func enoughContrastIsKept() {
        let green = RGB(r: 80, g: 250, b: 123)
        #expect(green.ensuringContrast(3, against: black) == green)
        #expect(green.ensuringContrast(1, against: green) == green)
    }
}
