/// Where a scroll gesture goes, decided as Ghostty does (`Surface.scrollCallback`):
///
/// 1. The program tracks the mouse: wheel reports (buttons 4/5), one per line.
/// 2. Alternate screen with alternate scroll (mode 1007) on: cursor up/down keys, one per
///    line, in the form cursor-key mode (1) asks for.
/// 3. Otherwise: the viewport scrolls through history.
extension Terminal {
    /// Input bytes for scrolling `lines` (negative: up, toward older output) at pixel
    /// (`x`, `y`), or `nil` when the viewport should scroll instead.
    public func wheelInput(lines: Int, x: Float, y: Float, geometry: MouseGeometry, encoder: MouseEncoder) -> [UInt8]? {
        guard lines != 0 else { return [] }
        let up = lines < 0
        if isMouseTracking {
            let step = encoder.wheel(up: up, x: x, y: y, geometry: geometry, for: self)
            return Array([[UInt8]](repeating: step, count: abs(lines)).joined())
        }
        if isAlternateScreen, decMode(1007) ?? false {
            let application = decMode(1) ?? false
            let step: [UInt8] = [0x1B, application ? 0x4F : 0x5B, up ? 0x41 : 0x42]
            return Array([[UInt8]](repeating: step, count: abs(lines)).joined())
        }
        return nil
    }
}
