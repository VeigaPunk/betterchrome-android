import Foundation

/// The hosts that are never asked, and the rules that tell WebKit so.
///
/// Android looks each request up in a table of hashes. WebKit wants every name spelled out before a page loads, so
/// this keeps names, and only those that no other name on the list covers already.
public struct HostList: Equatable, Sendable {
    /// The date line of the list this was made from.
    public let version: String
    /// How many hosts the list named.
    public let count: Int
    public let hosts: [String]

    /// Reads a hosts file ("0.0.0.0 host" or bare host lines), or what `text` wrote. Anything else is skipped.
    public init(_ file: String) {
        var version = "unknown", said: Int?, all: Set<Substring> = []
        for line in file.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("# Date: ") { version = line.dropFirst(8).trimmingCharacters(in: .whitespaces) }
            if line.hasPrefix("# Hosts: ") { said = Int(line.dropFirst(9)) }
            let words = line.prefix { $0 != "#" }.split { $0 == " " || $0 == "\t" }
            guard let host = words.last, words.count == 1 || words.count == 2 && words[0] == "0.0.0.0", HostList.isListable(host) else { continue }
            all.insert(host.utf8.contains { (65...90).contains($0) } ? Substring(host.lowercased()) : host)
        }
        self.version = version
        count = said ?? all.count
        hosts = all.filter { host in
            var rest = host
            while let dot = rest.firstIndex(of: ".") {
                rest = rest[rest.index(after: dot)...]
                if rest.contains("."), all.contains(rest) { return false }
            }
            return true
        }.map(String.init).sorted()
    }

    /// Everything needed to make this again.
    public var text: String { "# Date: \(version)\n# Hosts: \(count)\n" + hosts.joined(separator: "\n") + "\n" }

    private static func isListable(_ host: Substring) -> Bool {
        let b = host.utf8
        guard b.count <= 253, b.first != 46, b.last != 46, b.contains(46) else { return false }
        var letter = false
        for c in b {
            if (97...122).contains(c) || (65...90).contains(c) { letter = true } else if !((48...57).contains(c) || c == 46 || c == 45 || c == 95) { return false }
        }
        return letter
    }

    /// WebKit's own form: refuse the host and everything under it, unless the page is of the same site.
    public var rules: String {
        "[" + hosts.map { h in
            #"{"trigger":{"url-filter":"^[a-z]+://([^:/]+\\.)?"# + h.replacingOccurrences(of: ".", with: #"\\."#) + #"[:/]","load-type":["third-party"]},"action":{"type":"block"}}"#
        }.joined(separator: ",") + "]"
    }
}
