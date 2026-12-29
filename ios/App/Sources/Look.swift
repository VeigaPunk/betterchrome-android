import SwiftUI

/// The Android app's colors and type.
enum Look {
    static let ground = pair(0xFAFAFB, 0x0B0C0F), raised = pair(0xFFFFFF, 0x161921), line = pair(0xDADDE4, 0x323848), text = pair(0x15171C, 0xE8EAF0)
    static let muted = pair(0x5F6679, 0x8D95A8), rose = pair(0xC2184E, 0xFF5C8A), ok = pair(0x13704A, 0x5FE0A4), warn = pair(0x8A5A00, 0xF3C562)
    static let onRose = pair(0xFFFFFF, 0x2A0D17), wash = Look.rose.opacity(0.1)

    static func mono(_ size: CGFloat, _ like: Font.TextStyle = .body) -> Font { .custom("JetBrainsMonoNLNFM-Regular", size: size, relativeTo: like) }

    private static func pair(_ light: Int, _ dark: Int) -> Color {
        func one(_ v: Int) -> UIColor { UIColor(red: CGFloat(v >> 16) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? one(dark) : one(light) })
    }

    /// A color as a page writes it.
    static func css(_ c: Color, _ dark: Bool) -> String {
        var (r, g, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        UIColor(c).resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light)).getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02x%02x%02x", Int(r * 255 + 0.5), Int(g * 255 + 0.5), Int(b * 255 + 0.5))
    }
}

/// A wide button: filled for the thing to do, plain for the others.
struct Wide: ButtonStyle {
    var filled = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Look.mono(14, .subheadline))
            .multilineTextAlignment(.center)
            .foregroundStyle(filled ? Look.onRose : Look.text)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(filled ? Look.rose : .clear, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(filled ? .clear : Look.line))
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

struct Pressed: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(Rectangle()).background(Look.text.opacity(configuration.isPressed ? 0.08 : 0))
    }
}

/// A symbol with a finger's worth of room.
struct IconButton: View {
    let symbol: String, says: String
    var on = true
    var color = Look.muted
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 18)).foregroundStyle(color).frame(width: 48, height: 48).contentShape(Rectangle())
        }
        .buttonStyle(Pressed())
        .disabled(!on)
        .opacity(on ? 1 : 0.35)
        .accessibilityLabel(says)
    }
}

/// One line of a list: a picture, what it is, and more about it.
struct Row<Picture: View>: View {
    let title: String
    var more = ""
    @ViewBuilder let picture: Picture

    var body: some View {
        HStack(spacing: 16) {
            picture.frame(width: 24, height: 24).foregroundStyle(Look.muted)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Look.mono(14)).foregroundStyle(Look.text).lineLimit(2)
                if !more.isEmpty { Text(more).font(Look.mono(12, .footnote)).foregroundStyle(Look.muted).lineLimit(3) }
            }
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .frame(minHeight: 52)
        .accessibilityElement(children: .combine)
    }
}

extension Row where Picture == Image {
    init(_ title: String, _ more: String = "", symbol: String) {
        self.init(title: title, more: more) { Image(systemName: symbol) }
    }
}

struct RowButton: View {
    let title: String, more: String, symbol: String
    let action: () -> Void

    init(_ title: String, _ more: String = "", symbol: String, action: @escaping () -> Void) {
        self.title = title; self.more = more; self.symbol = symbol; self.action = action
    }

    var body: some View { Button(action: action) { Row(title, more, symbol: symbol) }.buttonStyle(Pressed()) }
}

/// What slides up from below: a title, a way out, and a list no taller than it has to be.
struct Panel<Tools: View, Content: View>: View {
    let title: String
    var scrolls = true
    @ViewBuilder var tools: Tools
    @ViewBuilder var content: Content
    @EnvironmentObject private var browser: Browser
    @State private var tall: CGFloat = 320

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text(title).font(Look.mono(16, .title3)).foregroundStyle(Look.text).lineLimit(1).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                tools
                IconButton(symbol: "xmark", says: "Close") { browser.close() }
            }
            .padding(.leading, 20).padding(.trailing, 6).padding(.top, 14)
            if scrolls {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) { content }
                        .frame(maxWidth: 640, alignment: .leading)
                        .frame(maxWidth: .infinity)
                        .padding(.bottom, 16)
                        .background(GeometryReader { g in Color.clear.onAppear { tall = g.size.height }.onChange(of: g.size.height) { _, h in tall = h } })
                }
                .scrollBounceBehavior(.basedOnSize)
            } else { content }
        }
        .background(Look.raised)
        .presentationDetents(scrolls ? [.height(tall + 70)] : [.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Look.raised)
    }
}

extension Panel where Tools == EmptyView {
    init(_ title: String, scrolls: Bool = true, @ViewBuilder content: () -> Content) {
        self.init(title: title, scrolls: scrolls, tools: { EmptyView() }, content: content)
    }
}

/// Questions that come from outside SwiftUI: from a page, WebKit or an extension.
@MainActor
enum Ask {
    static var top: UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        var c = (scenes.first { $0.activationState == .foregroundActive } ?? scenes.first)?.windows.first { $0.isKeyWindow }?.rootViewController
        while let next = c?.presentedViewController, !next.isBeingDismissed { c = next }
        return c
    }

    /// The answer is the number of the button, and what was typed. Without a screen to ask on, it's the first button, which always declines.
    static func question(_ title: String, _ text: String, _ buttons: [String], fields: [(hint: String, value: String, secret: Bool)] = []) async -> (Int, [String]) {
        guard let top else { return (0, []) }
        return await withCheckedContinuation { done in
            let a = UIAlertController(title: title, message: text.isEmpty ? nil : text, preferredStyle: .alert)
            for f in fields {
                a.addTextField { t in
                    t.placeholder = f.hint
                    t.text = f.value
                    t.isSecureTextEntry = f.secret
                }
            }
            for (i, b) in buttons.enumerated() {
                a.addAction(UIAlertAction(title: b, style: i == 0 && buttons.count > 1 ? .cancel : .default) { [unowned a] _ in
                    done.resume(returning: (i, a.textFields?.map { $0.text ?? "" } ?? []))
                })
            }
            top.present(a, animated: true)
        }
    }

    static func say(_ title: String, _ text: String) async { _ = await question(title, text, ["OK"]) }

    static func share(_ items: [Any]) {
        guard let top else { return }
        let c = UIActivityViewController(activityItems: items, applicationActivities: nil)
        c.popoverPresentationController?.sourceView = top.view
        c.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.maxY - 60, width: 1, height: 1)
        top.present(c, animated: true)
    }
}
