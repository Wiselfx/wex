/// The background a program paints along the screen's left and right edges: the color
/// most of the rows' first and last cells share, when more than half of those cells have
/// it. Otherwise (a shell, or a program that leaves the default background) `fallback`.
///
/// Used to color the screen around the terminal to match a full-screen program.
public enum EdgeBackground {
    public static func color(of rows: [RenderRow], fallback: RGB) -> RGB {
        var counts: [RGB: Int] = [:]
        var total = 0
        for row in rows {
            guard let first = row.cells.first, let last = row.cells.last else { continue }
            for cell in [first, last] {
                total += 1
                counts[cell.background ?? fallback, default: 0] += 1
            }
        }
        guard let (color, count) = counts.max(by: { $0.value < $1.value }), count * 2 > total else {
            return fallback
        }
        return color
    }
}
