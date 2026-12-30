import ShieldCore
import SwiftUI
import WebKit

/// The one window: a page, a single thin bar, and whatever is open on top of them.
struct Window: View {
    @EnvironmentObject private var browser: Browser

    var body: some View { Front(tab: browser.active) }
}

private struct Front: View {
    @ObservedObject var tab: Tab
    @EnvironmentObject private var browser: Browser
    @EnvironmentObject private var prefs: Prefs
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var shield: Shield

    var body: some View {
        VStack(spacing: 0) {
            if prefs.barOnTop { Bar(tab: tab) }
            ZStack {
                if tab.isHome { Home(tab: tab) } else { PageHolder(page: tab.page).id(tab.page.map(ObjectIdentifier.init)) }
                if let n = tab.notice { NoticeView(notice: n) }
                switch browser.pick {
                case .color(let still): Loupe(still: still)
                case .font: TextPicker()
                case nil: EmptyView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topTrailing) {
                if browser.pick != nil {
                    Button("Cancel") { browser.pick = nil }
                        .font(Look.mono(14)).foregroundStyle(Look.text).frame(minWidth: 72, minHeight: 48)
                        .background(Look.raised, in: RoundedRectangle(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Look.muted))
                        .padding(.trailing, 12).padding(.top, 8)
                }
            }
            if !prefs.barOnTop { Bar(tab: tab) }
        }
        .background(Look.ground.ignoresSafeArea())
        // A page moves its own field above the keyboard; the bar stays where it is.
        .ignoresSafeArea(.keyboard)
        .overlay { if let text = browser.editing { Omnibox(text: text).transition(.opacity) } }
        .overlay(alignment: .bottom) { if let t = browser.toast { ToastView(toast: t) } }
        .background { Keys() }
        .sheet(item: browser.placing, onDismiss: { browser.closed() }) { p in
            Sheets(place: p).environmentObject(browser).environmentObject(prefs).environmentObject(library).environmentObject(shield).tint(Look.rose)
        }
    }
}

/// What a keyboard can do, as on Android and the desktop.
private struct Keys: View {
    @EnvironmentObject private var browser: Browser

    var body: some View {
        Group {
            key("t") { browser.newTab() }
            key("n", [.command, .shift]) { browser.newTab(burner: true) }
            key("w") { browser.close(browser.active) }
            key("l") { browser.editing = browser.active.url }
            key("r") { browser.active.reload() }
            key("f") { browser.active.page?.findInteraction?.presentFindNavigator(showingReplace: false) }
            key("[") { browser.back() }
            key("]") { browser.active.page?.goForward() }
            key("+") { browser.zoom(browser.prefs.textZoom + 10) }
            key("-") { browser.zoom(browser.prefs.textZoom - 10) }
            key("0") { browser.zoom(100) }
            key(.tab, .control) { browser.step(1) }
            key(.tab, [.control, .shift]) { browser.step(-1) }
        }
        .opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
    }

    private func key(_ k: KeyEquivalent, _ with: EventModifiers = .command, _ then: @escaping () -> Void) -> some View {
        Button("", action: then).keyboardShortcut(k, modifiers: with)
    }
}

/// Puts a tab's own web view on screen, wherever it was before.
struct PageHolder: UIViewRepresentable {
    let page: WKWebView?

    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.backgroundColor = UIColor(Look.ground)
        v.clipsToBounds = true
        return v
    }

    func updateUIView(_ v: UIView, context: Context) {
        guard let page, page.superview !== v else { return }
        page.removeFromSuperview()
        page.frame = v.bounds
        page.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        v.addSubview(page)
    }
}

private struct Bar: View {
    @ObservedObject var tab: Tab
    @EnvironmentObject private var browser: Browser
    @EnvironmentObject private var prefs: Prefs

    var body: some View {
        VStack(spacing: 0) {
            if !prefs.barOnTop { edge }
            HStack(spacing: 0) {
                shield
                Button { browser.editing = tab.url } label: {
                    Text(tab.isHome ? "Search or address" : Urls.display(tab.url)).font(Look.mono(15)).lineLimit(1)
                        .foregroundStyle(tab.isHome ? Look.muted : Urls.isHttp(tab.url) ? Look.warn : Look.text)
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(Pressed())
                .accessibilityLabel(tab.isHome ? "Search or address" : "Address, \(Urls.display(tab.url))\(Urls.isHttp(tab.url) ? ", not encrypted" : "")")
                if !tab.isHome {
                    IconButton(symbol: loading ? "xmark" : "arrow.clockwise", says: loading ? "Stop" : "Reload") { if loading { tab.page?.stopLoading() } else { tab.reload() } }
                }
                Button { browser.showTabs() } label: {
                    Text("\(browser.tabs.count)").font(Look.mono(12, .caption)).foregroundStyle(tab.isBurner ? Look.rose : Look.muted).frame(width: 24, height: 24)
                        .background(tab.isBurner ? Look.wash : .clear, in: RoundedRectangle(cornerRadius: 5))
                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(tab.isBurner ? Look.rose : Look.muted)).frame(width: 48, height: 48).contentShape(Rectangle())
                }
                .buttonStyle(Pressed())
                .accessibilityLabel(browser.tabs.count == 1 ? "1 tab" : "\(browser.tabs.count) tabs")
                IconButton(symbol: "line.3.horizontal", says: "Menu") { browser.show(.menu) }
            }
            if prefs.barOnTop { edge }
        }
        .background(Look.ground)
        // Sideways changes tabs.
        .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { g in
            if abs(g.translation.width) > 56, abs(g.translation.width) > abs(g.translation.height) * 2 { browser.step(g.translation.width < 0 ? 1 : -1) }
        })
    }

    private var loading: Bool { tab.loading && tab.notice == nil }

    private var edge: some View {
        GeometryReader { g in
            Look.line
            Look.rose.frame(width: g.size.width * max(0.05, tab.progress)).opacity(loading ? 1 : 0)
        }
        .frame(height: 2).accessibilityHidden(true)
    }

    private var shield: some View {
        let on = prefs.shielded(tab.site), count = tab.blockedCount
        return IconButton(symbol: on ? "shield" : "shield.slash", says: on ? "Shield, \(count) blocked" : "Shield is off for this site", color: on && count > 0 ? Look.ok : Look.muted) { browser.show(.shield) }
            .overlay(alignment: .topTrailing) {
                if on, count > 0 { Text(count > 99 ? "99" : "\(count)").font(Look.mono(10, .caption2)).foregroundStyle(Look.ok).padding(.top, 7).padding(.trailing, 4).allowsHitTesting(false).accessibilityHidden(true) }
            }
    }
}

struct Mark: View {
    var body: some View {
        (Text("[ ").foregroundStyle(Look.muted) + Text("better").foregroundStyle(Look.rose) + Text("chrome").foregroundStyle(Look.text) + Text(" ]").foregroundStyle(Look.muted))
            .font(Look.mono(22, .title2)).accessibilityLabel("betterchrome")
    }
}

/// An empty tab.
private struct Home: View {
    @ObservedObject var tab: Tab
    @EnvironmentObject private var browser: Browser
    @EnvironmentObject private var prefs: Prefs
    @EnvironmentObject private var library: Library

    var body: some View {
        GeometryReader { g in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Spacer(minLength: 24)
                    Mark().padding(.horizontal, 20).padding(.bottom, 12)
                    Text(about).font(Look.mono(13, .footnote)).lineSpacing(5).foregroundStyle(Look.muted).padding(.horizontal, 20).padding(.bottom, 16)
                    if !tab.isBurner {
                        ForEach(library.top(6)) { e in RowButton(e.name, Urls.display(e.url), symbol: e.starred ? "star" : "clock") { tab.load(e.url) } }
                    }
                }
                .padding(.bottom, 12).frame(maxWidth: 640, minHeight: g.size.height, alignment: .leading).frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Look.ground)
    }

    private var about: String {
        if tab.isBurner {
            return "Burner tab. It has its own cookies, logins and cache, shared with no other tab, and they are erased when you close it. Nothing is added to history. Sites, your network and your employer can still see your traffic."
        }
        return prefs.blockedTotal == 0 ? "Trackers are blocked from the first page you open." : "\(prefs.blockedTotal.formatted()) tracker requests blocked so far."
    }
}

/// Covers a page that did not load with what happened and the way forward.
private struct NoticeView: View {
    let notice: Tab.Notice
    @EnvironmentObject private var browser: Browser

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(notice.title).font(Look.mono(20, .title2)).foregroundStyle(Look.text).accessibilityAddTraits(.isHeader)
            Text(notice.detail).font(Look.mono(14)).lineSpacing(5).foregroundStyle(Look.muted)
            HStack(spacing: 10) {
                Button("Go back") { browser.back() }.buttonStyle(Wide(filled: true))
                Button(notice.action, action: notice.then).buttonStyle(Wide())
            }
            .padding(.top, 12)
        }
        .padding(24).frame(maxWidth: 560).frame(maxWidth: .infinity, maxHeight: .infinity).background(Look.ground)
    }
}

private struct ToastView: View {
    let toast: Browser.Toast
    @EnvironmentObject private var browser: Browser

    var body: some View {
        HStack(spacing: 12) {
            Text(toast.words).font(Look.mono(13)).foregroundStyle(Look.ground).lineLimit(3)
            Spacer(minLength: 0)
            if !toast.button.isEmpty {
                Button(toast.button) { browser.hush(); toast.then() }.font(Look.mono(13)).underline().foregroundStyle(Look.ground).frame(minWidth: 44, minHeight: 44)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 6).frame(maxWidth: 520, minHeight: 48)
        .background(Look.text, in: RoundedRectangle(cornerRadius: 8)).padding(.horizontal, 12).padding(.bottom, 60)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// Typing mode of the address bar. Suggestions come from open tabs, bookmarks and history on this phone; nothing
/// typed is sent anywhere until the person goes. Every engine is one tap away.
private struct Omnibox: View {
    @State var text: String
    @State private var touched = false
    @FocusState private var typing: Bool
    @EnvironmentObject private var browser: Browser
    @EnvironmentObject private var prefs: Prefs
    @EnvironmentObject private var library: Library

    var body: some View {
        VStack(spacing: 0) {
            if prefs.barOnTop { field; engines }
            GeometryReader { g in
                ScrollView {
                    VStack(spacing: 0) {
                        if !prefs.barOnTop { Spacer(minLength: 0) }
                        ForEach(prefs.barOnTop ? found : found.reversed()) { f in RowButton(f.title, f.more, symbol: f.symbol, action: f.then) }
                        if prefs.barOnTop { Spacer(minLength: 0) }
                    }
                    .frame(minHeight: g.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            if !prefs.barOnTop { engines; field }
        }
        .background(Look.ground.ignoresSafeArea())
        .onAppear {
            typing = true
            Task { try? await Task.sleep(for: .milliseconds(80)); UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil) }
        }
    }

    private var field: some View {
        HStack(spacing: 0) {
            TextField("Search or address", text: $text)
                .focused($typing).keyboardType(.webSearch).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.go)
                .font(Look.mono(16)).foregroundStyle(Look.text).frame(height: 50).padding(.leading, 14)
                .onSubmit { browser.visit(text) }
                .onChange(of: text) { touched = true }
                .accessibilityIdentifier("address")
            IconButton(symbol: "xmark", says: text.isEmpty ? "Cancel" : "Clear") { if text.isEmpty { browser.editing = nil } else { text = "" } }
        }
        .background(Look.raised, in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Look.rose)).padding(.horizontal, 8).padding(.vertical, 6)
    }

    /// The default engine leads.
    private var engines: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach([prefs.engine] + Engine.all.filter { $0 != prefs.engine }) { e in
                    Button { browser.visit(text, with: e) } label: {
                        Text(e.name).font(Look.mono(13)).foregroundStyle(Look.text).padding(.horizontal, 14).frame(height: 40)
                            .background(e == prefs.engine ? Look.wash : .clear, in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(e == prefs.engine ? Look.rose : Look.line)).frame(height: 48).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("Search with \(e.name)")
                }
            }
            .padding(.horizontal, 8)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private struct Found: Identifiable { let id: String, title: String, more: String, symbol: String, then: () -> Void }

    private var found: [Found] {
        let typed = text.trimmingCharacters(in: .whitespaces).lowercased()
        if !touched || typed.isEmpty { return [] }
        let open = browser.tabs.filter { $0 !== browser.active && !$0.isHome && ($0.title.lowercased().contains(typed) || $0.url.contains(typed)) }.prefix(2).map { t in
            Found(id: t.id.uuidString, title: t.name, more: "Switch to open tab", symbol: "arrow.right") { browser.editing = nil; browser.activate(t) }
        }
        return open + library.suggest(typed, 6 - open.count).map { e in
            Found(id: e.url, title: e.name, more: e.url, symbol: e.starred ? "star" : "clock") { browser.visit(e.url) }
        }
    }
}

/// Picks one pixel from a still of the page.
private struct Loupe: View {
    private let image: UIImage, pixels: Pixels?
    @State private var at: CGPoint?
    @EnvironmentObject private var browser: Browser
    private static let cells = 11, cell: CGFloat = 12

    init(still: UIImage) {
        image = still
        pixels = Pixels(still)
    }

    var body: some View {
        GeometryReader { g in
            let p = at ?? CGPoint(x: g.size.width / 2, y: g.size.height / 2)
            Canvas { c, size in
                c.draw(Image(uiImage: image), in: CGRect(origin: .zero, size: size))
                guard let pixels else { return }
                let cell = Loupe.cell, half = Loupe.cells / 2, side = cell * CGFloat(Loupe.cells)
                let left = max(0, min(size.width - side, p.x - side / 2)), top = p.y > side + 48 ? p.y - side - 40 : p.y + 40
                let (px, py) = pixels.place(p, in: size)
                for y in 0..<Loupe.cells {
                    for x in 0..<Loupe.cells {
                        c.fill(Path(CGRect(x: left + CGFloat(x) * cell, y: top + CGFloat(y) * cell, width: cell + 0.5, height: cell + 0.5)), with: .color(Color(uiColor: pixels.color(px + x - half, py + y - half))))
                    }
                }
                c.stroke(Path(CGRect(x: left, y: top, width: side, height: side)), with: .color(Look.rose), lineWidth: 2)
                c.stroke(Path(CGRect(x: left + CGFloat(half) * cell, y: top + CGFloat(half) * cell, width: cell, height: cell)), with: .color(.white), lineWidth: 2)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { at = $0.location }.onEnded { v in pick(v.location, in: g.size) })
            .overlay(alignment: .top) { Hint(text: pixels.map { q in let (x, y) = q.place(p, in: g.size); return q.hex(x, y) } ?? "This page can't be read") }
            .accessibilityElement()
            .accessibilityLabel(pixels.map { q in let (x, y) = q.place(p, in: g.size); return "Color \(q.hex(x, y)), double-tap to pick it" } ?? "This page can't be read")
            .accessibilityHint("Drag with touch, or use the actions menu to move the point")
            .accessibilityAction(.default) { pick(p, in: g.size) }
            .accessibilityAction(named: "Move left") { nudge(-12, 0, in: g.size) }
            .accessibilityAction(named: "Move right") { nudge(12, 0, in: g.size) }
            .accessibilityAction(named: "Move up") { nudge(0, -12, in: g.size) }
            .accessibilityAction(named: "Move down") { nudge(0, 12, in: g.size) }
            .accessibilityIdentifier("loupe")
        }
    }

    private func pick(_ point: CGPoint, in size: CGSize) {
        guard let pixels else { return }
        let (x, y) = pixels.place(point, in: size)
        browser.pick = nil
        browser.show(.color(pixels.color(x, y)))
    }

    private func nudge(_ dx: CGFloat, _ dy: CGFloat, in size: CGSize) {
        let p = at ?? CGPoint(x: size.width / 2, y: size.height / 2)
        at = CGPoint(x: max(0, min(size.width, p.x + dx)), y: max(0, min(size.height, p.y + dy)))
    }

    /// The still's colors as sRGB bytes.
    private final class Pixels {
        private let width: Int, height: Int, bytes: [UInt8]

        init?(_ image: UIImage) {
            guard let cg = image.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
            width = cg.width
            height = cg.height
            var b = [UInt8](repeating: 0, count: width * height * 4)
            let (w, h) = (width, height)
            let drawn = b.withUnsafeMutableBytes { p -> Bool in
                guard let c = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                c.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
                return true
            }
            guard drawn else { return nil }
            bytes = b
        }

        func place(_ p: CGPoint, in size: CGSize) -> (Int, Int) { (Int(p.x / max(1, size.width) * CGFloat(width)), Int(p.y / max(1, size.height) * CGFloat(height))) }

        private func rgb(_ x: Int, _ y: Int) -> ArraySlice<UInt8> {
            let i = (max(0, min(height - 1, y)) * width + max(0, min(width - 1, x))) * 4
            return bytes[i..<i + 3]
        }

        func color(_ x: Int, _ y: Int) -> UIColor {
            let c = rgb(x, y).map { CGFloat($0) / 255 }
            return UIColor(red: c[0], green: c[1], blue: c[2], alpha: 1)
        }

        func hex(_ x: Int, _ y: Int) -> String { "#" + rgb(x, y).map { String(format: "%02x", $0) }.joined() }
    }
}

private struct Hint: View {
    let text: String

    var body: some View {
        Text(text).font(Look.mono(15)).foregroundStyle(Look.text).padding(.horizontal, 12).frame(minHeight: 36)
            .background(Look.raised, in: RoundedRectangle(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Look.muted)).padding(.top, 12).allowsHitTesting(false)
    }
}

/// Picks one point on the page.
private struct TextPicker: View {
    @State private var at: CGPoint?
    @EnvironmentObject private var browser: Browser

    var body: some View {
        GeometryReader { g in
            let p = at ?? CGPoint(x: g.size.width / 2, y: g.size.height / 2)
            Color.black.opacity(0.001).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onEnded { v in browser.font(at: v.location.x / max(1, g.size.width), v.location.y / max(1, g.size.height)) })
                .overlay(alignment: .top) { Hint(text: "Tap any text") }
                .accessibilityElement()
                .accessibilityLabel("Inspect the text at this point")
                .accessibilityHint("Double-tap to inspect, or use the actions menu to move the point")
                .accessibilityAction(.default) { browser.font(at: p.x / max(1, g.size.width), p.y / max(1, g.size.height)) }
                .accessibilityAction(named: "Move left") { nudge(-24, 0, in: g.size) }
                .accessibilityAction(named: "Move right") { nudge(24, 0, in: g.size) }
                .accessibilityAction(named: "Move up") { nudge(0, -24, in: g.size) }
                .accessibilityAction(named: "Move down") { nudge(0, 24, in: g.size) }
                .accessibilityIdentifier("textpicker")
        }
    }

    private func nudge(_ dx: CGFloat, _ dy: CGFloat, in size: CGSize) {
        let p = at ?? CGPoint(x: size.width / 2, y: size.height / 2)
        at = CGPoint(x: max(0, min(size.width, p.x + dx)), y: max(0, min(size.height, p.y + dy)))
    }
}
