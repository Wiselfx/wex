/// One entry in the command palette: runs an action or opens a page.
struct PaletteCommand: Identifiable {
    enum Page: Hashable {
        case themes
        case forwardPort
    }

    /// Stable, for the recent list.
    let id: String
    let title: String
    let symbol: String
    var shortcut: String?
    /// Other words it is found by.
    var keywords: [String] = []
    var page: Page?
    var run: () -> Void = {}
}
