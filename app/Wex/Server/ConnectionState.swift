enum ConnectionState: Equatable {
    case connecting
    case connected(hostname: String)
    case failed(String)
}
