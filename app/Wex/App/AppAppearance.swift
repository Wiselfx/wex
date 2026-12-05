import Ghostty
import SwiftUI
import UIKit

/// Applies Settings > Appearance to the whole app: the color scheme (on every window, so
/// sheets follow too), and with Tint with Theme the current theme's accent on controls.
struct AppAppearance: ViewModifier {
    let settings: TerminalSettings
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .tint(settings.tintsWithTheme ? Self.accent(of: settings.theme(dark: colorScheme == .dark)) : nil)
            .onChange(of: settings.colorScheme, initial: true) { _, scheme in
                Self.apply(scheme)
            }
    }

    /// The theme's cursor color, else its blue, else its text color.
    static func accent(of theme: TerminalTheme) -> Color {
        Color(theme.cursor ?? (theme.palette.count > 4 ? theme.palette[4] : theme.foreground))
    }

    private static func apply(_ scheme: AppColorScheme) {
        let style: UIUserInterfaceStyle = switch scheme {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
        for case let windowScene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in windowScene.windows {
                window.overrideUserInterfaceStyle = style
            }
        }
    }
}
