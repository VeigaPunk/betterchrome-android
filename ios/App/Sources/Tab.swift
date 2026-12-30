import Combine
import ShieldCore
import SwiftUI
import WebKit

/// One tab: an address, where it keeps its cookies, and the web view that shows it once the tab was looked at.
@MainActor
final class Tab: NSObject, ObservableObject, Identifiable {
    /// What stands between the person and the page, drawn over it.
    struct Notice {
        let title: String, detail: String, action: String
        let then: () -> Void
    }

    /// An upgraded load that shows nothing for this long is treated as "no HTTPS here".
    private static let upgradeTimeout = Duration.seconds(8)

    let id = UUID()
    unowned let browser: Browser
    /// A burner's own cookies, storage and cache, in memory only. Tabs that its pages open share it, and it ends with the last of them.
    let burner: WKWebsiteDataStore?
    /// The tab that opened this one. Back returns there.
    weak var opener: Tab?

    @Published var url = ""
    @Published var title = ""
    @Published var loading = false
    @Published var progress = 0.0
    @Published var notice: Notice?
    @Published private(set) var blocked: [String: Int] = [:]
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    @Published var preview: UIImage?
    var desktop = false
    private(set) var page: WKWebView?
    /// The http:// address behind a load that was upgraded to HTTPS and has not shown a page yet.
    private var upgradedFrom: String?
    /// The last address that identifiers were removed from; a server that insists on them gets its way.
    private var cleaned = ""
    private var loads = 0
    private var watching: Set<AnyCancellable> = []

    init(_ browser: Browser, burner: WKWebsiteDataStore? = nil, url: String = "", title: String = "") {
        self.browser = browser
        self.burner = burner
        self.url = url
        self.title = title
    }

    var isBurner: Bool { burner != nil }
    var isHome: Bool { url.isEmpty }
    var site: String { Urls.site(Urls.host(url)) }
    var name: String { isHome ? (isBurner ? "New burner tab" : "New tab") : title.isEmpty ? Urls.display(url) : title }
    var blockedCount: Int { blocked.values.reduce(0, +) }

    // MARK: Loading

    /// Loads an address the way it should be loaded: cleaned, and over HTTPS when possible.
    func load(_ to: String) {
        let prefs = browser.prefs
        let target = prefs.cleanLinks ? Urls.clean(to) : to
        let secure = prefs.httpsFirst && !browser.plainHosts.contains(Urls.host(target)) ? Urls.upgrade(target) : nil
        notice = nil
        url = secure ?? target
        upgradedFrom = secure == nil ? nil : target
        cleaned = target
        loads += 1
        let load = loads
        Task {
            await browser.shield.ready()
            guard load == loads, let address = URL(string: url) ?? URL(string: url.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? "") else { return }
            let page = self.page ?? make(browser.configuration(burner))
            protect(for: url)
            page.load(request(address))
            if secure == nil { return }
            try? await Task.sleep(for: Tab.upgradeTimeout)
            if load == loads, upgradedFrom == target {
                page.stopLoading()
                offerPlain()
            }
        }
    }

    private func request(_ u: URL) -> URLRequest {
        var r = URLRequest(url: u)
        if browser.prefs.gpc { r.setValue("1", forHTTPHeaderField: "Sec-GPC") }
        return r
    }

    /// Loads what the tab was on when the app was last open.
    func wake() { if page == nil, !isHome { load(url) } }

    /// The list applies to every site but the ones the person let off.
    private func protect(for url: String) {
        guard let content = page?.configuration.userContentController else { return }
        content.removeAllContentRuleLists()
        if let list = browser.shield.list, browser.prefs.shielded(Urls.site(Urls.host(url))) { content.add(list) }
    }

    private func offerPlain(certificate: Bool = false) {
        guard let plain = upgradedFrom else { return }
        upgradedFrom = nil
        let detail = certificate
            ? "The certificate of \(Urls.display(plain)) can't be trusted. Without encryption, others on your network can read or change this page."
            : "\(Urls.display(plain)) did not answer over HTTPS. Without it, others on your network can read or change this page."
        notice = Notice(title: certificate ? "Connection stopped" : "No secure connection", detail: detail,
                        action: "Open without encryption") { [weak self] in
            self?.browser.plainHosts.insert(Urls.host(plain))
            self?.load(plain)
        }
    }

    /// Applies the shield setting to a page that is already open, without loading a shed tab.
    func updateShield() { protect(for: url) }

    /// Takes the configuration WebKit wants for a window that a page opened.
    @discardableResult
    func make(_ configuration: WKWebViewConfiguration) -> WKWebView {
        rest()
        // Each tab has rules of its own, because each site can be let off.
        configuration.userContentController = browser.content()
        let w = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 700), configuration: configuration)
        w.navigationDelegate = self
        w.uiDelegate = self
        w.allowsBackForwardNavigationGestures = true
        w.isFindInteractionEnabled = true
        // The app's color until the first page is there. After that a page without colors gets the white it was written for.
        w.isOpaque = false
        w.backgroundColor = UIColor(Look.ground)
        w.accessibilityIdentifier = "page"
        w.pageZoom = CGFloat(browser.prefs.textZoom) / 100
        let pull = UIRefreshControl()
        pull.addAction(UIAction { [weak self, weak pull] _ in
            self?.reload()
            pull?.endRefreshing()
        }, for: .valueChanged)
        w.scrollView.refreshControl = pull
        page = w
        protect(for: url)
        w.publisher(for: \.title).sink { [weak self] t in self?.changed(title: t ?? "") }.store(in: &watching)
        w.publisher(for: \.url).sink { [weak self] u in self?.moved(to: u) }.store(in: &watching)
        w.publisher(for: \.estimatedProgress).sink { [weak self] p in self?.progress = p }.store(in: &watching)
        w.publisher(for: \.isLoading).sink { [weak self] l in self?.loading = l }.store(in: &watching)
        w.publisher(for: \.canGoBack).sink { [weak self] b in self?.canGoBack = b }.store(in: &watching)
        w.publisher(for: \.canGoForward).sink { [weak self] b in self?.canGoForward = b }.store(in: &watching)
        browser.objectWillChange.send()
        return w
    }

    private var remembers: Bool { notice == nil && !isBurner && browser.prefs.history }

    private func changed(title t: String) {
        if t.isEmpty || t == title || page?.url == nil || Urls.isWeb(t) { return }
        title = t
        if remembers { browser.library.title(url, t) }
        browser.save()
    }

    /// A page can change its address without a load.
    private func moved(to u: URL?) {
        guard let u = u?.absoluteString, Urls.isWeb(u), u != url else { return }
        url = u
        if !loading, remembers { browser.library.visit(u, title) }
        browser.save()
    }

    /// Lets the view go; the address stays.
    func rest() {
        watching = []
        page?.stopLoading()
        page?.navigationDelegate = nil
        page?.uiDelegate = nil
        page?.removeFromSuperview()
        page = nil
        loading = false
        canGoBack = false
        canGoForward = false
    }

    func reload() {
        if isHome { return }
        if notice != nil || page?.url == nil { load(url) } else {
            protect(for: url)
            page?.reload()
        }
    }

    /// Back in the page, or to the tab this one came from. False when there is nowhere to go.
    func back() -> Bool {
        if notice != nil, page?.url != nil, page?.url?.absoluteString != url {
            notice = nil
            url = page?.url?.absoluteString ?? url
            return true
        }
        if page?.canGoBack == true {
            notice = nil
            page?.goBack()
            return true
        }
        return false
    }

    func setDesktop(_ on: Bool) {
        desktop = on
        page?.reloadFromOrigin()
    }

    func resetBlocked() {
        browser.prefs.blockedTotal += blockedCount
        blocked = [:]
    }

    /// WebKit tells its own browser which requests a list stopped, through a call that its public header leaves out.
    /// Without it the shield would still block, and count nothing.
    @objc(_webView:contentRuleListWithIdentifier:performedAction:forURL:)
    func webView(_ w: WKWebView, rules _: String, performed action: NSObject, for url: URL) {
        guard action.responds(to: NSSelectorFromString("blockedLoad")), action.value(forKey: "blockedLoad") as? Bool == true, let host = url.host?.lowercased() else { return }
        blocked[host, default: 0] += 1
    }

    private func fail(_ error: Error) {
        let e = error as NSError
        // Stopped by the person, or turned into a download.
        if e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled || e.domain == "WebKitErrorDomain" && e.code == 102 { return }
        let secure = (NSURLErrorClientCertificateRequired...NSURLErrorSecureConnectionFailed).contains(e.code)
        let offline = e.code == NSURLErrorNotConnectedToInternet
        // Going without encryption helps only when the site was reached.
        if upgradedFrom != nil, !offline, e.code != NSURLErrorCannotFindHost, e.code != NSURLErrorDNSLookupFailed { return offerPlain(certificate: secure) }
        let failed = (e.userInfo[NSURLErrorFailingURLErrorKey] as? URL)?.absoluteString ?? url
        let host = Urls.display(failed), again = upgradedFrom ?? failed
        upgradedFrom = nil
        url = failed
        let detail: String
        switch e.code {
        case _ where secure: detail = "The certificate of \(host) can't be trusted, so nothing was sent. (\(e.localizedDescription))"
        case NSURLErrorNotConnectedToInternet: detail = "This iPhone has no internet connection."
        case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed: detail = "No address was found for \(host). Check the spelling and your connection."
        case NSURLErrorCannotConnectToHost, NSURLErrorTimedOut, NSURLErrorNetworkConnectionLost: detail = "\(host) did not answer."
        case NSURLErrorHTTPTooManyRedirects: detail = "\(host) keeps redirecting to itself."
        default: detail = "\(host) could not be opened (\(e.localizedDescription))."
        }
        notice = Notice(title: secure ? "Connection stopped" : "Page not loaded", detail: detail, action: "Try again") { [weak self] in self?.load(again) }
    }
}

extension Tab: WKNavigationDelegate {
    func webView(_ w: WKWebView, decidePolicyFor action: WKNavigationAction, preferences: WKWebpagePreferences,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
        preferences.preferredContentMode = desktop ? .desktop : .mobile
        guard let to = action.request.url, action.targetFrame?.isMainFrame != false else { return decisionHandler(.allow, preferences) }
        let address = to.absoluteString, scheme = to.scheme?.lowercased() ?? ""
        guard Urls.isWeb(address) else {
            if ["about", "blob", "data"].contains(scheme) { return decisionHandler(action.shouldPerformDownload ? .download : .allow, preferences) }
            decisionHandler(.cancel, preferences)
            // Only a tap may ask to leave, or a page could nag.
            guard action.navigationType == .linkActivated else { return }
            Task {
                let (n, _) = await Ask.question("Leave betterchrome?", "This page wants to open another app (\(scheme): link).", ["Stay", "Open app"])
                if n == 1, !(await UIApplication.shared.open(to)) { browser.say("No app can open this link") }
            }
            return
        }
        let prefs = browser.prefs, read = (action.request.httpMethod ?? "GET") == "GET", history = action.navigationType == .backForward || action.navigationType == .reload
        if read, !history {
            if prefs.httpsFirst, !browser.plainHosts.contains(Urls.host(address)), let secure = Urls.upgrade(address) {
                decisionHandler(.cancel, preferences)
                if secure == url, w.isLoading {
                    // The HTTPS address sends us straight back: this site has no secure version.
                    upgradedFrom = address
                    offerPlain()
                } else { load(address) }
                return
            }
            let clean = Urls.clean(address)
            if prefs.cleanLinks, clean != address, clean != cleaned {
                decisionHandler(.cancel, preferences)
                return load(address)
            }
        }
        if action.targetFrame != nil { protect(for: address) }
        decisionHandler(action.shouldPerformDownload ? .download : .allow, preferences)
    }

    func webView(_ w: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void) {
        let attached = (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")?.lowercased().hasPrefix("attachment") == true
        decisionHandler(response.canShowMIMEType && !attached ? .allow : .download)
    }

    func webView(_ w: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { taken(download) }
    func webView(_ w: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { taken(download) }

    private func taken(_ d: WKDownload) {
        upgradedFrom = nil
        browser.downloads.take(d)
    }

    func webView(_ w: WKWebView, didCommit _: WKNavigation!) {
        notice = nil
        w.isOpaque = true
        upgradedFrom = nil
        resetBlocked()
        title = ""
        if let u = w.url?.absoluteString, Urls.isWeb(u) { url = u }
        browser.save()
    }

    func webView(_ w: WKWebView, didFinish _: WKNavigation!) {
        cleaned = ""
        if let t = w.title, !t.isEmpty, !Urls.isWeb(t) { title = t }
        if remembers, Urls.isWeb(url) { browser.library.visit(url, title) }
    }

    func webView(_ w: WKWebView, didFail _: WKNavigation!, withError error: Error) { fail(error) }
    func webView(_ w: WKWebView, didFailProvisionalNavigation _: WKNavigation!, withError error: Error) { fail(error) }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) {
        notice = Notice(title: "This page stopped", detail: "The iPhone closed it, most often to free memory. Your other tabs are fine.", action: "Reload") { [weak self] in
            guard let self else { return }
            load(url)
        }
    }

    func webView(_ w: WKWebView, respondTo challenge: URLAuthenticationChallenge) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        let space = challenge.protectionSpace
        guard [NSURLAuthenticationMethodHTTPBasic, NSURLAuthenticationMethodHTTPDigest].contains(space.authenticationMethod), challenge.previousFailureCount < 3 else { return (.performDefaultHandling, nil) }
        let (n, typed) = await Ask.question("Sign in to \(space.host)", "", ["Cancel", "Sign in"], fields: [("User name", "", false), ("Password", "", true)])
        return n == 1 && typed.count == 2 ? (.useCredential, URLCredential(user: typed[0], password: typed[1], persistence: isBurner ? .none : .forSession)) : (.cancelAuthenticationChallenge, nil)
    }
}

extension Tab: WKUIDelegate {
    func webView(_ w: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        let t = browser.add(burner: burner, opener: self)
        t.url = action.request.url?.absoluteString ?? "about:blank"
        let view = t.make(configuration)
        browser.activate(t)
        return view
    }

    func webViewDidClose(_ w: WKWebView) { if opener != nil { browser.close(self) } }

    func webView(_ w: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async { await Ask.say(frame.securityOrigin.host, message) }

    func webView(_ w: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool {
        await Ask.question(frame.securityOrigin.host, message, ["Cancel", "OK"]).0 == 1
    }

    func webView(_ w: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo) async -> String? {
        let (n, typed) = await Ask.question(frame.securityOrigin.host, prompt, ["Cancel", "OK"], fields: [("", defaultText ?? "", false)])
        return n == 1 ? typed.first : nil
    }

    /// What holding a link offers.
    func webView(_ w: WKWebView, contextMenuConfigurationForElement element: WKContextMenuElementInfo, completionHandler: @escaping @MainActor (UIContextMenuConfiguration?) -> Void) {
        guard let link = element.linkURL?.absoluteString, Urls.isWeb(link) else { return completionHandler(nil) }
        func item(_ title: String, _ symbol: String, _ then: @escaping (Tab) -> Void) -> UIAction {
            UIAction(title: title, image: UIImage(systemName: symbol)) { [weak self] _ in if let self { then(self) } }
        }
        completionHandler(UIContextMenuConfiguration(actionProvider: { [isBurner] _ in
            UIMenu(children: [
                item(isBurner ? "Open in new tab of this burner" : "Open in new tab", "plus") { $0.browser.open(link, burner: $0.burner, opener: $0) },
                item("Open in new burner tab", "flame") { $0.browser.open(link, burner: .nonPersistent(), opener: $0) },
                item("Copy clean link", "checkmark") { $0.browser.copy(Urls.clean(link)) },
                item("Share link", "square.and.arrow.up") { _ in Ask.share([URL(string: Urls.clean(link)) ?? link as Any]) },
            ])
        }))
    }
}
