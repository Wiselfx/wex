/// Space around the grid inside the drawable, in device pixels, and which edges take the
/// colour of the cells next to them.
///
/// Left and right always extend: a coloured row (status line, diff, selection to the
/// edge) reaches the screen edge instead of stopping at the padding. Top and bottom extend
/// only for full-screen programs, which paint the whole screen; in history the top and
/// bottom rows change as text scrolls past.
struct Margins: Equatable {
    var left: Float = 0
    var top: Float = 0
    var right: Float = 0
    var bottom: Float = 0
    var extendsVertically = false
}
