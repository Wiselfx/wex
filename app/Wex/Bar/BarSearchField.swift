import SwiftUI

/// The search field of a glass row: a capsule with a magnifier, a plain text field and, once
/// there is text, Clear search. Takes the keyboard when it appears. When the keyboard goes
/// while the field is empty, `end` is called.
struct BarSearchField: View {
    @Binding var query: String
    let space: Namespace.ID
    let end: () -> Void
    @FocusState private var isFocused: Bool
    @ScaledMetric(relativeTo: .body) private var height = GlassBar.piece

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Search", text: $query)
                .focused($isFocused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .accessibilityIdentifier("bar-search-field")
            if !query.isEmpty {
                Button("Clear search", systemImage: "xmark.circle.fill", action: clear)
                    .labelStyle(.iconOnly)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: height)
        .glassEffect(.regular.interactive(), in: .capsule)
        .glassEffectID("search", in: space)
        .onAppear { isFocused = true }
        .onChange(of: isFocused) { _, focused in
            if !focused, query.isEmpty { end() }
        }
    }

    /// Empties the field; the keyboard stays.
    private func clear() {
        withAnimation(Motion.morphing(Motion.chrome)) { query = "" }
    }
}
