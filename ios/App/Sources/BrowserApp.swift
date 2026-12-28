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
            Window(phase: phase).environmentObject(browser).environmentObject(browser.prefs).environmentObject(browser.library).environmentObject(browser.shield).tint(Look.rose)
                .onAppear {
                    browser.prefs.applyTheme()
                    browser.listen()
                }
                .onOpenURL { u in
                    // betterchrome:https://example.com or betterchrome://open?url=…
                    let asked = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "url" }?.value ?? String(u.absoluteString.dropFirst("betterchrome:".count))
                    if Urls.isWeb(asked) { browser.open(asked) }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in browser.shed() }
        }
        .onChange(of: phase) { _, p in if p == .background { browser.left() } }
    }
}
