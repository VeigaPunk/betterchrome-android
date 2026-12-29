@testable import ShieldCore
import XCTest

/// The Android app's core tests, on the Swift side of the same rules.
final class CoreTests: XCTestCase {
    func testAddress() {
        let cases: [(String, String?)] = [
            ("example.com", "https://example.com"), ("  Example.COM/Path?Q=1 ", "https://example.com/Path?Q=1"), ("example.com:8443/x", "https://example.com:8443/x"),
            ("http://example.com", "http://example.com"), ("HTTPS://a.b/c", "HTTPS://a.b/c"), ("localhost:3000", "http://localhost:3000"),
            ("192.168.1.1", "http://192.168.1.1"), ("8.8.8.8", "https://8.8.8.8"), ("router:8080", "http://router:8080"), ("[::1]:80/", "http://[::1]:80/"),
            ("münchen.de", "https://xn--mnchen-3ya.de"), ("Bücher.example/ü", "https://xn--bcher-kva.example/ü"), ("例え.テスト", "https://xn--r8jz45g.xn--zckzah"), ("what is dns", nil), ("3.14", nil), ("v1.2", nil), ("hello", nil), ("me@example.com", nil),
            ("javascript:alert(1)", nil), ("data:text/html,x", nil), ("file:///etc/hosts", nil), ("node.js/", "https://node.js/"), ("a..b", nil), ("foo:bar", nil), ("", nil),
        ]
        for (typed, url) in cases { XCTAssertEqual(Urls.fromInput(typed), url, typed) }
        let duck = Engine.by("d")
        XCTAssertEqual(Engine.resolve("what is dns?", duck), "https://duckduckgo.com/?q=what+is+dns%3F")
        XCTAssertEqual(Engine.resolve("!g cats & dogs", duck), "https://www.google.com/search?q=cats+%26+dogs")
        XCTAssertEqual(Engine.resolve("!nope x", duck), "https://duckduckgo.com/?q=%21nope+x")
        XCTAssertEqual(Engine.resolve("javascript:alert(1)", duck), "https://duckduckgo.com/?q=javascript%3Aalert%281%29")
    }

    func testHosts() {
        XCTAssertEqual(Urls.host("https://user:pw@Example.com:81/p?x=http://evil.test"), "example.com")
        XCTAssertEqual(Urls.host("https://good.test@evil.test/"), "evil.test")
        XCTAssertEqual(Urls.host("https://evil.test\\@good.test/"), "evil.test")
        XCTAssertEqual(Urls.host("http://[::1]:80/"), "[::1]")
        XCTAssertEqual(Urls.host("about:blank"), "")
        XCTAssertEqual(Urls.display("https://www.example.com/"), "example.com")
        for h in ["localhost", "nas.local", "10.0.0.2", "172.16.0.1", "192.168.0.9", "127.0.0.1", "router", "[::1]"] { XCTAssertTrue(Urls.isLocal(h), h) }
        for h in ["example.com", "172.32.0.1", "8.8.8.8", "local.example.com"] { XCTAssertFalse(Urls.isLocal(h), h) }
    }

    func testUpgrades() {
        XCTAssertEqual(Urls.upgrade("http://example.com/a?b#c"), "https://example.com/a?b#c")
        XCTAssertEqual(Urls.upgrade("http://example.com:80"), "https://example.com")
        for u in ["http://example.com:8080/", "http://192.168.1.1/", "https://example.com/"] { XCTAssertNil(Urls.upgrade(u), u) }
    }

    func testCleaning() {
        XCTAssertEqual(Urls.clean("https://a.test/p?utm_source=n&id=7&fbclid=abc&x=%20#frag"), "https://a.test/p?id=7&x=%20#frag")
        XCTAssertEqual(Urls.clean("https://a.test/p?gclid=1"), "https://a.test/p")
        XCTAssertEqual(Urls.clean("https://a.test/p?a=1&UTM_Medium=x"), "https://a.test/p?a=1")
        for u in ["https://a.test/p#f?utm_source=1", "https://a.test/p?q=utm_source&&b", "https://a.test/?"] { XCTAssertEqual(Urls.clean(u), u) }
    }

    func testSites() {
        for (h, s) in ["a.b.example.com": "example.com", "news.bbc.co.uk": "bbc.co.uk", "g1.globo.com.br": "globo.com.br", "co.uk": "co.uk", "1.2.3.4": "1.2.3.4", "t.co": "t.co"] {
            XCTAssertEqual(Urls.site(h), s)
        }
    }

    func testList() throws {
        let list = HostList("# Date: 18 December 2026 (UTC)\n127.0.0.1 localhost\n0.0.0.0 0.0.0.0\n0.0.0.0 ads.example.com # an ad\r\n0.0.0.0 a.ads.example.com\nTracker.test\nnodots\n::1 ip6-localhost\n")
        XCTAssertEqual(list.hosts, ["ads.example.com", "tracker.test"])
        XCTAssertEqual(list.count, 3)
        XCTAssertEqual(list.version, "18 December 2026 (UTC)")
        XCTAssertEqual(HostList(list.text), list)

        let rules = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(list.rules.utf8)) as? [[String: Any]])
        let filters = rules.compactMap { ($0["trigger"] as? [String: Any])?["url-filter"] as? String }
        func refuses(_ url: String) -> Bool { filters.contains { url.range(of: $0, options: .regularExpression) != nil } }
        for u in ["https://ads.example.com/x.js", "http://b.ads.example.com:81/", "wss://tracker.test/", "https://x.y.tracker.test/a?b"] { XCTAssertTrue(refuses(u), u) }
        for u in ["https://example.com/ads.example.com/", "https://myads.example.com/", "https://adsxexample.com/", "https://tracker.test.evil.org/", "https://a.org/?u=https://tracker.test/"] { XCTAssertFalse(refuses(u), u) }
    }
}
