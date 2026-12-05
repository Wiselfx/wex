import SwiftUI

/// Licenses of the software and fonts the app ships.
struct LicensesView: View {
    private static let entries: [(name: String, license: String, url: String)] = [
        ("Ghostty (libghostty-vt)", "MIT", "https://github.com/ghostty-org/ghostty"),
        ("libghostty-rs", "MIT", "https://github.com/Uzaaft/libghostty-rs"),
        ("libtailscale, TailscaleKit", "BSD-3-Clause", "https://github.com/tailscale/libtailscale"),
        ("JetBrains Mono", "SIL Open Font License 1.1", "https://github.com/JetBrains/JetBrainsMono"),
        ("Symbols Nerd Font", "MIT", "https://github.com/ryanoasis/nerd-fonts"),
        ("Simple Icons (program marks)", "CC0 1.0", "https://github.com/simple-icons/simple-icons"),
    ]

    var body: some View {
        List {
            Section {
                ForEach(Self.entries, id: \.name) { entry in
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
            }
            Section {
                ForEach(ProgramMarks.attributions, id: \.title) { mark in
                    LabeledContent(mark.title, value: mark.license)
                }
            } header: {
                Text("Program Marks")
            } footer: {
                Text("Marks via Simple Icons under the licenses listed. Each mark is a trademark of its owner and identifies the program running in a terminal.")
            }
        }
        .navigationTitle("Licenses")
    }
}
