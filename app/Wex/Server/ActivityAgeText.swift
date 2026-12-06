import SwiftUI
import WexProtocol

/// How long ago a status began, as ``ActivityAge`` words: footnote, tertiary, monospaced
/// digits. Re-evaluated every 30 s. VoiceOver reads the relative date in full.
struct ActivityAgeText: View {
    let since: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            Text(verbatim: ActivityAge.text(context.date.timeIntervalSince(since)))
                .accessibilityLabel(Text(since, format: .relative(presentation: .named)))
        }
        .font(.footnote)
        .foregroundStyle(.tertiary)
        .monospacedDigit()
        .lineLimit(1)
    }
}
