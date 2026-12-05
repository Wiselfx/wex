import Foundation
import Ghostty
import Observation
import WexClient
import WexProtocol

/// One attached block: its data connection and the local mirror of its terminal.
///
/// Attaches once the view knows its grid size (so the server snapshots at that width), then
/// applies frames as they arrive. Any stream error asks the server for a fresh snapshot;
/// the current screen stays up until the new one is ready.
@MainActor
@Observable
final class TerminalSession {
    let mirror = BlockMirror()
    private(set) var status: TerminalStatus = .attaching
    /// The key bar's Control key: applies to the next typed character.
    var isControlLatched = false
    /// Called after frames change the mirror, so the view can wake its display link.
    @ObservationIgnored var onActivity: (() -> Void)?

    @ObservationIgnored private let server: ServerSession
    @ObservationIgnored private let block: BlockID
    @ObservationIgnored private var data: DataConnection?
    @ObservationIgnored private var pump: Task<Void, Never>?
    @ObservationIgnored private var size: TerminalSize?
    @ObservationIgnored private var awaitingResync = false
    @ObservationIgnored private let keys = try? KeyEncoder()

    init(server: ServerSession, block: BlockID) {
        self.server = server
        self.block = block
    }

    /// The view's grid changed: attach on first layout, resize afterwards.
    func gridChanged(to newSize: TerminalSize) {
        guard newSize != size, newSize.cols > 0, newSize.rows > 0 else { return }
        size = newSize
        if pump == nil {
            pump = Task { await run(at: newSize) }
        } else if let data {
            Task {
                try? await data.send(.resize(
                    cols: newSize.cols, rows: newSize.rows,
                    cellWidthPx: newSize.cellWidthPx, cellHeightPx: newSize.cellHeightPx
                ))
            }
        }
    }

    /// Sends text from the software keyboard.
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

    /// Encodes a key press for the program's current modes (application cursor keys, Kitty
    /// keyboard flags) as mirrored from the server, applying a latched Control key.
    func press(_ press: KeyPress) {
        var press = press
        if isControlLatched {
            isControlLatched = false
            press.modifiers.insert(.control)
        }
        if press.modifiers.contains(.control) {
            // Control consumes the text; the encoder derives the control code from the key.
            press.text = ""
        }
        send(keys?.encode(press, for: mirror.terminal) ?? Array(press.text.utf8))
    }

    func send(_ bytes: [UInt8]) {
        guard !bytes.isEmpty, let data else { return }
        // Typing returns to live output, as in Ghostty.
        if let terminal = mirror.terminal, !terminal.scrollbar.isAtBottom {
            terminal.scrollViewport(.bottom)
            onActivity?()
        }
        Task { try? await data.send(.input(bytes)) }
    }

    func stop() {
        pump?.cancel()
        pump = nil
        if let data {
            Task { await data.close() }
        }
        data = nil
    }

    private func run(at size: TerminalSize) async {
        do {
            let attach = try await server.attach(block, size: size)
            let data = try DataConnection(endpoint: server.endpoint, attach: attach)
            self.data = data
            await data.start()
            for try await frame in data.frames {
                await apply(frame, via: data)
            }
            if case .exited = status {} else { status = .failed(String(localized: "Disconnected")) }
        } catch is CancellationError {
            return
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    private func apply(_ frame: ServerFrame, via data: DataConnection) async {
        if case .snapshotBegin = frame { awaitingResync = false }
        do {
            let changes = try mirror.apply(frame)
            if changes.contains(.resyncNeeded) { await resync(via: data) }
        } catch {
            // Frames until the new snapshot begins are expected to fail too; ask once.
            await resync(via: data)
        }
        onActivity?()
        if let code = mirror.exitCode {
            status = .exited(code)
        } else if mirror.terminal != nil {
            status = .live
        }
    }

    private func resync(via data: DataConnection) async {
        guard !awaitingResync else { return }
        awaitingResync = true
        try? await data.send(.resync)
    }
}
