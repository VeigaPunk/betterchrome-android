import Foundation

/// Address-bar and URL rules, the same as the Android app's `core/Urls.java`.
public enum Urls {
    /// Query parameters that only identify a click, a campaign or a person.
    private static let tracking: Set<Substring> = [
        "gclid", "gclsrc", "dclid", "gbraid", "wbraid", "fbclid", "msclkid", "yclid", "ysclid", "twclid", "ttclid", "li_fat_id", "igshid", "igsh",
        "mc_eid", "mc_cid", "_hsenc", "_hsmi", "__hssc", "__hstc", "__hsfp", "hsctatracking", "mkt_tok", "vero_id", "vero_conv", "oly_anon_id",
        "oly_enc_id", "_openstat", "wickedid", "rb_clickid", "s_cid", "ml_subscriber", "ml_subscriber_hash", "srsltid", "epik", "_gl", "guccounter",
        "guce_referrer", "guce_referrer_sig", "unicorn_click_id", "irclickid",
    ]

    /// Second-level labels that act as a public suffix under a two-letter country code.
    private static let secondLevel: Set<Substring> = ["co", "com", "org", "net", "gov", "gob", "edu", "ac", "or", "ne", "go", "gouv", "nom", "mil"]

    /// Lower-case host of an absolute URL, or "" when there is none.
    public static func host(_ url: String?) -> String {
        guard let url, let start = url.range(of: "://") else { return "" }
        var rest = url[start.upperBound...]
        rest = rest.prefix { !"/?#\\".contains($0) }
        if let at = rest.lastIndex(of: "@") { rest = rest[rest.index(after: at)...] }
        if rest.first == "[" {
            guard let close = rest.firstIndex(of: "]") else { return "" }
            return rest[...close].lowercased()
        }
        return rest.prefix { $0 != ":" }.lowercased()
    }

    /// What the address bar shows for a page: the host, without the noise in front of it.
    public static func display(_ url: String?) -> String {
        let h = host(url)
        return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
    }

    /// The registrable domain by rule of thumb: two labels, or three under suffixes such as co.uk and com.br.
    public static func site(_ host: String) -> String {
        if host.isEmpty || host.hasPrefix("[") || isIPv4(host) { return host }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        if labels.count <= 2 { return host }
        let country = labels.last!.count == 2 && secondLevel.contains(labels[labels.count - 2])
        return labels.suffix(country ? 3 : 2).joined(separator: ".")
    }

    static func isIPv4(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts.allSatisfy { p in (1...3).contains(p.count) && p.utf8.allSatisfy { (48...57).contains($0) } && Int(p)! <= 255 }
    }

    /// Hosts that cannot have a public certificate, so HTTPS-first leaves them alone.
    public static func isLocal(_ host: String) -> Bool {
        if host == "localhost" || [".localhost", ".local", ".lan", ".home.arpa", ".internal"].contains(where: host.hasSuffix) { return true }
        if host.hasPrefix("[") { return host == "[::1]" || ["[fe80:", "[fc", "[fd"].contains(where: host.hasPrefix) }
        guard isIPv4(host) else { return !host.contains(".") }
        let p = host.split(separator: ".").map { Int($0)! }
        return p[0] == 10 || p[0] == 127 || p[0] == 192 && p[1] == 168 || p[0] == 172 && (16...31).contains(p[1]) || p[0] == 169 && p[1] == 254
    }

    public static func isWeb(_ url: String?) -> Bool {
        guard let u = url?.lowercased() else { return false }
        return (u.hasPrefix("https://") || u.hasPrefix("http://")) && !host(u).isEmpty
    }

    public static func isHttp(_ url: String?) -> Bool { url?.lowercased().hasPrefix("http://") == true }

    /// The same address over HTTPS, or nil when it should stay as it is.
    public static func upgrade(_ url: String) -> String? {
        guard isHttp(url), !isLocal(host(url)) else { return nil }
        let rest = url.dropFirst(7)
        var authority = rest.prefix { !"/?#".contains($0) }
        let tail = rest[authority.endIndex...]
        if let colon = authority.lastIndex(of: ":"), authority.lastIndex(of: "]").map({ $0 < colon }) ?? true {
            // A non-default port speaks one protocol; only :80 has a known HTTPS twin.
            guard authority[colon...] == ":80" else { return nil }
            authority = authority[..<colon]
        }
        return "https://" + String(authority) + String(tail)
    }

    /// Removes tracking parameters and leaves every other byte of the URL untouched.
    public static func clean(_ url: String) -> String {
        let end = url.firstIndex(of: "#") ?? url.endIndex
        guard let question = url[..<end].firstIndex(of: "?") else { return url }
        let all = url[url.index(after: question)..<end].split(separator: "&", omittingEmptySubsequences: false)
        let kept = all.filter { p in
            let name = p.prefix { $0 != "=" }.lowercased()
            return !(name.hasPrefix("utm_") || tracking.contains(Substring(name)))
        }
        if kept.count == all.count { return url }
        let query = kept.joined(separator: "&")
        return String(url[..<question]) + (query.isEmpty ? "" : "?" + query) + String(url[end...])
    }

    /// Turns what was typed into an address, or nil when it reads as a search.
    public static func fromInput(_ typed: String) -> String? {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines), low = text.lowercased()
        if text.isEmpty || text.contains(where: \.isWhitespace) { return nil }
        if isWeb(text) { return text }
        if text.contains("://") || low.hasPrefix("javascript:") || low.hasPrefix("data:") { return nil }
        let authority = text.prefix { !"/?#".contains($0) }
        if authority.contains("@") { return nil }
        var name = authority, port = false
        if let colon = authority.lastIndex(of: ":"), authority.lastIndex(of: "]").map({ $0 < colon }) ?? true {
            name = authority[..<colon]
            let digits = authority[authority.index(after: colon)...]
            guard (1...5).contains(digits.count), digits.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
            port = true
        }
        let lower = name.lowercased()
        if lower.isEmpty { return nil }
        if lower.hasPrefix("["), lower.hasSuffix("]") { return "http://" + text }
        if isIPv4(lower) || lower == "localhost" { return (isLocal(lower) ? "http://" : "https://") + text }
        if !lower.contains(".") { return port ? "http://" + text : nil }
        guard let ascii = ascii(lower) else { return nil }
        // "3.14" and "v1.2" are searches; a real top-level domain is two or more letters.
        let top = ascii[ascii.index(after: ascii.lastIndex(of: ".")!)...]
        guard top.count >= 2, top.hasPrefix("xn--") || top.utf8.allSatisfy({ (97...122).contains($0) }) else { return nil }
        return (isLocal(ascii) ? "http://" : "https://") + ascii + String(text[name.endIndex...])
    }

    /// The host as the network spells it, or nil when it can't be one.
    static func ascii(_ host: String) -> String? {
        let h = host.precomposedStringWithCompatibilityMapping.split(separator: ".", omittingEmptySubsequences: false)
            .map { l in l.utf8.allSatisfy { $0 < 128 } ? String(l) : "xn--" + punycode(l) }.joined(separator: ".")
        let labels = h.split(separator: ".", omittingEmptySubsequences: false)
        let fine = labels.allSatisfy { l in
            (1...63).contains(l.count) && l.first != "-" && l.last != "-" && l.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
        }
        return fine ? h : nil
    }
}

extension Urls {
    /// RFC 3492, for one label.
    static func punycode(_ label: Substring) -> String {
        let all = label.unicodeScalars.map { Int($0.value) }
        var out = all.filter { $0 < 128 }.map { Character(Unicode.Scalar(UInt8($0))) }
        let basic = out.count
        if basic > 0 { out.append("-") }
        var n = 128, delta = 0, bias = 72, done = basic
        while done < all.count {
            let next = all.filter { $0 >= n }.min()!
            delta += (next - n) * (done + 1)
            n = next
            for c in all {
                if c < n { delta += 1 }
                if c != n { continue }
                var q = delta, k = 36
                while true {
                    let t = max(1, min(26, k - bias))
                    if q < t { break }
                    out.append(digit(t + (q - t) % (36 - t)))
                    q = (q - t) / (36 - t)
                    k += 36
                }
                out.append(digit(q))
                delta = done == basic ? delta / 700 : delta / 2
                delta += delta / (done + 1)
                var steps = 0
                while delta > 455 { delta /= 35; steps += 36 }
                bias = steps + 36 * delta / (delta + 38)
                delta = 0
                done += 1
            }
            delta += 1
            n += 1
        }
        return String(out)
    }

    private static func digit(_ d: Int) -> Character { Character(Unicode.Scalar(UInt8(d < 26 ? d + 97 : d + 22))) }
}

/// Search engines, each reachable from any search with one tap or a "!key" prefix.
public struct Engine: Identifiable, Equatable, Sendable {
    public let key: String, name: String, template: String
    public var id: String { key }

    public static let all = [
        Engine(key: "d", name: "DuckDuckGo", template: "https://duckduckgo.com/?q=%s"),
        Engine(key: "b", name: "Brave", template: "https://search.brave.com/search?q=%s"),
        Engine(key: "g", name: "Google", template: "https://www.google.com/search?q=%s"),
        Engine(key: "s", name: "Startpage", template: "https://www.startpage.com/sp/search?query=%s"),
        Engine(key: "e", name: "Ecosia", template: "https://www.ecosia.org/search?q=%s"),
        Engine(key: "bi", name: "Bing", template: "https://www.bing.com/search?q=%s"),
        Engine(key: "k", name: "Kagi", template: "https://kagi.com/search?q=%s"),
        Engine(key: "w", name: "Wikipedia", template: "https://en.wikipedia.org/w/index.php?search=%s"),
    ]

    public static func by(_ key: String) -> Engine { all.first { $0.key == key } ?? all[0] }

    public func search(_ words: String) -> String {
        let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.* ")
        let q = words.trimmingCharacters(in: .whitespacesAndNewlines).addingPercentEncoding(withAllowedCharacters: plain) ?? ""
        return template.replacingOccurrences(of: "%s", with: q.replacingOccurrences(of: " ", with: "+"))
    }

    /// An address, "!g query", or a search with the default engine.
    public static func resolve(_ typed: String, _ fallback: Engine) -> String {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("!"), let space = text.firstIndex(of: " "), let e = all.first(where: { $0.key == text[..<space].dropFirst() }) {
            return e.search(String(text[space...]))
        }
        return Urls.fromInput(text) ?? fallback.search(text)
    }
}
