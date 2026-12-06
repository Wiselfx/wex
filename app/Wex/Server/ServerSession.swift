import Foundation
import Network
import UIKit
import Observation
import WexClient
import WexProtocol

/// One server's control connection, its list of blocks and its sessions.
@MainActor
@Observable
final class ServerSession {
    /// Set at connect time; tailnet hosts get a session routed through the in-app node.
    private(set) var endpoint: ServerEndpoint
    private(set) var state: ConnectionState = .connecting
    /// When a reconnect found the server restarted (its instance changed); cleared by the user.
    var restartedAt: Date?
    /// When the connection was last lost; nil while connected.
    private(set) var downSince: Date?
    /// When the connection last came back after being lost, and how long it was down.
    private(set) var recoveredAt: Date?
    private(set) var lastOutage: TimeInterval = 0
    /// Round trips, losses and the network path, for Connection Info.
    private(set) var diagnostics = ConnectionDiagnostics()
    @ObservationIgnored private var instance: String?
    private(set) var blocks: [BlockInfo] = [] {
        didSet { ActivityNotifier.shared.updateBadge(blocks, host: host.id) }
    }
    /// Sessions in the server's order, each with its windows and layouts. Empty for a
    /// server without sessions.
    private(set) var sessions: [SessionView] = []
    /// The server answers `session.*`.
    private(set) var supportsSessions = false
    /// The block whose terminal is on screen; it gets no notifications, and its reports
    /// are seen.
    var shownBlock: BlockID? {
        didSet { if let shownBlock { markSeen(shownBlock) } }
    }
    /// The latest `block.focus`: the block to show.
    private(set) var focusRequest: FocusRequest?
    /// The latest command a terminal's palette handed to the block list.
    private(set) var listRequest: ListRequest?
    /// Server ports served on this device's loopback: server port to local port.
    var forwardedPorts: [UInt16: UInt16] {
        Dictionary(uniqueKeysWithValues: forwards.compactMap { $0.key.host == nil ? ($0.key.port, $0.value) : nil })
    }
    /// Every forward and the local port serving it.
    private(set) var forwards: [ForwardTarget: UInt16] = [:]
    @ObservationIgnored private var forwarders: [ForwardTarget: PortForwarder] = [:]
    @ObservationIgnored private lazy var drafts: [String: String] =
        UserDefaults.standard.dictionary(forKey: draftsKey) as? [String: String] ?? [:]
    /// Blocks left with the keyboard up, for Keep Keyboard Open.
    var keyboardBlocks: Set<BlockID> = []
    /// Terminals of recently shown blocks, kept attached.
    @ObservationIgnored let terminals = TerminalCache()
    private var control: ControlClient?
    /// The device has a network path (false: the reconnect reason says so).
    private(set) var isOnline = true
    @ObservationIgnored private var wakeUp: AsyncStream<Void>.Continuation?
    let host: SavedHost
    /// Files opened from terminals, in Caches (the system may clear it).
    private let downloads = DownloadCache(
        directory: URL.cachesDirectory.appending(path: "downloads", directoryHint: .isDirectory)
    )

    init(host: SavedHost) {
        self.host = host
        endpoint = ServerEndpoint(baseURL: host.url)
    }

    /// Connects, lists blocks and follows server events until cancelled. A lost or failed
    /// connection is retried with backoff (0.25 s doubling to 5 s, less up to a fifth at
    /// random); ``reconnectNow()``, a
    /// return to the app and a returning network path skip the wait. A link that held for a
    /// while and drops is first retried at once, without reporting a failure, so a brief
    /// drop shows nothing. Lists stay shown while reconnecting and are replaced on reconnect.
    func run(tailnet: Tailnet) async {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            let kind = Self.describe(path)
            Task { @MainActor in
                self?.diagnostics.path = kind
                self?.networkChanged(online: online)
            }
        }
        monitor.start(queue: .global(qos: .utility))
        defer { monitor.cancel() }
        var failures = 0
        while !Task.isCancelled {
            let started = ContinuousClock.now
            let (reached, reason, permanent) = await connect(tailnet: tailnet)
            guard !Task.isCancelled else { break }
            if permanent {
                failures = 0
                state = .halted(reason: reason)
                await pause(.seconds(24 * 60 * 60))
                continue
            }
            if reached, ContinuousClock.now - started > Self.heldLink {
                failures = 0
                state = .connecting
                continue
            }
            failures = reached ? 1 : failures + 1
            state = .reconnecting(attempt: failures, reason: isOnline ? reason : String(localized: "No network connection"))
            if downSince == nil { downSince = .now }
            await pause(.milliseconds(min(250 << min(failures - 1, 5), 5_000)) * Double.random(in: 0.8...1.0))
        }
        stopForwarding()
    }

    /// Pings the control socket every ``keepaliveInterval``; two missed answers in a row
    /// close it, so a socket that died without a close (a network change, a sleeping
    /// router) is noticed in seconds and the quiet retry takes over.
    private func keepAlive(_ control: ControlClient) async {
        var misses = 0
        while !Task.isCancelled {
            try? await Task.sleep(for: Self.keepaliveInterval)
            guard !Task.isCancelled else { return }
            if await measure(control, within: .seconds(5)) {
                misses = 0
            } else {
                misses += 1
                if misses >= 2 {
                    await control.close()
                    return
                }
            }
        }
    }

    private static let keepaliveInterval = Duration.seconds(15)

    /// Pings and records the round trip; false when no answer came within `limit`.
    private func measure(_ control: ControlClient, within limit: Duration) async -> Bool {
        let started = ContinuousClock.now
        guard await control.ping(within: limit) else { return false }
        diagnostics.record(ContinuousClock.now - started)
        return true
    }

    /// One round trip now, for Connection Info while it is shown.
    func measureRoundTrip() async {
        guard case .connected = state, let control else { return }
        _ = await measure(control, within: .seconds(3))
    }

    nonisolated private static func describe(_ path: NWPath) -> String {
        guard path.status == .satisfied else { return String(localized: "No network") }
        if path.usesInterfaceType(.wifi) { return String(localized: "Wi-Fi") }
        if path.usesInterfaceType(.cellular) { return String(localized: "Cellular") }
        if path.usesInterfaceType(.wiredEthernet) { return String(localized: "Wired") }
        return String(localized: "Other")
    }

    /// Back in front: an immediate probe, so a socket that died while suspended is replaced
    /// before the user acts on it.
    func checkAlive() async {
        guard case .connected = state, let control else {
            reconnectNow()
            return
        }
        if !(await control.ping(within: .seconds(3))) {
            await control.close()
        }
    }

    /// How long a link must have held for its loss to be retried at once and quietly.
    private static let heldLink = Duration.seconds(5)

    /// Ends the wait before the next connection attempt.
    func reconnectNow() {
        wakeUp?.yield()
    }

    /// One connection: connects, lists, follows events until it ends. Returns whether it
    /// got connected, and why it ended.
    private func connect(tailnet: Tailnet) async -> (reached: Bool, reason: String, permanent: Bool) {
        if case .connected = state { state = .connecting }
        var reached = false
        var permanent = false
        var reason = String(localized: "Disconnected")
        do {
            if host.viaTailnet {
                endpoint = ServerEndpoint(baseURL: host.url, session: try await tailnet.connectedSession())
            }
            let control = try ControlClient(endpoint: endpoint)
            self.control = control
            let hello = try await control.connect(as: Software(name: "wex-ios", version: Self.appVersion))
            reached = true
            if !hello.instance.isEmpty {
                if let instance, instance != hello.instance { restartedAt = .now }
                instance = hello.instance
            }
            try await refresh()
            state = .connected(hostname: hello.hostname)
            if let downSince {
                lastOutage = Date.now.timeIntervalSince(downSince)
                recoveredAt = .now
                self.downSince = nil
            }
            diagnostics.connectedSince = .now
            diagnostics.serverVersion = hello.server.version
            diagnostics.apiRevision = hello.apiRevision
            let keepalive = Task { [weak self] in await self?.keepAlive(control) }
            defer { keepalive.cancel() }
            for await event in control.events {
                do {
                    try await apply(event)
                } catch let error as ClientError {
                    if case .server = error { continue }
                    throw error
                } catch {
                    // One unreadable event or failed fetch is not worth the connection.
                    continue
                }
            }
        } catch {
            reason = error.localizedDescription
            permanent = Self.isPermanent(error)
            diagnostics.lastFailure = (reason, .now)
            if host.viaTailnet, error is ClientError, !permanent {
                reason += "\n" + (await probe())
            }
        }
        await control?.close()
        control = nil
        if diagnostics.connectedSince != nil {
            diagnostics.losses += 1
            diagnostics.connectedSince = nil
        }
        return (reached, reason, permanent)
    }

    /// Failures that the same attempt would meet again: the user or an admin must act.
    private static func isPermanent(_ error: any Error) -> Bool {
        if let error = error as? TailnetError {
            switch error {
            case .loginRequired, .approvalRequired: return true
            case .failed, .timedOut: return false
            }
        }
        if case let .server(failure)? = error as? ClientError {
            return failure.code == .unsupportedRevision
        }
        return false
    }

    private func networkChanged(online: Bool) {
        guard online != isOnline else { return }
        isOnline = online
        if case .halted = state { return }
        guard online else { return }
        // Every server hears the network return at once; a short random wait spreads them.
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(Int.random(in: 0...300)))
            self?.reconnectNow()
        }
    }

    private func pause(_ delay: Duration) async {
        let (wake, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        wakeUp = continuation
        defer { wakeUp = nil }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { try? await Task.sleep(for: delay) }
            group.addTask {
                for await _ in wake { return }
            }
            await group.next()
            group.cancelAll()
            continuation.finish()
        }
    }

    /// Serves server port `port` on this device's loopback (the same number when free) and
    /// returns its local address.
    /// With `host`, the port is on that machine as the server reaches it.
    func forward(_ port: UInt16, host: String? = nil) async throws -> URL {
        let target = ForwardTarget(host: host.flatMap { $0.isEmpty ? nil : $0 }, port: port)
        let local: UInt16
        if let existing = forwards[target] {
            local = existing
        } else {
            let forwarder = PortForwarder(endpoint: endpoint, remotePort: port, remoteHost: target.host)
            local = try await forwarder.start()
            forwarders[target] = forwarder
            forwards[target] = local
        }
        guard let url = URL(string: "http://127.0.0.1:\(local)/") else { throw ClientError.badEndpoint }
        return url
    }

    /// Listens again for forwards whose listener the system ended while the app was
    /// suspended; a forward that can't listen again is dropped.
    func resumeForwarding() async {
        for (target, forwarder) in forwarders {
            do {
                forwards[target] = try await forwarder.resume()
            } catch {
                stopForwarding(target)
            }
        }
    }

    /// Each block's unsent composer text, kept across relaunch.
    func draft(for block: BlockID) -> String {
        drafts[block.description] ?? ""
    }

    func setDraft(_ text: String, for block: BlockID) {
        guard drafts[block.description, default: ""] != text else { return }
        drafts[block.description] = text.isEmpty ? nil : text
        UserDefaults.standard.set(drafts, forKey: draftsKey)
    }

    private var draftsKey: String { "drafts.\(host.id.uuidString)" }

    /// Stops serving `target`, or every forward.
    func stopForwarding(_ target: ForwardTarget? = nil) {
        for target in target.map({ [$0] }) ?? Array(forwarders.keys) {
            forwarders.removeValue(forKey: target)?.stop()
            forwards[target] = nil
        }
    }

    func createBlock(cwd: String? = nil, cols: UInt16 = 80, rows: UInt16 = 24) async throws -> BlockInfo {
        let info = try await create({ key in
            .blockCreate(BlockCreate(command: host.startupWords, cwd: cwd, cols: cols, rows: rows, idempotencyKey: key))
        }, returning: BlockInfo.self)
        upsert(info)
        return info
    }

    /// Types `text` into a block, as its keyboard would.
    func type(_ text: String, into block: BlockID) async throws {
        let control = try requireControl()
        _ = try await control.call(.blockWrite(BlockWrite(block: block, data: text)), returning: EmptyResult.self)
    }

    /// How long the server holds a closed block for ``undoClose()``: the Undo Length setting.
    static var undoHold: Duration {
        .seconds(TerminalSettings.storedUndoCloseSeconds)
    }

    /// Until when the last close can be undone.
    private(set) var undoCloseUntil: ContinuousClock.Instant?

    var canUndoClose: Bool { undoCloseUntil.map { $0 > .now } ?? false }

    /// The notice to show: a block just closed, or an undo that found nothing. Cleared when its
    /// time is up, when it is dismissed, or when the close is undone.
    var lastClosed: UndoNotice?

    /// Closes the block. With an undo length above zero the server holds it for ``undoHold`` so
    /// ``undoClose()`` can reopen it, and a notice offers that; with zero it is gone for good.
    func closeBlock(_ id: BlockID) async throws {
        let control = try requireControl()
        let name = blocks.first { $0.id == id }?.displayName ?? ""
        let hold = Self.undoHold
        let seconds = UInt32(hold.components.seconds)
        _ = try await control.call(
            .blockClose(BlockClose(block: id, undoableForSecs: seconds > 0 ? seconds : nil)),
            returning: EmptyResult.self
        )
        blocks.removeAll { $0.id == id }
        guard seconds > 0 else { return }
        undoCloseUntil = .now + hold
        lastClosed = UndoNotice(kind: .terminal, name: name.isEmpty ? String(localized: "Terminal") : name)
    }

    /// Reopens the block closed most recently, if the server still holds it.
    func undoClose() async throws -> BlockInfo {
        let control = try requireControl()
        do {
            let info = try await control.call(.blockUndoClose, returning: BlockInfo.self)
            upsert(info)
            lastClosed = nil
            return info
        } catch let ClientError.server(error) where error.code == .notFound {
            undoCloseUntil = nil
            lastClosed = nil
            throw ClientError.server(error)
        }
    }

    func renameBlock(_ id: BlockID, to name: String) async throws {
        let control = try requireControl()
        _ = try await control.call(.blockRename(BlockRename(block: id, name: name)), returning: EmptyResult.self)
    }

    /// Uploads `file` for paths typed into block `id`; returns the file's path on the server.
    func upload(
        _ file: URL, name: String, size: UInt64, for id: BlockID,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> String {
        let control = try requireControl()
        let reservation = try await control.call(
            .blockUpload(BlockUpload(block: id, name: name, size: size)), returning: UploadResult.self
        )
        try await Uploader(endpoint: endpoint).upload(file, to: reservation, progress: progress)
        return reservation.path
    }

    /// Downloads the file `path` names in block `id`, or reuses the cached copy while the
    /// server reports it unchanged. Returns the local file.
    func download(_ path: String, for id: BlockID, progress: (@Sendable (Double) -> Void)? = nil) async throws -> URL {
        let control = try requireControl()
        let key = "\(endpoint.baseURL.absoluteString)|\(id)|\(path)"
        let cached = downloads.entry(for: key)
        let result = try await control.call(
            .blockDownload(BlockDownload(block: id, path: path, ifNoneMatch: cached?.version)),
            returning: DownloadResult.self
        )
        if result.notModified, let cached { return cached.file }
        let file = try downloads.prepare(result.name, for: key)
        do {
            try await Downloader(endpoint: endpoint).download(result, to: file, progress: progress)
            try downloads.commit(version: result.version, for: key)
        } catch {
            downloads.remove(key)
            throw error
        }
        return file
    }

    func attach(_ id: BlockID, size: TerminalSize) async throws -> AttachResult {
        let control = try requireControl()
        return try await control.call(.blockAttach(BlockAttach(block: id, size: size)), returning: AttachResult.self)
    }

    private func refresh() async throws {
        let control = try requireControl()
        let listed = try await control.call(.blockList, returning: BlockListResult.self).blocks
        // What changed while disconnected notifies as live changes would (each report once).
        let before = Dictionary(blocks.map { ($0.id, $0.activity) }, uniquingKeysWith: { a, _ in a })
        for block in listed where before[block.id] != block.activity {
            ActivityNotifier.shared.activityChanged(from: before[block.id], to: block, host: host, shown: isShown(block.id))
        }
        blocks = listed
        do {
            let list = try await control.call(.sessionList, returning: SessionListResult.self)
            var views: [SessionView] = []
            for summary in list.sessions {
                views.append(try await control.call(.sessionView(SessionRef(session: summary.id)), returning: SessionView.self))
            }
            sessions = views
            supportsSessions = true
        } catch let ClientError.server(error) where error.code == .badRequest {
            // A server from before sessions.
            sessions = []
            supportsSessions = false
        }
    }

    // MARK: Sessions

    /// The session and window showing `block`; nil for a detached block.
    func place(of block: BlockID) -> (session: SessionView, window: WindowView)? {
        for session in sessions {
            if let window = session.window(of: block) {
                return (session, window)
            }
        }
        return nil
    }

    /// Blocks in no window, in list order.
    var detachedBlocks: [BlockInfo] {
        let placed = Set(sessions.flatMap { $0.windows.flatMap(\.layout.blocks) })
        return blocks.filter { !placed.contains($0.id) }
    }

    /// Fetches a session's view; drops the session when it is gone.
    func reloadSession(_ id: SessionID) async throws {
        let control = try requireControl()
        do {
            store(try await control.call(.sessionView(SessionRef(session: id)), returning: SessionView.self))
        } catch let ClientError.server(error) where error.code == .notFound {
            sessions.removeAll { $0.id == id }
        }
    }

    /// Keeps the view with the highest revision.
    func store(_ view: SessionView) {
        if let index = sessions.firstIndex(where: { $0.id == view.id }) {
            if view.revision >= sessions[index].revision {
                sessions[index] = view
            }
        } else {
            sessions.append(view)
        }
    }

    /// Fetches a block's info into ``blocks``.
    func fetchBlock(_ id: BlockID) async throws -> BlockInfo {
        let control = try requireControl()
        let info = try await control.call(.blockGet(BlockRef(block: id)), returning: BlockInfo.self)
        upsert(info)
        return info
    }

    private func apply(_ event: ServerEvent) async throws {
        switch event {
        case let .blockCreated(id), let .blockUpdated(id), let .blockExited(id, _):
            let control = try requireControl()
            let info: BlockInfo
            do {
                info = try await control.call(.blockGet(BlockRef(block: id)), returning: BlockInfo.self)
            } catch let ClientError.server(error) where error.code == .notFound {
                // Closed (or held for undo) since the event: not listed.
                blocks.removeAll { $0.id == id }
                return
            }
            let old = blocks.first { $0.id == id }
            upsert(info)
            ActivityNotifier.shared.activityChanged(from: old?.activity, to: info, host: host, shown: isShown(id))
            if isShown(id) { markSeen(id) }
        case let .blockClosed(id):
            blocks.removeAll { $0.id == id }
        case let .blockNotification(id, title, body):
            guard let block = blocks.first(where: { $0.id == id }) else { return }
            ActivityNotifier.shared.programNotification(block: block, host: host, title: title, body: body, shown: isShown(id))
        case let .blockFocus(id):
            guard blocks.contains(where: { $0.id == id }) else { return }
            focusRequest = FocusRequest(block: id)
        case let .sessionCreated(id):
            try await reloadSession(id)
        case let .sessionViewChanged(id, revision):
            if let held = sessions.first(where: { $0.id == id }), held.revision >= revision { return }
            try await reloadSession(id)
        case let .sessionDestroyed(id):
            sessions.removeAll { $0.id == id }
        case let .blockBell(id):
            // A bell in a terminal on screen rings there; elsewhere it marks the terminal.
            if !isShown(id) { markUnread(id) }
        case .unknown:
            break
        }
    }

    /// The block's current report is seen; the badge follows.
    func markSeen(_ id: BlockID) {
        guard let block = blocks.first(where: { $0.id == id }) else { return }
        ActivityLedger.shared.markSeen(block)
        ActivityNotifier.shared.updateBadge(blocks, host: host.id)
    }

    /// The block needs attention until it is shown again.
    func markUnread(_ id: BlockID) {
        guard let block = blocks.first(where: { $0.id == id }) else { return }
        ActivityLedger.shared.markUnread(block)
        ActivityNotifier.shared.updateBadge(blocks, host: host.id)
    }

    /// Mutes or unmutes the block's notifications and attention.
    func setMuted(_ id: BlockID, _ value: Bool) {
        guard let block = blocks.first(where: { $0.id == id }) else { return }
        ActivityLedger.shared.setMuted(block, value)
        ActivityNotifier.shared.updateBadge(blocks, host: host.id)
    }

    /// Every block's report is seen.
    func markAllSeen() {
        ActivityLedger.shared.markAllSeen(blocks)
        ActivityNotifier.shared.updateBadge(blocks, host: host.id)
    }

    /// Shows `block`: the open terminal screen switches to it, else the block list opens it.
    func requestFocus(_ block: BlockID) {
        focusRequest = FocusRequest(block: block)
    }

    /// Hands `command` to the block list: the open terminal screen closes and the list runs it.
    func requestList(_ command: ListCommand) {
        listRequest = ListRequest(command: command)
    }

    /// On screen: the app is in front and showing this block.
    private func isShown(_ id: BlockID) -> Bool {
        shownBlock == id && UIApplication.shared.applicationState == .active
    }

    func upsert(_ info: BlockInfo) {
        if let index = blocks.firstIndex(where: { $0.id == info.id }) {
            blocks[index] = info
        } else {
            blocks.append(info)
        }
    }

    func requireControl() throws -> ControlClient {
        guard let control else { throw ClientError.disconnected("not connected") }
        return control
    }

    /// Plain HTTP through the same session: a status code means the tailnet path works and
    /// only the WebSocket failed; an error means the path itself fails.
    private func probe() async -> String {
        var request = URLRequest(url: endpoint.baseURL.appending(path: "api/control"))
        request.timeoutInterval = 8
        do {
            let (_, response) = try await endpoint.session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            return String(localized: "HTTP probe via tailnet: status \(status)")
        } catch {
            return String(localized: "HTTP probe via tailnet: \(String(describing: error))")
        }
    }

    private static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }
}
