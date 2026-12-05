import Foundation

/// The parts of a tsnet node's status JSON (Go `ipnstate.Status`) used by the app: backend
/// state, interactive login URL, own MagicDNS name. Matches `wex-tailnet`'s parser.
public struct TailnetStatus: Equatable, Sendable {
    public var backend: TailnetBackend
    /// Login URL while login is pending.
    public var authURL: URL?
    /// MagicDNS name without the trailing dot.
    public var dnsName: String?

    public init(json: Data) throws {
        let raw = try JSONDecoder().decode(Raw.self, from: json)
        backend = TailnetBackend(raw.backendState)
        authURL = raw.authURL.flatMap { $0.isEmpty ? nil : URL(string: $0) }
        let name = raw.node?.dnsName.map { String($0.trimmingCharacters(in: CharacterSet(charactersIn: "."))) }
        dnsName = name.flatMap { $0.isEmpty ? nil : $0 }
    }

    private struct Raw: Decodable {
        var backendState: String
        var authURL: String?
        var node: Peer?

        enum CodingKeys: String, CodingKey {
            case backendState = "BackendState"
            case authURL = "AuthURL"
            case node = "Self"
        }
    }

    private struct Peer: Decodable {
        var dnsName: String?

        enum CodingKeys: String, CodingKey {
            case dnsName = "DNSName"
        }
    }
}
