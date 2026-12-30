import ShieldCore
import SwiftUI

/// Files of the app's own.
enum Disk {
    static let home: URL = {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("betterchrome", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    /// What the Files app shows under the app's name.
    static let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]

    static func read<T: Decodable>(_ type: T.Type, _ url: URL) -> T? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    static func write<T: Encodable>(_ value: T, _ url: URL) { try? JSONEncoder().encode(value).write(to: url, options: .atomic) }

    static func bundled(_ name: String) -> String {
        guard let u = Bundle.main.resourceURL?.appendingPathComponent(name), let s = try? String(contentsOf: u, encoding: .utf8) else { fatalError("no \(name)") }
        return s
    }

    /// A name in Documents that nothing has yet.
    static func free(_ name: String) -> URL {
        var clean = name.replacingOccurrences(of: #"[\p{Cc}/\\:*?"<>|]+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        if clean.isEmpty || clean.hasPrefix(".") { clean = "file" + clean }
        let whole = clean as NSString
        let end = whole.pathExtension, base = String(whole.deletingPathExtension.prefix(80))
        var n = 1
        while true {
            let u = documents.appendingPathComponent(base + (n == 1 ? "" : " \(n)") + (end.isEmpty ? "" : "." + end))
            if !FileManager.default.fileExists(atPath: u.path) { return u }
            n += 1
        }
    }
}

/// Every setting, with its default beside its name.
@MainActor
final class Prefs: ObservableObject {
    @AppStorage("shield") var shield = true
    @AppStorage("https_first") var httpsFirst = true
    @AppStorage("clean_links") var cleanLinks = true
    @AppStorage("gpc") var gpc = true
    @AppStorage("safe_browsing") var safeBrowsing = true
    @AppStorage("history") var history = true
    @AppStorage("secure_burners") var hideBurners = true
    @AppStorage("background_play") var backgroundPlay = true
    @AppStorage("bar_on_top") var barOnTop = false
    @AppStorage("engine") var engineKey = "d"
    @AppStorage("theme") var theme = "system"
    @AppStorage("text_zoom") var textZoom = 100
    @AppStorage("blocked_total") var blockedTotal = 0
    @AppStorage("unshielded") private var unshielded = ""

    var engine: Engine { Engine.by(engineKey) }

    func shielded(_ site: String) -> Bool { shield && !unshielded.split(separator: " ").contains(Substring(site)) }

    func shield(_ site: String, _ on: Bool) {
        let rest = unshielded.split(separator: " ").map(String.init).filter { $0 != site }
        unshielded = (on ? rest : rest + [site]).joined(separator: " ")
    }

    func applyTheme() {
        let style: UIUserInterfaceStyle = theme == "light" ? .light : theme == "dark" ? .dark : .unspecified
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes { for w in scene.windows { w.overrideUserInterfaceStyle = style } }
    }
}

/// History and bookmarks, on this phone only. Suggestions come from here and nowhere else.
@MainActor
final class Library: ObservableObject {
    struct Entry: Codable, Identifiable, Equatable {
        var url: String
        var title = ""
        var visits = 0
        var seen = Date()
        var starred = false
        var id: String { url }
        var name: String { title.isEmpty ? Urls.display(url) : title }
    }

    /// The latest seen first.
    @Published private(set) var all: [Entry]
    private let file = Disk.home.appendingPathComponent("library.json")
    private var pending: Task<Void, Never>?

    init() { all = Disk.read([Entry].self, file) ?? [] }

    private func change(_ url: String, _ edit: (inout Entry) -> Void) {
        var e = all.first { $0.url == url } ?? Entry(url: url)
        edit(&e)
        all.removeAll { $0.url == url }
        if e.visits > 0 || e.starred { all.insert(e, at: all.firstIndex { $0.seen <= e.seen } ?? all.count) }
        if all.count > 5000, let old = all.lastIndex(where: { !$0.starred }) { all.remove(at: old) }
        save()
    }

    func visit(_ url: String, _ title: String) {
        change(url) { e in
            e.visits += 1
            e.seen = Date()
            if !title.isEmpty { e.title = title }
        }
    }

    func title(_ url: String, _ title: String) {
        guard let i = all.firstIndex(where: { $0.url == url }), all[i].title != title else { return }
        all[i].title = title
        save()
    }

    func star(_ url: String, _ title: String, _ on: Bool) {
        change(url) { e in
            e.starred = on
            if e.title.isEmpty { e.title = title }
        }
    }

    func isStarred(_ url: String) -> Bool { all.first { $0.url == url }?.starred == true }
    func forget(_ url: String) { change(url) { $0.visits = 0 } }

    func clearHistory() {
        all = all.filter(\.starred).map { e in
            var e = e
            e.visits = 0
            return e
        }
        save()
    }

    var bookmarks: [Entry] { all.filter(\.starred) }
    var recent: [Entry] { Array(all.filter { $0.visits > 0 }.prefix(300)) }

    func top(_ most: Int) -> [Entry] {
        Array(all.sorted { ($0.starred ? 1 : 0, $0.visits, $0.seen) > ($1.starred ? 1 : 0, $1.visits, $1.seen) }.prefix(most))
    }

    func suggest(_ typed: String, _ most: Int) -> [Entry] {
        let words = typed.lowercased().split(separator: " ")
        guard let first = words.first else { return [] }
        func rank(_ e: Entry) -> (Int, Int, Int, Date) { (Urls.display(e.url).hasPrefix(first) ? 1 : 0, e.starred ? 1 : 0, e.visits, e.seen) }
        let hits = all.filter { e in
            let text = (e.url + " " + e.title).lowercased()
            return words.allSatisfy { text.contains($0) }
        }
        return Array(hits.sorted { rank($0) > rank($1) }.prefix(most))
    }

    private func save() {
        guard pending == nil else { return }
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard let self, self.pending != nil else { return }
            self.pending = nil
            Disk.write(self.all, self.file)
        }
    }

    /// Writes now rather than after the pause, for when the app is going away.
    func flush() {
        pending?.cancel()
        pending = nil
        Disk.write(all, file)
    }
}
