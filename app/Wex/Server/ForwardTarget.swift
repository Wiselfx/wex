/// Where a forward leads: a port on the server's loopback, or on a machine the server
/// reaches (`host`).
struct ForwardTarget: Hashable, Comparable {
    var host: String?
    var port: UInt16

    /// `port`, or `host:port`.
    var name: String {
        let number = String(port)
        guard let host else { return number }
        return host.contains(":") && !host.hasPrefix("[") ? "[\(host)]:\(number)" : "\(host):\(number)"
    }

    static func < (a: Self, b: Self) -> Bool {
        (a.host ?? "", a.port) < (b.host ?? "", b.port)
    }
}
