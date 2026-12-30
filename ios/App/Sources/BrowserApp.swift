import ShieldCore
import SwiftUI

@main
struct BrowserApp: App {
    @StateObject private var browser: Browser
    @Environment(\.scenePhase) private var phase

    init() {
        #if DEBUG
        // Tests start as if the app was just installed.
        if ProcessInfo.processInfo.arguments.contains("-fresh") {
            UserDefaults.standard.removePersistentDomain(forName: Bundle.main.bundleIdentifier!)
            for f in [Disk.home, Disk.documents] { try? FileManager.default.contentsOfDirectory(at: f, includingPropertiesForKeys: nil).forEach { try FileManager.default.removeItem(at: $0) } }
        }
        #endif
        _browser = StateObject(wrappedValue: Browser())
    }

    var body: some Scene {
        WindowGroup {
            Window().environmentObject(browser).environmentObject(browser.prefs).environmentObject(browser.library).environmentObject(browser.shield).tint(Look.rose)
                .onAppear {
                    browser.prefs.applyTheme()
                    browser.listen()
                    coverBurners(phase)
                }
                .onOpenURL { u in
                    // betterchrome:https://example.com or betterchrome://open?url=…
                    let asked = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "url" }?.value ?? String(u.absoluteString.dropFirst("betterchrome:".count))
                    if Urls.isWeb(asked) { browser.open(asked) }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in browser.shed() }
        }
        .onChange(of: phase) { _, p in
            coverBurners(p)
            if p == .background { browser.left() }
        }
    }

    @MainActor
    private func coverBurners(_ p: ScenePhase) {
        let tabsOpen = browser.place.map { if case .tabs = $0 { return true }; return false } ?? false
        let hidden = p != .active && browser.prefs.hideBurners && (browser.active.isBurner || (tabsOpen && browser.tabs.contains { $0.isBurner }))
        BurnerCover.show(hidden)
    }
}

/// Sits in a window of its own above sheets and alerts, because a SwiftUI cover under a sheet never hides the sheet.
@MainActor
private enum BurnerCover {
    private static var window: UIWindow?

    static func show(_ on: Bool) {
        if !on {
            window?.isHidden = true
            window = nil
            return
        }
        guard window == nil else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first else { return }
        let root = UIViewController()
        root.view.backgroundColor = UIColor(Look.ground)
        root.view.accessibilityViewIsModal = true
        let mark = UIHostingController(rootView: Mark())
        mark.view.backgroundColor = .clear
        mark.view.translatesAutoresizingMaskIntoConstraints = false
        root.view.addSubview(mark.view)
        NSLayoutConstraint.activate([mark.view.centerXAnchor.constraint(equalTo: root.view.centerXAnchor), mark.view.centerYAnchor.constraint(equalTo: root.view.centerYAnchor)])
        let w = UIWindow(windowScene: scene)
        w.windowLevel = .alert + 1
        w.rootViewController = root
        // Never makeKey: the page keeps the key window and its keyboard.
        w.isHidden = false
        window = w
    }
}
