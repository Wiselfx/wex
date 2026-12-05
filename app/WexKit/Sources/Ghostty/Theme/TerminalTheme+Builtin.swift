extension TerminalTheme {
    /// Themes that ship with the app, Wex's own first.
    public static let builtin: [TerminalTheme] = [
        wexDark, wexLight,
        make("Catppuccin Mocha", "1e1e2e", "cdd6f4", "f5e0dc",
             "45475a f38ba8 a6e3a1 f9e2af 89b4fa f5c2e7 94e2d5 bac2de 585b70 f38ba8 a6e3a1 f9e2af 89b4fa f5c2e7 94e2d5 a6adc8"),
        make("Catppuccin Latte", "eff1f5", "4c4f69", "dc8a78",
             "5c5f77 d20f39 40a02b df8e1d 1e66f5 ea76cb 179299 acb0be 6c6f85 d20f39 40a02b df8e1d 1e66f5 ea76cb 179299 bcc0cc"),
        make("Tokyo Night", "1a1b26", "c0caf5", "c0caf5",
             "15161e f7768e 9ece6a e0af68 7aa2f7 bb9af7 7dcfff a9b1d6 414868 f7768e 9ece6a e0af68 7aa2f7 bb9af7 7dcfff c0caf5"),
        make("Dracula", "282a36", "f8f8f2", "f8f8f2",
             "21222c ff5555 50fa7b f1fa8c bd93f9 ff79c6 8be9fd f8f8f2 6272a4 ff6e6e 69ff94 ffffa5 d6acff ff92df a4ffff ffffff"),
        make("Gruvbox Dark", "282828", "ebdbb2", "ebdbb2",
             "282828 cc241d 98971a d79921 458588 b16286 689d6a a89984 928374 fb4934 b8bb26 fabd2f 83a598 d3869b 8ec07c ebdbb2"),
        make("Nord", "2e3440", "d8dee9", "d8dee9",
             "3b4252 bf616a a3be8c ebcb8b 81a1c1 b48ead 88c0d0 e5e9f0 4c566a bf616a a3be8c ebcb8b 81a1c1 b48ead 8fbcbb eceff4"),
        make("Solarized Dark", "002b36", "839496", "93a1a1",
             "073642 dc322f 859900 b58900 268bd2 d33682 2aa198 eee8d5 002b36 cb4b16 586e75 657b83 839496 6c71c4 93a1a1 fdf6e3"),
        make("Solarized Light", "fdf6e3", "657b83", "586e75",
             "073642 dc322f 859900 b58900 268bd2 d33682 2aa198 eee8d5 002b36 cb4b16 586e75 657b83 839496 6c71c4 93a1a1 fdf6e3"),
    ]

    public static let wexDark = make("Wex Dark", "101114", "dcdfe4", "dcdfe4",
        "1d1f23 e06c75 98c379 e5c07b 61afef c678dd 56b6c2 abb2bf 5c6370 ef7b84 a9d48a f0cd8c 74bdf8 d38aea 69c5d0 e6e9ee")

    public static let wexLight = make("Wex Light", "fafafa", "383a42", "526eff",
        "383a42 e45649 50a14f c18401 4078f2 a626a4 0184bc a0a1a7 696c77 e45649 50a14f c18401 4078f2 a626a4 0184bc fafafa")

    private static func make(_ name: String, _ background: String, _ foreground: String, _ cursor: String, _ palette: String) -> TerminalTheme {
        func color(_ hex: some StringProtocol) -> RGB { RGB(hex: String(hex)) ?? RGB(r: 0, g: 0, b: 0) }
        return TerminalTheme(
            name: name, background: color(background), foreground: color(foreground), cursor: color(cursor),
            palette: palette.split(separator: " ").map(color)
        )
    }
}
