import Ghostty
import SwiftUI

/// A short shell session drawn in a theme's colors, then its 16 ANSI colors.
struct ThemePreview: View {
    let theme: TerminalTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            line(span("~/src", 4), span(" $ ", 2), span("ls"), cursor: false)
            line(span("README.md  "), span("src/  ", 12), span("build.sh", 10))
            line(span("~/src", 4), span(" $ ", 2), span("make test"), cursor: false)
            line(span("warning: ", 11), span("unused variable "), span("x", 13))
            line(span("error: ", 9), span("expected "), span("\"str\"", 14))
            line(span("✓ ", 2), span("41 passed  "), span("✗ ", 1), span("1 failed"))
            line(span("~/src", 4), span(" $ ", 2), cursor: true)
            HStack(spacing: 3) {
                ForEach(0..<16, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color(theme.palette[index]))
                        .frame(height: 10)
                }
            }
            .padding(.top, 8)
        }
        .font(.system(.footnote, design: .monospaced))
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(theme.background))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Theme preview")
    }

    /// A run of text in palette color `index`, or the foreground.
    private func span(_ text: String, _ index: Int? = nil) -> (String, RGB) {
        (text, index.map { theme.palette[$0] } ?? theme.foreground)
    }

    private func line(_ spans: (String, RGB)..., cursor: Bool = false) -> some View {
        HStack(spacing: 0) {
            ForEach(spans.indices, id: \.self) { i in
                Text(verbatim: spans[i].0)
                    .foregroundStyle(Color(spans[i].1))
            }
            if cursor {
                Rectangle()
                    .fill(Color(theme.cursor ?? theme.foreground))
                    .frame(width: 8, height: 15)
            }
        }
        .lineLimit(1)
    }
}
