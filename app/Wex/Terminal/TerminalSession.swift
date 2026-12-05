import Foundation
import Ghostty
import Observation
import WexClient
import WexProtocol

/// One open terminal: a ``BlockLink`` (attach, stream, reconnect) plus keyboard input.
@MainActor
@Observable
final class TerminalSession {
    private(set) var state: BlockLinkState = .connecting
    /// The key bar's modifier keys.
    var modifiers = StickyModifiers()
    /// The composer is open.
    var isComposing = false
    /// The composer's text, kept while it is closed.
    var draft = ""
    /// Drafts sent so far (drives feedback).
    private(set) var sentDrafts = 0
    /// Called when frames change the mirror, so the view can wake its display link.
    @ObservationIgnored var onActivity: (() -> Void)?
    /// Gives the terminal keyboard focus (set by the view).
    @ObservationIgnored var showKeyboard: (() -> Void)?
    /// The terminal has keyboard focus (set by the view).
    @ObservationIgnored var hasKeyboard: (() -> Bool)?
    /// Runs an action on the terminal view (set by the view).
    @ObservationIgnored var perform: ((TerminalAction) -> Void)?
    /// Another block was asked for (set by the screen).
    @ObservationIgnored var onSwitchBlock: ((BlockSwitch) -> Void)?

    @ObservationIgnored private let link: BlockLink
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private let keys = try? KeyEncoder()

    var mirror: BlockMirror { link.mirror }

    init(server: ServerSession, block: BlockID) {
        link = BlockLink(endpoint: server.endpoint) { [server] size in
            try await server.attach(block, size: size)
        }
        link.onStateChange = { [weak self] in self?.state = $0 }
        link.onChanges = { [weak self] _ in self?.onActivity?() }
    }

    /// The view's grid changed: attach on first layout (at that size), resize afterwards.
    func gridChanged(to size: TerminalSize) {
        guard size.cols > 0, size.rows > 0 else { return }
        if running == nil {
            running = Task { [link] in await link.run(size: size) }
        } else {
            link.resize(to: size)
        }
    }

    /// The app became active: reconnect now rather than after backoff.
    func resume() {
        link.reconnectNow()
    }

    func stop() {
        running?.cancel()
        running = nil
    }

    /// Text from the software keyboard.
    func type(_ text: String) {
        guard let character = text.first, text.count == 1 else {
            press(KeyPress(key: .unidentified, text: text))
            return
        }
        let key: KeyCode = switch character {
        case "\n", "\r": .enter
        case "\t": .tab
        case " ": .space
        case "a"..."z", "A"..."Z": .letter(character)
        case "0"..."9": .digit(UInt8(character.wholeNumberValue ?? 0))
        default: .unidentified
        }
        let modifiers: KeyModifiers = character.isUppercase ? .shift : []
        let produced = key == .enter ? "\r" : text
        press(KeyPress(key: key, modifiers: modifiers, text: produced, unshifted: text.lowercased().unicodeScalars.first))
    }

    /// A tap on a key bar modifier.
    func tap(_ modifier: KeyModifiers) {
        modifiers.tap(modifier, at: ProcessInfo.processInfo.systemUptime)
    }

    /// Encodes a key for the program's current modes (application cursor keys, Kitty
    /// keyboard flags) as mirrored from the server, applying the key bar's modifiers.
    func press(_ press: KeyPress) {
        var press = press
        if !modifiers.active.isEmpty {
            let sticky = modifiers.consume()
            press.modifiers.formUnion(sticky)
            if sticky.contains(.shift) { press.text = press.text.uppercased() }
        }
        if press.modifiers.contains(.control) {
            // Control consumes the text; the encoder derives the control code from the key.
            press.text = ""
        }
        send(keys?.encode(press, for: mirror.terminal) ?? Array(press.text.utf8))
    }

    /// Pastes text the way the program asked for (bracketed or not), with control bytes
    /// defused so a paste can't run commands by itself.
    func paste(_ text: String) {
        guard let terminal = mirror.terminal else { return }
        send(terminal.encodePaste(text))
    }

    /// Sends the composer's text as a paste followed by Return, and clears it.
    func sendDraft() {
        guard !draft.isEmpty else { return }
        paste(draft)
        press(KeyPress(key: .enter, text: "\r"))
        draft = ""
        sentDrafts += 1
    }

    /// Input the view already encoded (wheel reports, alternate-scroll keys). Leaves the
    /// viewport where it is.
    func send(input bytes: [UInt8]) {
        link.send(bytes)
    }

    private func send(_ bytes: [UInt8]) {
        // Typing returns to live output, as in Ghostty.
        if let terminal = mirror.terminal, !terminal.scrollbar.isAtBottom {
            terminal.scrollViewport(.bottom)
            onActivity?()
        }
        link.send(bytes)
    }
}
