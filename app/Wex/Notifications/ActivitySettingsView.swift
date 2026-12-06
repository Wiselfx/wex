import SwiftUI

/// Per-status switches: shown in lists, notifies, counts toward the app icon badge, plays
/// a sound. Program notifications (OSC 9, OSC 777) have notify and sound only.
struct ActivitySettingsView: View {
    @AppStorage(ActivityNotifier.enabledKey) private var notifies = true

    var body: some View {
        Form {
            Section {
                Toggle("Notifications", isOn: $notifies)
            } footer: {
                Text("Notifications come only for terminals not on screen. Tapping one opens its terminal.")
            }
            ForEach(AlertKind.allCases) { kind in
                KindSection(kind: kind)
            }
        }
        .navigationTitle("Activity")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct KindSection: View {
    let kind: AlertKind
    @AppStorage private var list: Bool
    @AppStorage private var notify: Bool
    @AppStorage private var badge: Bool
    @AppStorage private var sound: Bool

    init(kind: AlertKind) {
        self.kind = kind
        _list = AppStorage(wrappedValue: kind.defaultList, kind.listKey)
        _notify = AppStorage(wrappedValue: kind.defaultNotify, kind.notifyKey)
        _badge = AppStorage(wrappedValue: kind.defaultBadge, kind.badgeKey)
        _sound = AppStorage(wrappedValue: kind.defaultSound, kind.soundKey)
    }

    var body: some View {
        Section(String(localized: kind.title)) {
            if kind.isStatus {
                Toggle("Show in Lists", isOn: $list)
            }
            Toggle("Notify", isOn: $notify)
            if kind.isStatus, kind != .working {
                Toggle("Count in App Icon Badge", isOn: $badge)
            }
            Toggle("Play Sound", isOn: $sound)
                .disabled(!notify)
        }
    }
}
