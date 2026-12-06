import SwiftUI

/// The eye piece of the glass row: swaps the terminal list for the activity view. Filled and
/// tinted with the accent while on. A long press offers Mark All as Read, how the view groups
/// its rows, and whether idle programs are listed. The count of what needs the user is in
/// its accessibility value only.
struct ActivityEyeButton: View {
    @Binding var isOn: Bool
    @Binding var grouping: ActivityGrouping
    @Binding var showsIdle: Bool
    let attentionCount: Int
    let markAllRead: () -> Void

    var body: some View {
        GlassCircleButton(
            "Activity", systemImage: isOn ? "eye.fill" : "eye", isTinted: isOn,
            shortcut: KeyboardShortcut("a", modifiers: [.command, .shift]), action: toggle
        )
        .accessibilityValue(value)
        .contextMenu {
            Button("Mark All as Read", systemImage: "checkmark.circle", action: markAllRead)
                .disabled(attentionCount == 0)
            Section("Group By") {
                Picker("Group By", selection: $grouping) {
                    ForEach(ActivityGrouping.allCases) { option in
                        Label(option.title, systemImage: option.symbol)
                            .tag(option)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            Toggle("Show Idle Processes", systemImage: "moon.zzz", isOn: $showsIdle)
        }
    }

    private func toggle() {
        withAnimation(Motion.moving(Motion.swap)) { isOn.toggle() }
    }

    private var value: LocalizedStringKey {
        switch (isOn, attentionCount) {
        case (false, 0): "Shows all tabs"
        case (false, _): "Shows all tabs, \(attentionCount) need attention"
        case (true, 0): "Shows only tabs with activity"
        case (true, _): "Shows only tabs with activity, \(attentionCount) need attention"
        }
    }
}
