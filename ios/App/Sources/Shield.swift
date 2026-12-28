import ShieldCore
import WebKit

/// The block list, as WebKit keeps it: requests to listed hosts end before a connection is made.
/// The list ships in the app; it is refreshed only when the person asks.
@MainActor
final class Shield: ObservableObject {
    private static let source = URL(string: "https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts")!
    /// A shorter answer is an error page or a broken list, not an update.
    private static let plausible = 20_000

    @Published private(set) var count = 0
    @Published private(set) var version = ""
    @Published private(set) var list: WKContentRuleList?
    private let store = WKContentRuleListStore.default()!
    private let updated = Disk.home.appendingPathComponent("hosts.txt")
    private var starting: Task<Void, Never>?

    private struct About: Codable { let id: String, count: Int, version: String }
    private let about = Disk.home.appendingPathComponent("shield.json")

    /// Ready when the list is; pages wait for it, so the first one is as protected as the last.
    func ready() async {
        if starting == nil { starting = Task { await start() } }
        await starting?.value
    }

    private func start() async {
        // A newer app brings a newer list than one downloaded before it was installed.
        let app = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        if let a = Disk.read(About.self, about), a.id.hasPrefix("app \(app) "), let kept = try? await store.contentRuleList(forIdentifier: a.id) {
            (list, count, version) = (kept, a.count, a.version)
            return
        }
        guard let packed = Bundle.main.url(forResource: "hosts", withExtension: "z").flatMap({ try? Data(contentsOf: $0) }),
              let text = try? (packed as NSData).decompressed(using: .zlib) as Data else { return }
        try? await use(String(decoding: text, as: UTF8.self), app)
    }

    private func use(_ text: String, _ app: String) async throws {
        let (hosts, rules) = await Task.detached {
            let h = HostList(text)
            return (h, h.rules)
        }.value
        guard hosts.count >= Shield.plausible else { throw Trouble("the list looks incomplete") }
        let id = "app \(app) \(hosts.version)"
        guard let made = try await store.compileContentRuleList(forIdentifier: id, encodedContentRuleList: rules) else { throw Trouble("the list can't be used") }
        for old in await store.availableIdentifiers() ?? [] where old != id { try? await store.removeContentRuleList(forIdentifier: old) }
        Disk.write(About(id: id, count: hosts.count, version: hosts.version), about)
        (list, count, version) = (made, hosts.count, hosts.version)
    }

    /// Downloads and swaps in the current list.
    func update() async throws {
        let (data, response) = try await URLSession(configuration: .ephemeral).data(from: Shield.source)
        guard let status = (response as? HTTPURLResponse)?.statusCode, status == 200 else { throw Trouble("the server didn't answer as it should") }
        try await use(String(decoding: data, as: UTF8.self), Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "")
    }
}

struct Trouble: LocalizedError {
    let errorDescription: String?
    init(_ words: String) { errorDescription = words }
}
