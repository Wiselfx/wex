import WexProtocol

extension BlockInfo {
    /// The working directory with the home directory shortened to `~`; the command line while
    /// the program reports none.
    var shortDirectory: String {
        for prefix in ["/home/", "/Users/"] where pwd.hasPrefix(prefix) {
            let rest = pwd.dropFirst(prefix.count)
            if let slash = rest.firstIndex(of: "/") { return "~" + rest[slash...] }
            return "~"
        }
        return pwd.isEmpty ? command.joined(separator: " ") : pwd
    }
}
