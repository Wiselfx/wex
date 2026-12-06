import Foundation
import UIKit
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
    /// The composer is open. Its text field takes the keyboard on purpose.
    var isComposing = false {
        didSet { if isComposing { wantsKeyboard = false } }
    }
    /// The composer's text, kept while it is closed and while other panes are shown (the
    /// server session keeps each block's draft).
    var draft = "" {
        didSet { server.setDraft(draft, for: block) }
    }
    /// Drafts sent so far (drives feedback).
    private(set) var sentDrafts = 0
    /// The composer's attachments; uploads start when attached, paths go with the draft.
    private(set) var attachments: [Attachment] = []
    /// Files being uploaded for direct insertion into the terminal.
    private(set) var inserting: [Attachment] = []
    /// The last upload failure, for an alert.
    var uploadError: String?
    /// A picker to show for inserting files into the terminal.
    var insertSource: AttachmentSource?
    /// The name of a file being downloaded for Quick Look.
    private(set) var downloading: String?
    /// Fraction of the file received, once known.
    private(set) var downloadProgress: Double?
    /// A downloaded file to show in Quick Look.
    var preview: URL?
    /// A clipboard paste waiting for confirmation: it has line breaks and the program
    /// cannot tell pasted text from typed text, so each line could run as a command.
    var unsafePaste: String?
    /// The last download failure, for an alert.
    var downloadError: String?
    /// A server port's page to show in the app.
    var forwardedPage: ForwardedPage?
    @ObservationIgnored private var download: Task<Void, Never>?
    /// Views to wake when frames change the mirror: every window showing this terminal.
    /// Each returns false once its view is gone, and is then dropped.
    @ObservationIgnored private var activityObservers: [ObjectIdentifier: () -> Bool] = [:]

    /// Calls `wake` whenever frames change the mirror, until it returns false.
    func observeActivity(_ owner: AnyObject, wake: @escaping () -> Bool) {
        activityObservers[ObjectIdentifier(owner)] = wake
    }

    private func onActivity() {
        activityObservers = activityObservers.filter { $0.value() }
    }
    /// The terminal shows history well above live output.
    var isScrolledBack = false
    /// The background a program paints along the screen's edges, or the terminal's own.
    var edgeBackground: RGB?
    /// Returns the terminal to live output.
    @ObservationIgnored var scrollToLive: (() -> Void)?
    /// Gives the terminal keyboard focus (set by the view).
    @ObservationIgnored var showKeyboard: (() -> Void)?
    /// The terminal has keyboard focus (set by the view).
    @ObservationIgnored var hasKeyboard: (() -> Bool)?
    /// Runs an action on the terminal view (set by the view).
    @ObservationIgnored var perform: ((TerminalAction) -> Void)?
    /// Input reached the terminal from outside the keyboard (key bar, composer, paste of
    /// uploaded paths): autocorrect's typed words are stale (set by the view).
    @ObservationIgnored var forgetTyped: (() -> Void)?
    /// The keyboard was shown and not hidden on purpose since; Keep Keyboard Open restores it.
    var wantsKeyboard = false
    /// Forward a port and show it (set by the page).
    /// A port to forward and show: on the server's loopback, or on a host it reaches.
    @ObservationIgnored var onOpenPort: ((UInt16, String?) -> Void)?
    /// ⌘⇧T: reopen the terminal closed last (set by the screen).
    @ObservationIgnored var onReopenClosed: (() -> Void)?
    /// A command for the server list was asked for (set by the screen).
    @ObservationIgnored var onListCommand: ((ListCommand) -> Void)?
    /// The command palette was asked for (set by the screen).
    @ObservationIgnored var onShowPalette: (() -> Void)?
    /// Opens the server's Connection Info.
    @ObservationIgnored var onShowConnectionInfo: (() -> Void)?
    /// Another block was asked for (set by the screen).
    @ObservationIgnored var onSwitchBlock: ((BlockSwitch) -> Void)?
    /// A window or pane key (set by the screen).
    @ObservationIgnored var onLayoutCommand: ((LayoutCommand) -> Void)?
    /// A touch began on the terminal (set by the page; a canvas pane takes focus).
    @ObservationIgnored var onTouched: (() -> Void)?

    @ObservationIgnored private let link: BlockLink
    @ObservationIgnored private let server: ServerSession
    @ObservationIgnored private let block: BlockID
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private var pendingResize: Task<Void, Never>?
    @ObservationIgnored private var uploads: [Attachment.ID: Task<Void, Never>] = [:]
    @ObservationIgnored private let keys = try? KeyEncoder()

    var mirror: BlockMirror { link.mirror }

    init(server: ServerSession, block: BlockID) {
        self.server = server
        self.block = block
        draft = server.draft(for: block)
        link = BlockLink(endpoint: { [server] in server.endpoint }) { [server] size in
            try await server.attach(block, size: size)
        }
        link.onStateChange = { [weak self] in self?.state = $0 }
        link.onChanges = { [weak self] _ in self?.onActivity() }
    }

    /// Downloads the file a link names (relative paths: the block's working directory) and
    /// shows it in Quick Look. A newer request replaces a running one.
    /// Forwards the server's `port` to this device and shows `url` through it in the app:
    /// the forward lives in this app, so another app (Safari) would lose it once this one
    /// is suspended.
    func openServerLink(port: UInt16, url: URL) {
        Task { [server] in
            do {
                let base = try await server.forward(port)
                forwardedPage = ForwardedPage(target: ForwardTarget(port: port), url: LinkTarget.rebased(url, onto: base))
            } catch {
                downloadError = error.localizedDescription
            }
        }
    }

    func openFile(_ path: String) {
        download?.cancel()
        downloading = (path as NSString).lastPathComponent
        downloadProgress = nil
        download = Task { [server, block] in
            defer { if !Task.isCancelled { downloading = nil } }
            do {
                let file = try await server.download(path, for: block) { fraction in
                    Task { @MainActor [weak self] in
                        guard let self, self.downloading != nil else { return }
                        self.downloadProgress = fraction
                    }
                }
                guard !Task.isCancelled else { return }
                preview = file
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                downloadError = error.localizedDescription
            }
        }
    }

    /// Stops the running download; nothing is shown.
    func cancelDownload() {
        download?.cancel()
        download = nil
        downloading = nil
        downloadProgress = nil
    }

    /// The view's grid changed. The first size attaches at once; later sizes reach the
    /// server once they have held for ``resizeSettle``, so a keyboard animation, a rotation
    /// or a divider drag resizes the program once, not on every frame.
    func gridChanged(to size: TerminalSize) {
        guard size.cols > 0, size.rows > 0 else { return }
        if running == nil {
            running = Task { [link] in await link.run(size: size) }
            return
        }
        pendingResize?.cancel()
        pendingResize = Task { [link] in
            try? await Task.sleep(for: Self.resizeSettle)
            guard !Task.isCancelled else { return }
            link.resize(to: size)
        }
    }

    private static let resizeSettle = Duration.milliseconds(120)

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
        press(Self.keyPress(for: character))
    }

    /// A key bar key the user made: its special key or each character of its text with its
    /// modifiers, then Return if it runs a command.
    func send(_ key: CustomKey) {
        if let special = key.special {
            var keyPress = special.press
            keyPress.modifiers.formUnion(key.modifiers)
            press(keyPress)
        } else {
            for character in key.text {
                var keyPress = Self.keyPress(for: character)
                keyPress.modifiers.formUnion(key.modifiers)
                if key.shift { keyPress.text = keyPress.text.uppercased() }
                press(keyPress)
            }
        }
        if key.runsCommand { press(CustomKey.Special.enter.press) }
    }

    private static func keyPress(for character: Character) -> KeyPress {
        let key: KeyCode = switch character {
        case "\n", "\r": .enter
        case "\t": .tab
        case " ": .space
        case "a"..."z", "A"..."Z": .letter(character)
        case "0"..."9": .digit(UInt8(character.wholeNumberValue ?? 0))
        default: .unidentified
        }
        let modifiers: KeyModifiers = character.isUppercase ? .shift : []
        let text = String(character)
        let produced = key == .enter ? "\r" : text
        return KeyPress(key: key, modifiers: modifiers, text: produced, unshifted: text.lowercased().unicodeScalars.first)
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

    /// Pastes clipboard text, or holds it in ``unsafePaste`` for confirmation when it has
    /// line breaks and bracketed paste is off.
    /// Longest paste, in UTF-8 bytes: the most input held while the link is down. Longer
    /// text belongs in a file (Insert File).
    static let pasteLimit = 1 << 20

    /// Why a paste was refused, for the alert.
    var pasteError: String?

    /// Pastes clipboard text, holding it for confirmation when it could act by itself:
    /// several lines into a program that reads them as typing, or control characters
    /// (which the paste encoding turns into spaces, so the text differs from what was copied).
    func pasteClipboard(_ text: String) {
        let size = text.utf8.count
        guard size <= Self.pasteLimit else {
            let shown = ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
            let limit = ByteCountFormatter.string(fromByteCount: Int64(Self.pasteLimit), countStyle: .file)
            pasteError = String(localized: "\(shown) is more than the \(limit) a paste may be. Insert it as a file instead.")
            return
        }
        let bracketed = mirror.terminal?.decMode(2004) ?? false
        if !bracketed && text.contains(where: \.isNewline) || Self.hasControlCharacters(text) {
            unsafePaste = text
        } else {
            paste(text)
        }
    }

    /// Control characters other than tab and line breaks.
    static func hasControlCharacters(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            scalar.properties.generalCategory == .control && !["\t", "\n", "\r"].contains(scalar)
        }
    }

    /// Sends the paste ``pasteClipboard(_:)`` held.
    func confirmUnsafePaste() {
        guard let text = unsafePaste else { return }
        unsafePaste = nil
        paste(text)
    }

    /// Pastes text the way the program asked for (bracketed or not), with control bytes
    /// defused so a paste can't run commands by itself.
    func paste(_ text: String) {
        guard let terminal = mirror.terminal else { return }
        forgetTyped?()
        send(terminal.encodePaste(text))
    }

    /// The draft can be sent: text or attachments, every upload finished.
    /// Text or attachments to send.
    var hasDraft: Bool {
        !draft.isEmpty || !attachments.isEmpty
    }

    var canSendDraft: Bool {
        hasDraft && attachments.allSatisfy(\.isFinished)
    }

    /// Send was pressed while attachments were still uploading: the draft goes once they
    /// have all arrived. An upload failing, or ``cancelSending()``, calls it off.
    private(set) var sendsWhenUploaded = false

    /// Sends the composer's text, followed by the paths of its uploaded attachments, as a
    /// paste and Return; clears both. With uploads still running, sends when they finish.
    func sendDraft() {
        guard hasDraft else { return }
        guard canSendDraft else {
            sendsWhenUploaded = true
            return
        }
        sendsWhenUploaded = false
        let paths = ShellQuote.words(attachments.compactMap(\.path))
        let text = [draft, paths].filter { !$0.isEmpty }.joined(separator: draft.hasSuffix(" ") ? "" : " ")
        guard !text.isEmpty else { return }
        paste(text.hasSuffix(" ") ? String(text.dropLast()) : text)
        press(KeyPress(key: .enter, text: "\r"))
        draft = ""
        for attachment in attachments { attachment.discard() }
        attachments = []
        sentDrafts += 1
    }

    // MARK: Uploads

    /// Adds attachments to the composer and starts their uploads.
    func attach(_ new: [Attachment]) {
        guard attachments.count + new.count <= AttachmentImporter.maxCount else {
            uploadError = AttachmentImporter.Failure.tooMany.errorDescription
            new.forEach { $0.discard() }
            return
        }
        attachments += new
        for attachment in new {
            uploads[attachment.id] = Task { await upload(attachment.id, in: .composer) }
        }
    }

    /// Uploads a pasted image and types its path.
    func insertImage(_ image: UIImage) {
        do throws(AttachmentImporter.Failure) {
            let attachment = try AttachmentImporter.image(image)
            Task { await insert([attachment]) }
        } catch {
            uploadError = error.errorDescription
        }
    }

    /// Removes an attachment and stops its upload.
    func removeAttachment(_ id: Attachment.ID) {
        uploads.removeValue(forKey: id)?.cancel()
        attachments.first { $0.id == id }?.discard()
        attachments.removeAll { $0.id == id }
        if attachments.isEmpty, draft.isEmpty { sendsWhenUploaded = false }
        sendIfUploaded()
    }

    /// Calls off a send waiting for uploads; the draft stays.
    func cancelSending() {
        sendsWhenUploaded = false
    }

    /// A send waiting for uploads goes once they have all arrived; a failure calls it off.
    private func sendIfUploaded() {
        guard sendsWhenUploaded, attachments.allSatisfy(\.isFinished) else { return }
        guard attachments.allSatisfy({ $0.path != nil }) else {
            sendsWhenUploaded = false
            return
        }
        sendDraft()
    }

    /// Uploads files and types their paths into the terminal, in order, once all arrived.
    func insert(_ new: [Attachment]) async {
        guard !new.isEmpty else { return }
        inserting += new
        await withTaskGroup { group in
            for attachment in new {
                group.addTask { await self.upload(attachment.id, in: .insertion) }
            }
        }
        let done = inserting.filter { item in new.contains { $0.id == item.id } }
        inserting.removeAll { item in new.contains { $0.id == item.id } }
        let paths = done.compactMap(\.path)
        done.forEach { $0.discard() }
        // All or nothing, like a drop of files: a partial set of paths would mislead.
        guard paths.count == new.count else {
            if new.count > 1 {
                uploadError = String(localized: "Nothing was inserted: \(new.count - paths.count) of \(new.count) files failed to upload.")
            }
            return
        }
        paste(ShellQuote.words(paths))
    }

    private enum UploadList {
        case composer
        case insertion
    }

    private func upload(_ id: Attachment.ID, in list: UploadList) async {
        guard let attachment = (list == .composer ? attachments : inserting).first(where: { $0.id == id }) else { return }
        setState(.uploading(0), of: id, in: list)
        do {
            let path = try await server.upload(attachment.file, name: attachment.name, size: attachment.size, for: block) { fraction in
                Task { @MainActor [weak self] in self?.setState(.uploading(fraction), of: id, in: list, onlyWhileUploading: true) }
            }
            if list == .composer { uploads[id] = nil }
            setState(.uploaded(path), of: id, in: list)
        } catch where Task.isCancelled {
            // Removed by the user; nothing to report.
        } catch {
            setState(.failed(error.localizedDescription), of: id, in: list)
            uploadError = String(localized: "\(attachment.name): \(error.localizedDescription)")
        }
    }

    private func setState(_ state: Attachment.State, of id: Attachment.ID, in list: UploadList, onlyWhileUploading: Bool = false) {
        func update(_ items: inout [Attachment]) {
            guard let index = items.firstIndex(where: { $0.id == id }) else { return }
            // Late progress reports must not undo the result.
            if onlyWhileUploading, items[index].isFinished { return }
            items[index].state = state
        }
        switch list {
        case .composer:
            update(&attachments)
            sendIfUploaded()
        case .insertion: update(&inserting)
        }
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
            onActivity()
        }
        link.send(bytes)
    }
}
