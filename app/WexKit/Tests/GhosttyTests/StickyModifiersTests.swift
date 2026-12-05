import Ghostty
import Testing

@Suite("Sticky modifiers")
struct StickyModifiersTests {
    @Test func oneTapAppliesToTheNextKeyOnly() {
        var modifiers = StickyModifiers()
        modifiers.tap(.control, at: 0)
        #expect(modifiers.state(of: .control) == .once)
        #expect(modifiers.consume() == .control)
        #expect(modifiers.consume() == [])
        #expect(modifiers.state(of: .control) == .off)
    }

    @Test func doubleTapLocksUntilTappedAgain() {
        var modifiers = StickyModifiers()
        modifiers.tap(.control, at: 0)
        modifiers.tap(.control, at: 0.2)
        #expect(modifiers.state(of: .control) == .locked)
        #expect(modifiers.consume() == .control)
        #expect(modifiers.consume() == .control)
        modifiers.tap(.control, at: 5)
        #expect(modifiers.state(of: .control) == .off)
        // The tap that unlocked does not count towards a new double tap.
        modifiers.tap(.control, at: 5.1)
        #expect(modifiers.state(of: .control) == .once)
    }

    @Test func slowSecondTapCancels() {
        var modifiers = StickyModifiers()
        modifiers.tap(.alt, at: 0)
        modifiers.tap(.alt, at: 1)
        #expect(modifiers.state(of: .alt) == .off)
        #expect(modifiers.consume() == [])
    }

    @Test func modifiersCombine() {
        var modifiers = StickyModifiers()
        modifiers.tap(.control, at: 0)
        modifiers.tap(.control, at: 0.1)
        modifiers.tap(.shift, at: 0.2)
        // A tap on another modifier between two taps is not a double tap.
        modifiers.tap(.alt, at: 1)
        modifiers.tap(.shift, at: 1.1)
        #expect(modifiers.state(of: .shift) == .off)
        #expect(modifiers.consume() == [.control, .alt])
        #expect(modifiers.active == .control)
    }
}
