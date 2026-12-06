import Ghostty
import SwiftUI
import WexProtocol

/// A tab in the home list: the program's tile, one line of text (the name, then the working
/// directory in a lighter style), small accessories, the working indicator and a chevron.
/// One height whatever the tab reports; status text, ports and progress belong to the
/// activity view. The row is one element for VoiceOver, selected while its terminal is shown.
struct TabRow: View {
    let block: BlockInfo
    /// Panes in the tab's window; shown when more than one.
    var panes = 1
    var needsAttention = false
    var isMuted = false
    /// The terminal of this row is the one shown.
    var isOpen = false

    @Environment(TerminalSettings.self) private var settings

    var body: some View {
        HStack(spacing: HomeListMetrics.rowSpacing) {
            ProgramTile(block: block)
            titleLine
            Spacer(minLength: 0)
            if isMuted {
                Image(systemName: "bell.slash")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Muted")
            }
            if panes > 1 {
                Label("\(panes)", systemImage: "rectangle.split.2x1")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("\(panes) panes")
            }
            if needsAttention {
                Circle()
                    .fill(.tint)
                    .frame(width: 8, height: 8)
                    .accessibilityLabel("Unread")
            }
            workingSlot
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.leading, HomeListMetrics.sideMargin)
        .padding(.trailing, 20)
        .frame(minHeight: HomeListMetrics.rowMinHeight)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityValue(listedState == .working ? Text("Working") : Text(""))
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }

    /// The name, then the directory, on one line; the directory gives way first.
    private var titleLine: some View {
        let name = Text(verbatim: title).fontWeight(needsAttention ? .semibold : .regular)
        let place = Text(verbatim: block.shortDirectory).foregroundStyle(.secondary)
        return Text("\(name) \(place)")
            .font(.body)
            .lineLimit(1)
    }

    /// Between the title and the chevron: three dots while the program works, a dot for another
    /// status the lists show. Appears and leaves by fading.
    @ViewBuilder private var workingSlot: some View {
        if listedState == .working {
            WorkingDots()
                .foregroundStyle(.secondary)
                .transition(.opacity.animation(Motion.fading(Motion.working)))
        } else if let state = listedState {
            ActivityDot(state: state)
                .transition(.opacity.animation(Motion.fading(Motion.working)))
        }
    }

    /// The program's status when it is not idle and its kind shows in lists.
    private var listedState: Activity.State? {
        let state = block.activity.effectiveState
        guard state != .idle, AlertKind(state)?.showsInList == true else { return nil }
        return state
    }

    private var title: String {
        let name = block.displayName(preferringGenerated: settings.prefersGeneratedTitles)
        return name.isEmpty ? String(localized: "Shell") : name
    }
}
