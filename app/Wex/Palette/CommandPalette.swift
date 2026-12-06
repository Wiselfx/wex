import Ghostty
import SwiftUI
import WexClient
import WexProtocol

/// Search over the server's terminals and the terminal's commands, as a card at the top of
/// the screen: a search field and Close, then results. With no query: recent commands,
/// terminals, all commands. One row is lit (the first, until the arrow keys move it);
/// Return runs it. A chosen command goes
/// to `chose` as the palette closes; the presenter runs it once the card is gone, so a
/// command may present UI of its own.
///
/// Commands with a page (themes, port forwarding) open it in the card, with a back button.
/// The card sits inside the app's navigation stack, so it keeps its own page state rather
/// than a nested `NavigationStack`, which would reset the outer one.
struct CommandPalette: View {
    let blocks: [BlockInfo]
    let current: BlockID
    let commands: [PaletteCommand]
    /// Where a terminal is: its session and window, shown under its name and searched.
    var context: (BlockID) -> String? = { _ in nil }
    /// Ports the current terminal listens on, offered by Forward Port.
    var listening: [UInt16] = []
    /// The command that opens a port, run once the palette has gone.
    var portCommand: ((UInt16, String?) -> PaletteCommand)?
    let showBlock: (BlockID) -> Void
    let chose: (PaletteCommand) -> Void
    /// Takes the palette away.
    let close: () -> Void
    @State private var query = ""
    @FocusState private var isSearching: Bool
    /// The lit row, in display order: Return runs it; the arrow keys move it.
    @State private var selection = 0
    /// The open page; nil: search and results.
    @State private var page: PaletteCommand.Page?
    @AppStorage("palette.recent") private var recentIDs = ""
    private static let recentCount = 4

    @Environment(TerminalSettings.self) private var settings

    var body: some View {
        Group {
            if let page {
                pageView(page)
                    .safeAreaInset(edge: .top, spacing: 0) { pageHeader(page) }
                    .transition(.moving(.push(from: .trailing)))
            } else {
                search
                    .transition(.moving(.push(from: .leading)))
            }
        }
        .animation(Motion.moving(Motion.screen), value: page)
        .onAppear { isSearching = true }
    }

    private var search: some View {
        ScrollViewReader { proxy in
            List {
                if query.isEmpty {
                    if !recent.isEmpty {
                        Section("Recent") { rows(recent.map(Result.command), from: 0) }
                    }
                    if blocks.count > 1 {
                        Section("Terminals") { rows(blocks.map(Result.block), from: recent.count) }
                    }
                    Section("Commands") { rows(commands.map(Result.command), from: recent.count + terminalRows.count) }
                } else {
                    rows(results, from: 0)
                }
            }
            .onChange(of: selection) { _, row in
                withAnimation(Motion.moving(Motion.state)) { proxy.scrollTo(row) }
            }
        }
        .overlay {
            if !query.isEmpty, results.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .top, spacing: 0) { header }
    }

    @ViewBuilder private func pageView(_ page: PaletteCommand.Page) -> some View {
        switch page {
        case .themes: ThemePalettePage()
        case .forwardPort:
            ForwardPortPage(suggested: listening) { port, host in
                guard let command = portCommand?(port, host) else { return }
                chose(command)
                close()
            }
        }
    }

    /// Back to the results, the page's title, and Close.
    private func pageHeader(_ page: PaletteCommand.Page) -> some View {
        HStack(spacing: 8) {
            Button("Back", systemImage: "chevron.left") { self.page = nil }
                .labelStyle(.iconOnly)
                .font(.body.weight(.semibold))
                .frame(width: 40, height: 40)
                .glassEffect(.regular.interactive(), in: .circle)
                .buttonStyle(.plain)
            Text(page.title)
                .font(.headline)
                .frame(maxWidth: .infinity)
            Button("Close", systemImage: "xmark", action: close)
                .labelStyle(.iconOnly)
                .font(.body.weight(.semibold))
                .frame(width: 40, height: 40)
                .glassEffect(.regular.interactive(), in: .circle)
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
        }
        .padding(10)
    }

    /// The search capsule and Close, as at the top of the card.
    private var header: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search commands and terminals", text: $query)
                    .focused($isSearching)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .onSubmit { if shown.indices.contains(selection) { choose(shown[selection]) } }
                    .onKeyPress(.upArrow) { moveSelection(-1) }
                    .onKeyPress(.downArrow) { moveSelection(1) }
                    .onChange(of: query) { selection = 0 }
            }
            .padding(.horizontal, 12)
            .frame(height: 40)
            .glassEffect(.regular, in: .capsule)
            Button("Close", systemImage: "xmark", action: close)
                .labelStyle(.iconOnly)
                .font(.body.weight(.semibold))
                .frame(width: 40, height: 40)
                .glassEffect(.regular.interactive(), in: .circle)
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
        }
        .padding(10)
    }

    // MARK: Rows

    /// Rows for `items`, the one at display position `selection` lit.
    private func rows(_ items: [Result], from start: Int) -> some View {
        ForEach(Array(items.enumerated()), id: \.offset) { offset, item in
            Group {
                switch item {
                case let .block(block): row(block)
                case let .command(command): row(command)
                }
            }
            .id(start + offset)
            .listRowBackground(Color.accentColor.opacity(start + offset == selection ? 0.25 : 0))
        }
    }

    /// Every row in display order.
    private var shown: [Result] {
        query.isEmpty ? recent.map(Result.command) + terminalRows + commands.map(Result.command) : results
    }

    private var terminalRows: [Result] {
        blocks.count > 1 ? blocks.map(Result.block) : []
    }

    private func moveSelection(_ step: Int) -> SwiftUI.KeyPress.Result {
        guard !shown.isEmpty else { return .ignored }
        selection = min(max(selection + step, 0), shown.count - 1)
        return .handled
    }

    private func row(_ block: BlockInfo) -> some View {
        Button {
            choose(.block(block))
        } label: {
            HStack(spacing: 12) {
                ProgramIcon(block: block, size: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(shownName(block))
                        .lineLimit(1)
                    if let context = context(block.id) {
                        Text(context)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                ActivityBadge(activity: block.activity)
                if block.id == current {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                        .accessibilityLabel("Current")
                }
            }
        }
        .foregroundStyle(.primary)
    }

    private func row(_ command: PaletteCommand) -> some View {
        Button {
            choose(.command(command))
        } label: {
            HStack {
                label(command)
                if command.page != nil {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .foregroundStyle(.primary)
    }

    private func label(_ command: PaletteCommand) -> some View {
        HStack {
            Label(command.title, systemImage: command.symbol)
            Spacer()
            if let shortcut = command.shortcut {
                Text(verbatim: shortcut)
                    .font(.callout.monospaced())
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Results

    private enum Result: Identifiable {
        case block(BlockInfo)
        case command(PaletteCommand)

        var id: String {
            switch self {
            case let .block(block): "block:\(block.id)"
            case let .command(command): command.id
            }
        }
    }

    private var results: [Result] {
        let blockResults: [(Int, Result)] = blocks.compactMap { block in
            FuzzyMatch.score(query, in: [block.displayName, block.process, block.pwd, block.activity.message, context(block.id) ?? ""])
                .map { ($0, .block(block)) }
        }
        let commandResults: [(Int, Result)] = commands.compactMap { command in
            FuzzyMatch.score(query, in: [command.title] + command.keywords).map { ($0, .command(command)) }
        }
        return (blockResults + commandResults).sorted { $0.0 > $1.0 }.map(\.1)
    }

    private var recent: [PaletteCommand] {
        recentIDs.split(separator: ",").compactMap { id in commands.first { $0.id == id } }
    }

    private func choose(_ result: Result) {
        switch result {
        case let .block(block):
            close()
            showBlock(block.id)
        case let .command(command):
            remember(command)
            if let page = command.page {
                self.page = page
            } else {
                chose(command)
                close()
            }
        }
    }

    private func remember(_ command: PaletteCommand) {
        var ids = recentIDs.split(separator: ",").map(String.init).filter { $0 != command.id }
        ids.insert(command.id, at: 0)
        recentIDs = ids.prefix(Self.recentCount).joined(separator: ",")
    }

    private func shownName(_ block: BlockInfo) -> String {
        let name = block.displayName(preferringGenerated: settings.prefersGeneratedTitles)
        return name.isEmpty ? String(localized: "Terminal") : name
    }
}
