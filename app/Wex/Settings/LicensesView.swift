import SwiftUI

/// Licenses of the software and fonts the app ships.
struct LicensesView: View {
    private static let entries: [(name: String, license: String, url: String)] = [
        ("Ghostty (libghostty-vt)", "MIT", "https://github.com/ghostty-org/ghostty"),
        ("libghostty-rs", "MIT", "https://github.com/Uzaaft/libghostty-rs"),
        ("libtailscale, TailscaleKit", "BSD-3-Clause", "https://github.com/tailscale/libtailscale"),
        ("JetBrains Mono", "SIL Open Font License 1.1", "https://github.com/JetBrains/JetBrainsMono"),
        ("Symbols Nerd Font", "MIT", "https://github.com/ryanoasis/nerd-fonts"),
    ]

    var body: some View {
        List(Self.entries, id: \.name) { entry in
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                Text(entry.license)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let url = URL(string: entry.url) {
                    Link(entry.url, destination: url)
                        .font(.caption)
                }
            }
        }
        .navigationTitle("Licenses")
    }
}
