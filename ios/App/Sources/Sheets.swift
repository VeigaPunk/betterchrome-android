import ShieldCore
import SwiftUI
import WebKit

/// Everything that opens over the page.
struct Sheets: View {
    let place: Browser.Place
    @EnvironmentObject private var browser: Browser
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        switch place {
        case .menu: MenuSheet(tab: browser.active)
        case .tabs: TabsSheet()
        case .shield: ShieldSheet(tab: browser.active)
        case .bookmarks: PagesSheet(bookmarks: true)
        case .history: PagesSheet(bookmarks: false)
        case .settings: SettingsSheet()
        case .licenses: Panel("Licenses", scrolls: false) { LongText(text: Disk.bundled("licenses.txt")) }
        case .reader(let json): Panel(browser.active.name, scrolls: false) { ReaderView(json: json, tab: browser.active, dark: scheme == .dark) }
        case .color(let c): Panel("Color", scrolls: false) { InspectorView(call: "show('color', \(InspectorView.bytes(c)), \(scheme == .dark))") }
        case .font(let json): Panel("Font", scrolls: false) { InspectorView(call: "show('font', \(json), \(scheme == .dark))") }
        }
    }
}

private struct Section: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(Look.mono(12, .footnote)).foregroundStyle(Look.muted).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
    }
}

private struct Line: View {
    let title: String, more: String
    init(_ title: String, _ more: String = "") { self.title = title; self.more = more }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(Look.mono(14)).foregroundStyle(Look.text)
            if !more.isEmpty { Text(more).font(Look.mono(12, .footnote)).foregroundStyle(Look.muted) }
        }
        .multilineTextAlignment(.leading).frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).padding(.horizontal, 20).padding(.vertical, 4).contentShape(Rectangle())
    }
}

private struct Choice: View {
    let title: String, more: String
    @Binding var on: Bool
    init(_ title: String, _ more: String = "", _ on: Binding<Bool>) { self.title = title; self.more = more; _on = on }

    var body: some View { Toggle(isOn: $on) { Line(title, more) }.padding(.trailing, 20) }
}

private struct MenuSheet: View {
    @ObservedObject var tab: Tab
    @EnvironmentObject private var browser: Browser
    @EnvironmentObject private var library: Library

    var body: some View {
        let live = !tab.isHome && tab.page != nil && tab.notice == nil
        Panel(tab.isHome ? "Menu" : Urls.display(tab.url)) {
            if !tab.isHome {
                let starred = library.isStarred(tab.url)
                HStack(spacing: 0) {
                    quick("chevron.backward", "Back", tab.canGoBack || tab.opener != nil) { browser.back() }
                    quick("chevron.forward", "Forward", live && tab.canGoForward) { tab.page?.goForward() }
                    quick(starred ? "star.fill" : "star", starred ? "Remove bookmark" : "Bookmark", true, starred ? Look.rose : Look.muted) {
                        library.star(tab.url, tab.name, !starred)
                        browser.say(starred ? "Bookmark removed" : "Bookmarked")
                    }
                    quick("square.and.arrow.up", "Share", true) { Ask.share([URL(string: Urls.clean(tab.url)) ?? tab.url as Any]) }
                    quick("magnifyingglass", "Find in page", live) { tab.page?.findInteraction?.presentFindNavigator(showingReplace: false) }
                    quick("printer", "Print or save as PDF", live) { browser.print() }
                }
                .padding(.horizontal, 8)
            }
            RowButton("New tab", symbol: "plus") { browser.close { browser.newTab() } }
            RowButton("New burner tab", symbol: "flame") { browser.close { browser.newTab(burner: true) } }
            if live {
                RowButton("Reader", symbol: "doc.plaintext") { browser.close { browser.read() } }
                RowButton(tab.desktop ? "Phone site" : "Desktop site", symbol: "desktopcomputer") { browser.close { tab.setDesktop(!tab.desktop) } }
                RowButton("Pick a color", symbol: "eyedropper") { browser.close { browser.pickColor() } }
                RowButton("Inspect a font", symbol: "textformat") { browser.close { browser.pick = .font } }
            }
            RowButton("Bookmarks", symbol: "star") { browser.show(.bookmarks) }
            RowButton("History", symbol: "clock") { browser.show(.history) }
            RowButton("Settings", symbol: "gearshape") { browser.show(.settings) }
        }
    }

    private func quick(_ symbol: String, _ says: String, _ on: Bool, _ color: Color = Look.muted, _ then: @escaping () -> Void) -> some View {
        IconButton(symbol: symbol, says: says, on: on, color: color) { browser.close(then: then) }.frame(maxWidth: .infinity)
    }
}

private struct TabsSheet: View {
    @EnvironmentObject private var browser: Browser

    var body: some View {
        Panel("Tabs", scrolls: false) {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) { ForEach(browser.tabs) { t in Card(tab: t, front: t === browser.active) } }.padding(12)
            }
            HStack(spacing: 10) {
                Button("New tab") { browser.close { browser.newTab() } }.buttonStyle(Wide(filled: true))
                Button("New burner") { browser.close { browser.newTab(burner: true) } }.buttonStyle(Wide())
            }
            .padding(12)
        }
    }

    private struct Card: View {
        @ObservedObject var tab: Tab
        let front: Bool
        @EnvironmentObject private var browser: Browser

        var body: some View {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    if tab.isBurner { Image(systemName: "flame").font(.system(size: 13)).foregroundStyle(Look.rose).padding(.leading, 10).accessibilityHidden(true) }
                    Text(tab.name).font(Look.mono(12, .footnote)).foregroundStyle(Look.text).lineLimit(1).padding(.leading, 8).accessibilityHidden(true)
                    Spacer(minLength: 0)
                    IconButton(symbol: "xmark", says: "Close \(tab.name)") { browser.close(tab) }
                }
                Button { browser.close { browser.activate(tab) } } label: {
                    Group {
                        if let p = tab.preview, !tab.isHome {
                            Image(uiImage: p).resizable().aspectRatio(contentMode: .fill).frame(height: 130, alignment: .top)
                        } else { Text(tab.isHome ? "" : Urls.display(tab.url)).font(Look.mono(12, .footnote)).foregroundStyle(Look.muted) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 130, maxHeight: 130).clipped().contentShape(Rectangle())
                }
                .buttonStyle(Pressed())
                .accessibilityLabel((front ? "Current tab, " : "") + (tab.isBurner ? "burner, " : "") + tab.name)
            }
            .background(Look.ground).clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(front || tab.isBurner ? Look.rose : Look.line))
        }
    }
}

private struct ShieldSheet: View {
    @ObservedObject var tab: Tab
    @EnvironmentObject private var browser: Browser
    @EnvironmentObject private var prefs: Prefs
    @EnvironmentObject private var shield: Shield
    @State private var updating = false

    var body: some View {
        Panel("Shield") {
            if !tab.isHome {
                let plain = Urls.isHttp(tab.url), hosts = tab.blocked.sorted { ($0.value, $1.key) > ($1.value, $0.key) }
                Section(Urls.display(tab.url))
                if prefs.shield {
                    Choice("Block trackers on this site", "Turn off if the page looks broken", Binding(get: { prefs.shielded(tab.site) }, set: { on in
                        prefs.shield(tab.site, on)
                        tab.reload()
                    }))
                }
                Line(plain ? "Not encrypted" : "Encrypted connection", plain ? "Others on your network can read and change this page" : "")
                if tab.isBurner { Line("Burner tab", "Its cookies and storage are erased when you close it") }
                Section(hosts.isEmpty ? "Nothing blocked on this page" : "\(tab.blockedCount) requests blocked, \(hosts.count) \(hosts.count == 1 ? "host" : "hosts")")
                ForEach(hosts.prefix(40), id: \.key) { h in
                    HStack { Text(h.key).foregroundStyle(Look.text).lineLimit(1); Spacer(); Text("\(h.value)").foregroundStyle(Look.muted) }.font(Look.mono(13)).padding(.horizontal, 20).padding(.vertical, 5)
                }
            }
            Section("All sites")
            Line("\((prefs.blockedTotal + tab.blockedCount).formatted()) requests blocked in total")
            HStack(spacing: 0) {
                Line("\(shield.count.formatted()) hosts listed", "Updated " + shield.version.replacingOccurrences(of: #" \d\d:.*"#, with: "", options: .regularExpression))
                Button(updating ? "Updating" : "Update", action: update).buttonStyle(Wide()).fixedSize().disabled(updating).padding(.trailing, 20)
            }
        }
    }

    private func update() {
        updating = true
        Task {
            do {
                try await shield.update()
                browser.close { browser.say("Block list updated: \(shield.count.formatted()) hosts") }
            } catch { browser.close { browser.say("List not updated: \(error.localizedDescription)") } }
        }
    }
}

private struct PagesSheet: View {
    let bookmarks: Bool
    @EnvironmentObject private var browser: Browser
    @EnvironmentObject private var library: Library

    var body: some View {
        let entries = bookmarks ? library.bookmarks : library.recent
        Panel(title: bookmarks ? "Bookmarks" : "History", scrolls: false, tools: { if !bookmarks, !entries.isEmpty { Button("Clear") { confirmClear(browser) }.font(Look.mono(14)).frame(minWidth: 60, minHeight: 48) } }) {
            if entries.isEmpty {
                Line(bookmarks ? "No bookmarks yet" : "No history yet", bookmarks ? "Tap the star in the menu to keep a page here" : "Pages you open appear here. Burner tabs never do").padding(.top, 8)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(entries) { e in
                            HStack(spacing: 0) {
                                Button { browser.close { browser.active.load(e.url) } } label: { Line(e.name, e.url).lineLimit(1) }.buttonStyle(Pressed())
                                IconButton(symbol: "xmark", says: "Remove \(e.name)") { if bookmarks { library.star(e.url, "", false) } else { library.forget(e.url) } }.padding(.trailing, 6)
                            }
                        }
                    }
                }
            }
        }
    }
}

@MainActor
private func confirmClear(_ browser: Browser) {
    Task {
        guard await Ask.question("Clear browsing data?", "Removes history, cookies, site storage and cache. You will be signed out of sites. Bookmarks and open tabs stay.", ["Cancel", "Clear"]).0 == 1 else { return }
        browser.close { Task { await browser.clearData() } }
    }
}

private struct SettingsSheet: View {
    @EnvironmentObject private var browser: Browser
    @EnvironmentObject private var prefs: Prefs

    var body: some View {
        Panel("Settings", scrolls: false) {
            ScrollView {
                VStack(spacing: 0) {
                    Section("Search")
                    menu("Search engine", $prefs.engineKey, Engine.all.map { ($0.key, $0.name) })
                    Section("Privacy")
                    Choice("Block trackers and ads", "", $prefs.shield).onChange(of: prefs.shield) { for t in browser.tabs { t.updateShield() } }
                    Choice("HTTPS first", "Asks before opening a page without encryption", $prefs.httpsFirst)
                    Choice("Clean links", "Removes click and campaign identifiers", $prefs.cleanLinks)
                    Choice("Tell sites not to sell my data", "Sends Global Privacy Control. Applies to tabs opened from now on", $prefs.gpc)
                    Choice("Fraud warnings", "Apple's check for dangerous sites, built into WebKit. Applies to tabs opened from now on", $prefs.safeBrowsing)
                    Choice("Keep history", "", $prefs.history)
                    Choice("Hide burner tabs", "Keeps them out of the app switcher", $prefs.hideBurners)
                    Button { confirmClear(browser) } label: { Line("Clear browsing data") }.buttonStyle(Pressed())
                    Section("Pages")
                    menu("Theme", $prefs.theme, [("system", "Follow the iPhone"), ("light", "Light"), ("dark", "Dark")]).onChange(of: prefs.theme) { prefs.applyTheme() }
                    Choice("Background playback", "Sound keeps playing when you leave the app or lock the iPhone", $prefs.backgroundPlay).onChange(of: prefs.backgroundPlay) { browser.listen() }
                    Choice("Address bar on top", "", $prefs.barOnTop)
                    Section("This app")
                    Line("betterchrome \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")", "Web engine: WebKit, from iOS \(UIDevice.current.systemVersion). iOS updates it")
                    Button { browser.show(.licenses) } label: { Line("Licenses") }.buttonStyle(Pressed())
                }
                .padding(.bottom, 16).frame(maxWidth: 640).frame(maxWidth: .infinity)
            }
        }
    }

    private func menu(_ title: String, _ value: Binding<String>, _ all: [(String, String)]) -> some View {
        HStack(spacing: 0) {
            Line(title).fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 0)
            Picker(title, selection: value) { ForEach(all, id: \.0) { Text($0.1).tag($0.0) } }.pickerStyle(.menu).labelsHidden().padding(.trailing, 8)
        }
    }
}

/// A book's worth of text, laid out as it is scrolled.
private struct LongText: UIViewRepresentable {
    let text: String

    func makeUIView(context: Context) -> UITextView {
        let v = UITextView()
        v.isEditable = false
        v.backgroundColor = .clear
        v.textColor = UIColor(Look.muted)
        v.font = UIFont(name: "JetBrainsMonoNLNFM-Regular", size: 11)
        v.textContainerInset = UIEdgeInsets(top: 8, left: 15, bottom: 24, right: 15)
        v.text = text
        return v
    }

    func updateUIView(_: UITextView, context: Context) {}
}

/// The article alone, on a page without scripts.
private struct ReaderView: UIViewRepresentable {
    let json: String, tab: Tab, dark: Bool

    private struct Article: Decodable {
        struct Block: Decodable { let t: String, s: String?, src: String?, alt: String?, r: [Run]? }
        struct Run: Decodable { let s: String, b: Int?, i: Int?, c: Int?, a: String? }
        let title: String, byline: String, blocks: [Block]
    }

    @MainActor
    final class Links: NSObject, WKNavigationDelegate {
        let browser: Browser
        init(_ browser: Browser) { self.browser = browser }

        func webView(_: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard action.navigationType == .linkActivated else { return .allow }
            if let to = action.request.url?.absoluteString, Urls.isWeb(to) { browser.close { self.browser.active.load(to) } }
            return .cancel
        }
    }

    func makeCoordinator() -> Links { Links(tab.browser) }

    func makeUIView(context: Context) -> WKWebView {
        // Pictures in the article come from the tab's own container, past the same shield.
        let c = tab.browser.configuration(tab.burner)
        c.defaultWebpagePreferences.allowsContentJavaScript = false
        if let list = tab.browser.shield.list, tab.browser.prefs.shielded(tab.site) { c.userContentController.add(list) }
        let w = WKWebView(frame: .zero, configuration: c)
        w.isOpaque = false
        w.backgroundColor = UIColor(Look.raised)
        w.navigationDelegate = context.coordinator
        w.pageZoom = CGFloat(tab.browser.prefs.textZoom) / 100
        w.accessibilityIdentifier = "reader"
        w.loadHTMLString(html, baseURL: URL(string: tab.url))
        return w
    }

    func updateUIView(_: WKWebView, context: Context) {}

    /// Builds the page from text only: everything the site supplied is escaped here, not trusted.
    private var html: String {
        guard let a = try? JSONDecoder().decode(Article.self, from: Data(json.utf8)) else { return "" }
        func css(_ c: Color) -> String { Look.css(c, dark) }
        var out = """
        <!doctype html><meta name=viewport content='width=device-width'><meta http-equiv=Content-Security-Policy content="default-src 'none'; img-src https: data:; style-src 'unsafe-inline'"><style>\
        body{font:19px/1.6 ui-serif,serif;margin:0 auto;padding:20px 22px 60px;max-width:34em;background:\(css(Look.raised));color:\(css(Look.text));overflow-wrap:anywhere;-webkit-text-size-adjust:none}\
        h1{font-size:1.55em;line-height:1.2;margin:0 0 .4em}h2,h3{font-size:1.15em;line-height:1.3;margin:1.8em 0 .5em}p,ul,ol,pre,blockquote,figure{margin:0 0 1.1em}a{color:\(css(Look.rose))}\
        img{max-width:100%;height:auto;display:block}pre{overflow-x:auto;font:14px/1.5 ui-monospace,monospace;overflow-wrap:normal}blockquote{padding-left:1em;font-style:italic}\
        small{color:\(css(Look.muted));font:14px/1.5 -apple-system,sans-serif;display:block;margin-bottom:2em}</style><h1>\(escape(a.title))</h1><small>\(escape(a.byline))</small>
        """
        for b in a.blocks {
            switch b.t {
            case "h2", "h3", "p", "blockquote", "li": out += "<\(b.t)>" + (b.r ?? []).map(inline).joined() + "</\(b.t)>"
            case "pre": out += "<pre>\(escape(b.s ?? ""))</pre>"
            case "img" where b.src?.hasPrefix("https://") == true: out += "<figure><img alt='\(escape(b.alt ?? ""))' src='\(escape(b.src ?? ""))'></figure>"
            default: break
            }
        }
        return out
    }

    private func inline(_ r: Article.Run) -> String {
        var t = escape(r.s)
        if r.b == 1 { t = "<b>\(t)</b>" }
        if r.i == 1 { t = "<i>\(t)</i>" }
        if r.c == 1 { t = "<code>\(t)</code>" }
        if let a = r.a, Urls.isWeb(a) { t = "<a href='\(escape(a))'>\(t)</a>" }
        return t
    }

    private func escape(_ s: String) -> String {
        [("&", "&amp;"), ("<", "&lt;"), (">", "&gt;"), ("\"", "&quot;"), ("'", "&#39;")].reduce(s) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }
}

/// The color and font inspector: the repository's own page, served from the app and from nowhere else.
private struct InspectorView: UIViewRepresentable {
    let call: String

    static func bytes(_ c: UIColor) -> String {
        var (r, g, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        c.getRed(&r, green: &g, blue: &b, alpha: &a)
        return "[" + [r, g, b].map { String(Int(($0 * 255).rounded())) }.joined(separator: ",") + "]"
    }

    @MainActor
    final class Files: NSObject, WKURLSchemeHandler, WKNavigationDelegate {
        private static let types = ["html": "text/html", "js": "text/javascript", "mjs": "text/javascript", "css": "text/css", "woff2": "font/woff2"]
        let call: String
        init(_ call: String) { self.call = call }

        func webView(_: WKWebView, start task: WKURLSchemeTask) {
            guard let u = task.request.url, u.host == "inspect", !u.path.contains(".."), let root = Bundle.main.resourceURL,
                  let data = try? Data(contentsOf: root.appendingPathComponent("inspect" + u.path)) else { return task.didFailWithError(URLError(.fileDoesNotExist)) }
            let headers = ["Content-Type": Files.types[u.pathExtension] ?? "application/octet-stream", "Content-Length": String(data.count), "Access-Control-Allow-Origin": "app://inspect"]
            task.didReceive(HTTPURLResponse(url: u, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers)!)
            task.didReceive(data)
            task.didFinish()
        }

        func webView(_: WKWebView, stop _: WKURLSchemeTask) {}
        func webView(_: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy { action.request.url?.scheme == "app" ? .allow : .cancel }
        func webView(_ w: WKWebView, didFinish _: WKNavigation!) {
            Task {
                do {
                    _ = try await w.callAsyncJavaScript("""
                        // WebKit may say that the page is done while its modules are still on their way.
                        for (let i = 0; i < 100 && !globalThis.show && !problems.length; i++) await new Promise((r) => setTimeout(r, 50));
                        if (!globalThis.show && !problems.length) await import('app://inspect/inspect.js');
                        if (!globalThis.show) throw Error(problems.join(', ') || 'only ' + performance.getEntriesByType('resource').map((r) => r.name.split('/').pop()).join(' ') + ' arrived');
                        \(call)
                        """, contentWorld: .page)
                } catch {
                    let why = (error as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String ?? error.localizedDescription
                    _ = try? await w.callAsyncJavaScript("document.getElementById('out').textContent = 'This could not be shown: ' + why", arguments: ["why": why], contentWorld: .page)
                }
            }
        }
        /// Keeps what went wrong while the page was loading.
        static let watch = WKUserScript(source: """
            globalThis.problems = [];
            addEventListener('error', (e) => problems.push(e.message || 'could not load ' + (e.target.src || e.target.href)), true);
            addEventListener('securitypolicyviolation', (e) => problems.push(e.violatedDirective + ' stopped ' + e.blockedURI));
            """, injectionTime: .atDocumentStart, forMainFrameOnly: true)
    }

    func makeCoordinator() -> Files { Files(call) }

    func makeUIView(context: Context) -> WKWebView {
        let c = WKWebViewConfiguration()
        c.setURLSchemeHandler(context.coordinator, forURLScheme: "app")
        c.userContentController.addUserScript(Files.watch)
        let w = WKWebView(frame: .zero, configuration: c)
        w.isOpaque = false
        w.backgroundColor = UIColor(Look.raised)
        w.navigationDelegate = context.coordinator
        w.accessibilityIdentifier = "inspector"
        w.load(URLRequest(url: URL(string: "app://inspect/index.html")!))
        return w
    }

    func updateUIView(_: WKWebView, context: Context) {}
}
