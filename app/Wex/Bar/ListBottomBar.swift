import SwiftUI

/// The glass row at the foot of a list screen: a Settings circle, a capsule of search and
/// filter, and an optional trailing circle, all in one glass container so they merge and
/// split as they move. Meant for `safeAreaBar(edge: .bottom)`.
///
/// Search turns the row into a wide field and a Dismiss search circle, just above the
/// keyboard. Settings and the trailing circle leave; after the field closes they return one
/// by one, the trailing circle first.
struct ListBottomBar<Filter: View, Trailing: View>: View {
    @Binding var query: String
    @Binding var isSearching: Bool
    let openSettings: () -> Void
    private let filter: Filter
    private let trailing: Trailing
    @Namespace private var space
    /// Settings and the trailing circle are in the row; they lag behind the field closing.
    @State private var showsSettings = true
    @State private var showsTrailing = true

    init(
        query: Binding<String>, isSearching: Binding<Bool>, openSettings: @escaping () -> Void,
        @ViewBuilder filter: () -> Filter, @ViewBuilder trailing: () -> Trailing
    ) {
        _query = query
        _isSearching = isSearching
        self.openSettings = openSettings
        self.filter = filter()
        self.trailing = trailing()
    }

    var body: some View {
        GlassEffectContainer(spacing: GlassBar.gap) {
            HStack(spacing: GlassBar.gap) {
                if isSearching {
                    BarSearchField(query: $query, space: space, end: endSearch)
                    GlassCircleButton("Dismiss search", systemImage: "xmark", shortcut: .cancelAction, action: endSearch)
                        .accessibilityIdentifier("bar-dismiss-search")
                        .glassEffectID("trailing", in: space)
                } else {
                    if showsSettings {
                        GlassCircleButton("Settings", systemImage: "gear", action: openSettings)
                            .accessibilityIdentifier("bar-settings")
                            .glassEffectID("settings", in: space)
                            .glassEffectTransition(.materialize)
                    }
                    Spacer(minLength: 0)
                    BarCapsule(search: beginSearch) { filter }
                        .glassEffectID("search", in: space)
                    if showsTrailing {
                        trailing
                            .glassEffectID("trailing", in: space)
                            .glassEffectTransition(.materialize)
                    }
                }
            }
        }
        .padding(.horizontal, isSearching ? GlassBar.searchInset : GlassBar.inset)
        .padding(.top, GlassBar.top)
        .padding(.bottom, isSearching ? GlassBar.keyboardGap : GlassBar.bottom)
        .task(id: isSearching) { await settle() }
    }

    private func beginSearch() {
        withAnimation(Motion.morphing(Motion.chrome)) { isSearching = true }
    }

    private func endSearch() {
        withAnimation(Motion.morphing(Motion.chrome)) {
            query = ""
            isSearching = false
        }
    }

    /// Brings the trailing circle back, then Settings, once the field has closed.
    private func settle() async {
        if isSearching {
            showsSettings = false
            showsTrailing = false
            return
        }
        guard !showsSettings || !showsTrailing else { return }
        try? await Task.sleep(for: Motion.chromeStagger)
        guard !Task.isCancelled else { return }
        withAnimation(Motion.morphing(Motion.chrome)) { showsTrailing = true }
        try? await Task.sleep(for: Motion.chromeStagger)
        guard !Task.isCancelled else { return }
        withAnimation(Motion.morphing(Motion.chrome)) { showsSettings = true }
    }
}

extension ListBottomBar where Trailing == EmptyView {
    /// A row with no trailing circle.
    init(
        query: Binding<String>, isSearching: Binding<Bool>, openSettings: @escaping () -> Void,
        @ViewBuilder filter: () -> Filter
    ) {
        self.init(query: query, isSearching: isSearching, openSettings: openSettings, filter: filter) { EmptyView() }
    }
}
