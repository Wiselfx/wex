import SwiftUI

/// The glass row of the home list: Settings, search and filter, and the activity eye.
/// The filter menu holds the sort and the activity view, which the eye mirrors, then the
/// hosts to show and Add Host.
struct HomeBottomBar: View {
    @Binding var query: String
    @Binding var isSearching: Bool
    @Binding var sortsByActivity: Bool
    @Binding var onlyActivity: Bool
    @Binding var grouping: ActivityGrouping
    @Binding var showsIdle: Bool
    @Binding var hostFilter: HostFilter
    let hosts: [SavedHost]
    let attentionCount: Int
    let openSettings: () -> Void
    let markAllRead: () -> Void
    let addHost: () -> Void

    var body: some View {
        ListBottomBar(query: $query, isSearching: $isSearching, openSettings: openSettings) {
            Section {
                Toggle("Sort by Activity", systemImage: "arrow.up.arrow.down", isOn: $sortsByActivity)
                Toggle("Only Activity", systemImage: "eye", isOn: activityView)
            }
            Section {
                HostFilterMenu(hosts: hosts, filter: $hostFilter, addHost: addHost)
            }
        } trailing: {
            ActivityEyeButton(
                isOn: $onlyActivity, grouping: $grouping, showsIdle: $showsIdle,
                attentionCount: attentionCount, markAllRead: markAllRead
            )
            .accessibilityIdentifier("bar-activity")
        }
    }

    /// The activity view, swapped in with the eye's motion.
    private var activityView: Binding<Bool> {
        Binding { onlyActivity } set: { value in
            withAnimation(Motion.moving(Motion.swap)) { onlyActivity = value }
        }
    }
}
