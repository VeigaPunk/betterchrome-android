import AVFoundation
import ShieldCore
import SwiftUI
import WebKit

/// The tabs, and what every part of the app shares.
@MainActor
final class Browser: NSObject, ObservableObject {
    /// What is open over the page.
    enum Place: Identifiable {
        case menu, tabs, shield, bookmarks, history, settings, licenses
        case reader(String), color(UIColor), font(String)

        var id: String {
            switch self {
            case .reader: return "reader"
            case .color: return "color"
            case .font: return "font"
            default: return String(describing: self)
            }
        }
    }

    /// Picking a point on the page: a color from its picture, or the font of a text.
    enum Pick { case color(UIImage), font }

    struct Toast: Equatable {
        let words: String
        var button = ""
        var then: () -> Void = {}
        let id = UUID()
        static func == (a: Toast, b: Toast) -> Bool { a.id == b.id }
    }

    @Published private(set) var tabs: [Tab] = []
    @Published private(set) var active: Tab!
    @Published private(set) var place: Place?
    @Published var editing: String?
    @Published var pick: Pick?
    @Published private(set) var toast: Toast?
    let prefs = Prefs()
    let library = Library()
    let shield = Shield()
    let downloads = Downloads()
    /// Hosts the person agreed to open without encryption, until the app is closed.
    var plainHosts: Set<String> = []
    private var after: (() -> Void)?
    private var saving = false
    private let session = Disk.home.appendingPathComponent("session.json")

    private struct Kept: Codable {
        struct One: Codable { let url: String, title: String, desktop: Bool }
        let tabs: [One], active: Int
    }

    override init() {
        super.init()
        downloads.browser = self
        if let kept = Disk.read(Kept.self, session) {
            tabs = kept.tabs.map { k in
                let t = Tab(self, url: k.url, title: k.title)
                t.desktop = k.desktop
                return t
            }
            if tabs.indices.contains(kept.active) { active = tabs[kept.active] }
        }
        if tabs.isEmpty { tabs = [Tab(self)] }
        if active == nil { active = tabs[0] }
        Task { await shield.ready() }
        active.wake()
    }

    func configuration(_ burner: WKWebsiteDataStore?) -> WKWebViewConfiguration {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = burner ?? .default()
        c.allowsInlineMediaPlayback = true
        c.allowsPictureInPictureMediaPlayback = true
        c.preferences.isFraudulentWebsiteWarningEnabled = prefs.safeBrowsing
        // What Safari says of itself: neither the phone's model nor this app's name.
        c.applicationNameForUserAgent = "Version/\(UIDevice.current.systemVersion) Mobile/15E148 Safari/604.1"
        return c
    }

    func content() -> WKUserContentController {
        let c = WKUserContentController()
        if prefs.gpc {
            c.addUserScript(WKUserScript(source: "try{Object.defineProperty(Navigator.prototype,'globalPrivacyControl',{get:()=>true,configurable:true})}catch(e){}", injectionTime: .atDocumentStart, forMainFrameOnly: false))
        }
        return c
    }

    // MARK: Tabs

    func add(burner: WKWebsiteDataStore? = nil, opener: Tab? = nil, url: String = "") -> Tab {
        let t = Tab(self, burner: burner, url: url)
        t.opener = opener
        // One opened from another belongs beside it.
        let at = opener.flatMap { p in tabs.firstIndex { $0 === p } }.map { $0 + 1 } ?? tabs.count
        tabs.insert(t, at: at)
        return t
    }

    func open(_ url: String, burner: WKWebsiteDataStore? = nil, opener: Tab? = nil) {
        let t = opener == nil && active.isHome && !active.isBurner && burner == nil ? active! : add(burner: burner, opener: opener)
        t.load(url)
        activate(t)
        save()
    }

    func newTab(burner: Bool = false) {
        activate(add(burner: burner ? .nonPersistent() : nil))
        editing = ""
    }

    func activate(_ t: Tab) {
        if active === t { return }
        pick = nil
        active = t
        t.wake()
        save()
    }

    func close(_ t: Tab) {
        guard let i = tabs.firstIndex(where: { $0 === t }) else { return }
        t.resetBlocked()
        if tabs.count == 1 { _ = add() }
        if t === active { activate(t.opener.flatMap { p in tabs.first { $0 === p } } ?? tabs[i == tabs.count - 1 ? i - 1 : i + 1]) }
        tabs.removeAll { $0 === t }
        t.rest()
        save()
    }

    func step(_ by: Int) {
        guard tabs.count > 1, let i = tabs.firstIndex(where: { $0 === active }) else { return }
        activate(tabs[(i + by + tabs.count) % tabs.count])
    }

    func back() {
        if active.back() { return }
        if active.opener != nil { close(active) } else if !active.isHome, active.notice != nil { close(active) }
    }

    /// Goes to an address, or searches for what isn't one.
    func visit(_ typed: String, with engine: Engine? = nil) {
        guard typed.contains(where: { !$0.isWhitespace }) else { return }
        editing = nil
        active.load(engine?.search(typed) ?? Engine.resolve(typed, prefs.engine))
    }

    func save() {
        if saving { return }
        saving = true
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            saving = false
            keep()
        }
    }

    /// Burner tabs are never written down.
    func keep() {
        let kept = tabs.filter { !$0.isHome && !$0.isBurner && Urls.isWeb($0.url) }
        Disk.write(Kept(tabs: kept.map { .init(url: $0.url, title: $0.title, desktop: $0.desktop) }, active: kept.firstIndex { $0 === active } ?? -1), session)
    }

    /// Memory is short: only the tab in front and burners, which would lose what they hold, keep their pages.
    func shed() { for t in tabs where t !== active && !t.isBurner { t.rest() } }

    func zoom(_ percent: Int) {
        prefs.textZoom = max(50, min(200, percent))
        for t in tabs { t.page?.pageZoom = CGFloat(prefs.textZoom) / 100 }
        say("Text \(prefs.textZoom)%")
    }

    // MARK: Coming and going

    /// Sound goes on when the app leaves the screen, unless the person turned that off.
    func listen() { try? AVAudioSession.sharedInstance().setCategory(prefs.backgroundPlay ? .playback : .ambient) }

    func left() {
        keep()
        library.flush()
        if !prefs.backgroundPlay { for t in tabs { t.page?.pauseAllMediaPlayback() } }
    }

    // MARK: Tools

    func snapshot() async -> UIImage? {
        guard let page = active.page, page.window != nil else { return nil }
        return try? await page.takeSnapshot(configuration: nil)
    }

    func showTabs() {
        let t: Tab = active
        Task {
            if t.notice == nil, !t.isHome, let page = t.page, page.window != nil {
                let c = WKSnapshotConfiguration()
                c.snapshotWidth = 200
                c.afterScreenUpdates = false
                t.preview = try? await page.takeSnapshot(configuration: c)
            }
            show(.tabs)
        }
    }

    func pickColor() {
        Task { if let still = await snapshot() { pick = .color(still) } else { say("This page can't be read") } }
    }

    func font(at x: CGFloat, _ y: CGFloat) {
        pick = nil
        Task {
            do {
                let found = try await active.page?.callAsyncJavaScript("return (\(script("font-at.js")))(x, y)", arguments: ["x": x, "y": y], in: nil, contentWorld: .world(name: "app"))
                if let json = found as? String { show(.font(json)) } else { say("No text there") }
            } catch {
                say("This page can't be read: " + ((error as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String ?? error.localizedDescription))
            }
        }
    }

    func read() {
        Task {
            let found = try? await active.page?.callAsyncJavaScript("return \(script("reader.js"))", arguments: [:], in: nil, contentWorld: .world(name: "app"))
            if let json = found as? String { show(.reader(json)) } else { say("No article found on this page") }
        }
    }

    /// One of the shared page scripts: a single expression after its comments.
    private func script(_ name: String) -> String {
        Disk.bundled(name).replacingOccurrences(of: #"\A(//.*\n)+"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func print() {
        guard let page = active.page else { return }
        let c = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary: nil)
        info.jobName = active.name
        c.printInfo = info
        c.printFormatter = page.viewPrintFormatter()
        c.present(animated: true)
    }

    func copy(_ text: String) {
        UIPasteboard.general.string = text
        say("Copied")
    }

    func clearData() async {
        library.clearHistory()
        await WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        say("Browsing data cleared")
    }

    // MARK: What is open over the page

    func show(_ p: Place) {
        after = nil
        place = p
    }

    /// Closes what is open; `then` waits until it is gone.
    func close(then: (() -> Void)? = nil) {
        if place == nil { then?(); return }
        after = then
        place = nil
    }

    func closed() {
        let a = after
        after = nil
        a?()
    }

    var placing: Binding<Place?> { Binding(get: { self.place }, set: { if $0 == nil { self.place = nil } }) }

    func say(_ words: String, _ button: String = "", _ then: @escaping () -> Void = {}) {
        let t = Toast(words: words, button: button, then: then)
        withAnimation { toast = t }
        UIAccessibility.post(notification: .announcement, argument: words)
        Task {
            try? await Task.sleep(for: .seconds(button.isEmpty ? 3 : 6))
            if toast == t { hush() }
        }
    }

    func hush() { withAnimation { toast = nil } }
}

/// Files that pages hand over, into the app's folder in Files.
@MainActor
final class Downloads: NSObject, WKDownloadDelegate {
    weak var browser: Browser?
    private var going: [ObjectIdentifier: (WKDownload, URL)] = [:]

    func take(_ d: WKDownload) { d.delegate = self }

    func download(_ d: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename name: String) async -> URL? {
        let to = Disk.free(name)
        going[ObjectIdentifier(d)] = (d, to)
        browser?.say("Downloading \(to.lastPathComponent)")
        return to
    }

    func downloadDidFinish(_ d: WKDownload) {
        guard let (_, file) = going.removeValue(forKey: ObjectIdentifier(d)) else { return }
        browser?.say("Saved \(file.lastPathComponent)", "Share") { Ask.share([file]) }
    }

    func download(_ d: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        let name = going.removeValue(forKey: ObjectIdentifier(d))?.1.lastPathComponent ?? "The file"
        browser?.say("\(name) wasn't downloaded: \(error.localizedDescription)")
    }
}
