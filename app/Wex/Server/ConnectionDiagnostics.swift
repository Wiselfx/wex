import Foundation

/// What a server connection has measured, for Connection Info: round trips of WebSocket
/// pings, how long the link has held, how often it was lost and why, and the network path.
struct ConnectionDiagnostics: Equatable {
    /// Latest round trips, oldest first; at most ``sampleLimit``.
    private(set) var roundTrips: [Duration] = []
    var connectedSince: Date?
    /// Links lost after they were connected.
    var losses = 0
    var lastFailure: (reason: String, at: Date)?
    /// Wi-Fi, cellular, wired, other, or none.
    var path = String(localized: "Unknown")
    var serverVersion: String?
    var apiRevision: UInt32?

    static let sampleLimit = 30

    mutating func record(_ roundTrip: Duration) {
        roundTrips.append(roundTrip)
        if roundTrips.count > Self.sampleLimit { roundTrips.removeFirst(roundTrips.count - Self.sampleLimit) }
    }

    var latest: Duration? { roundTrips.last }

    /// The middle round trip of the samples.
    var median: Duration? {
        guard !roundTrips.isEmpty else { return nil }
        return roundTrips.sorted()[roundTrips.count / 2]
    }

    var worst: Duration? { roundTrips.max() }

    static func == (a: Self, b: Self) -> Bool {
        a.roundTrips == b.roundTrips && a.connectedSince == b.connectedSince && a.losses == b.losses
            && a.lastFailure?.reason == b.lastFailure?.reason && a.lastFailure?.at == b.lastFailure?.at
            && a.path == b.path && a.serverVersion == b.serverVersion && a.apiRevision == b.apiRevision
    }
}
