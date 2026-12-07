import AppKit
import SpacemarkAssets
import SwiftUI

/// Formatted (rich text, like a word processor) or Markdown (the raw text). Both are editable.
enum DocumentMode: Int, CaseIterable { case formatted, markdown }

/// What the view header shows and does. The document fills it in.
final class HeaderModel: ObservableObject {
    @Published var mode: DocumentMode = .formatted { didSet { if mode != oldValue { onModeChange?(mode) } } }
    @Published var url: URL?
    var onModeChange: ((DocumentMode) -> Void)?

    func revealInFinder() {
        guard let url else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}

/// The document's view: the tab strip (which is also the title bar, with the mode toggle and … on its right)
/// above whichever editor is showing.
final class DocumentContentController: NSViewController {
    let rich = RichEditorController()
    let markdown = EditorController()
    let header = HeaderModel()
    private(set) var mode: DocumentMode = .formatted
    private let editorArea = NSView()

    let tabs = TabStripModel()
    /// The tab strip fills the title bar; the traffic lights sit on its left.
    static let tabStripHeight: CGFloat = 44 // 6pt above and below the 32pt tabs

    override func loadView() {
        view = NSView()
        let stripView = NSHostingView(rootView: TabStripView(model: tabs, leadingInset: 84, trailing: AnyView(ViewActions(model: header))))
        stripView.safeAreaRegions = [] // the strip *is* the title bar: no inset for it, level with the traffic lights
        for v in [stripView, editorArea] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false }
        view.addSubview(editorArea)
        view.addSubview(stripView)
        NSLayoutConstraint.activate([
            stripView.topAnchor.constraint(equalTo: view.topAnchor),
            stripView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stripView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stripView.heightAnchor.constraint(equalToConstant: Self.tabStripHeight),
            editorArea.topAnchor.constraint(equalTo: stripView.bottomAnchor),
            editorArea.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            editorArea.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            editorArea.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        show(rich)
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        tabs.window = view.window
        tabs.refresh()
    }

    func setMode(_ newMode: DocumentMode) {
        guard newMode != mode else { return }
        mode = newMode
        switch newMode {
        case .formatted: show(rich); rich.focus()
        case .markdown: show(markdown); markdown.focus()
        }
        if header.mode != newMode { header.mode = newMode }
    }

    /// A short note at the bottom of the page, systm's toast card; gone after a few seconds.
    func showToast(_ title: String, detail: String) {
        let toast = NSHostingView(rootView: ToastView(title: title, detail: detail))
        toast.translatesAutoresizingMaskIntoConstraints = false
        toast.alphaValue = 0
        view.addSubview(toast)
        NSLayoutConstraint.activate([
            toast.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            toast.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -20),
        ])
        NSAnimationContext.runAnimationGroup { $0.duration = 0.3; toast.animator().alphaValue = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.5) {
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.3; toast.animator().alphaValue = 0 }, completionHandler: { toast.removeFromSuperview() })
        }
    }

    private func show(_ child: NSViewController) {
        children.forEach { $0.view.removeFromSuperview(); $0.removeFromParent() }
        addChild(child)
        child.view.frame = editorArea.bounds
        child.view.autoresizingMask = [.width, .height]
        editorArea.addSubview(child.view)
    }
}

/// systm's toast card: a small dot, a title and a faint line under it.
private struct ToastView: View {
    let title: String
    let detail: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 12) {
            Circle().fill(Color(red: 0.86, green: 0.6, blue: 0.1)).frame(width: 8, height: 8).frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.custom("Geist", size: 13).weight(.medium)).foregroundStyle(SystmColors.fg(scheme))
                Text(detail).font(.custom("Geist", size: 12)).foregroundStyle(SystmColors.fgSubtle(scheme))
            }
            Spacer(minLength: 0)
        }
        .padding(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 16))
        .frame(width: 380)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(SystmColors.overlay(scheme)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(SystmColors.hairline(scheme), lineWidth: 1))
        .shadow(color: .black.opacity(scheme == .dark ? 0.45 : 0.08), radius: 8, y: 4)
        .padding(16)
    }
}

// MARK: The header

/// The two quiet icons at the right end of the tab strip: switch Formatted ↔ Markdown, and the … options menu.
struct ViewActions: View {
    @ObservedObject var model: HeaderModel
    @State private var moreAnchor: NSView?

    var body: some View {
        HStack(spacing: 4) {
            SystmIconButton(
                icon: model.mode == .formatted ? .moji(MojiIcons.hash) : .moji(MojiIcons.fileText),
                label: model.mode == .formatted ? "Show markdown (⌘/)" : "Show formatted (⌘/)"
            ) {
                model.mode = model.mode == .formatted ? .markdown : .formatted
            }
            SystmIconButton(icon: .moji(MojiIcons.moreHorizontal), label: "Options") {
                if let moreAnchor { OptionsMenu.show(below: moreAnchor, model: model) }
            }
            .background(AnchorView(view: $moreAnchor))
        }
    }
}

/// systm's ghost IconButton on the tab strip: 28pt, radius 8, a tray hover rectangle, pressed darker and a touch smaller.
struct SystmIconButton: View {
    let icon: NSImage?
    let label: String
    let action: () -> Void
    @State private var hovered = false
    @State private var pressed = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(pressed ? SystmColors.trayPressed(scheme) : hovered ? SystmColors.trayHover(scheme) : .clear)
            if let icon {
                Image(nsImage: icon).renderingMode(.template)
                    .foregroundStyle(hovered ? SystmColors.fg(scheme) : SystmColors.fgMuted(scheme))
            }
        }
        .frame(width: 28, height: 28)
        .scaleEffect(pressed ? 0.97 : 1)
        .animation(.timingCurve(0.2, 0, 0, 1, duration: 0.14), value: hovered)
        .animation(.timingCurve(0.2, 0, 0, 1, duration: 0.14), value: pressed)
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in pressed = true }
                .onEnded { _ in pressed = false; action() }
        )
        .help(label)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
    }
}

/// systm colour tokens for native views, light and dark.
enum SystmColors {
    static func fg(_ s: ColorScheme) -> Color { s == .dark ? Color(white: 0.93) : Color(white: 0.13) }
    static func fgMuted(_ s: ColorScheme) -> Color { s == .dark ? Color(white: 0.7) : Color(white: 0.4) }
    static func fgSubtle(_ s: ColorScheme) -> Color { s == .dark ? Color(white: 0.5) : Color(white: 0.55) }
    static func hover(_ s: ColorScheme) -> Color { s == .dark ? .white.opacity(0.07) : Color(white: 0.969) }
    static func pressed(_ s: ColorScheme) -> Color { s == .dark ? .white.opacity(0.11) : Color(white: 0.93) }
    /// On the grey tab strip the light hover moves a step up the scale, like systm's Banner (neutral-4 and -5)
    static func trayHover(_ s: ColorScheme) -> Color { s == .dark ? hover(s) : Color(white: 0.9163) } // #EAEAEA
    static func trayPressed(_ s: ColorScheme) -> Color { s == .dark ? pressed(s) : Color(white: 0.8904) } // #E3E3E3
    static func overlay(_ s: ColorScheme) -> Color { s == .dark ? Color(white: 0.17) : .white }
    static func secondary(_ s: ColorScheme) -> Color { s == .dark ? Color(white: 0.105) : Color(white: 0.969) } // bg-secondary
    static func surface(_ s: ColorScheme) -> Color { s == .dark ? Color(white: 0.155) : .white } // bg-surface
    static func edge(_ s: ColorScheme) -> Color { s == .dark ? Color(white: 0.25) : Color(white: 0.865) } // border-default
    static func hairline(_ s: ColorScheme) -> Color { s == .dark ? .white.opacity(0.08) : .black.opacity(0.07) }
}

/// Hands the button's NSView to SwiftUI, so the menu can open right below it.
private struct AnchorView: NSViewRepresentable {
    @Binding var view: NSView?
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { view = v }
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

// MARK: The … menu: systm Menu on the Popover card, in a floating panel

enum OptionsMenu {
    private static var panel: NSPanel?
    private static var monitors: [Any] = []
    private static var observers: [NSObjectProtocol] = []

    static func show(below anchor: NSView, model: HeaderModel) {
        close()
        guard let window = anchor.window else { return }
        let hosting = NSHostingView(rootView: OptionsMenuView(model: model, close: close))
        let size = hosting.fittingSize
        let anchorRect = window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let origin = NSPoint(x: anchorRect.maxX - size.width + 6, y: anchorRect.minY - size.height - 2)

        let panel = NSPanel(contentRect: NSRect(origin: origin, size: size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.appearance = window.effectiveAppearance
        panel.contentView = hosting
        window.addChildWindow(panel, ordered: .above)
        panel.orderFront(nil)
        self.panel = panel

        // Close on a click elsewhere, Escape, or when the window loses focus
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { event in
            if event.window !== panel { close() }
            return event
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { event in
            if event.keyCode == 53 { close(); return nil } // Escape
            return event
        }) { monitors.append(m) }
        observers.append(NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { _ in close() })
    }

    static func close() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        if let panel {
            panel.parent?.removeChildWindow(panel)
            panel.orderOut(nil)
        }
        panel = nil
    }
}

private struct OptionsMenuView: View {
    @ObservedObject var model: HeaderModel
    let close: () -> Void
    @State private var typeface = ViewerPrefs.shared.typeface
    @State private var theme = ViewerPrefs.shared.theme
    @State private var toolbar = ViewerPrefs.shared.toolbar
    @Environment(\.colorScheme) private var scheme

    // One hover pill for the whole menu (systm): fades in where it starts, glides between rows, darkens when pressed
    @State private var frames: [String: CGRect] = [:]
    @State private var hoverRect: CGRect = .zero
    @State private var hoverShown = false
    @State private var pressed = false
    private let glide = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.22)
    private let fade = Animation.timingCurve(0.2, 0, 0, 1, duration: 0.16)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            label("Typeface")
            row("sans", "Sans", detail: "Geist", checked: typeface == .sans) { set(typeface: .sans) }
            row("serif", "Serif", detail: "Geist Serif", checked: typeface == .serif) { set(typeface: .serif) }
            separator
            label("Appearance")
            row("system", "System", checked: theme == .auto) { set(theme: .auto) }
            row("light", "Light", checked: theme == .light) { set(theme: .light) }
            row("dark", "Dark", checked: theme == .dark) { set(theme: .dark) }
            separator
            label("Toolbar")
            row("bottom", "Bottom", checked: toolbar == .bottom) { toolbar = .bottom; ViewerPrefs.shared.toolbar = .bottom }
            row("left", "Left", detail: "Vertical", checked: toolbar == .left) { toolbar = .left; ViewerPrefs.shared.toolbar = .left }
            if model.url != nil {
                separator
                row("finder", "Show in Finder", checked: false) { close(); model.revealInFinder() }
            }
        }
        .coordinateSpace(name: "menu")
        .onPreferenceChange(MenuRowFrames.self) { frames = $0 }
        .background(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(pressed ? SystmColors.pressed(scheme) : SystmColors.hover(scheme))
                .frame(width: hoverRect.width, height: hoverRect.height)
                .scaleEffect(pressed ? 0.99 : (hoverShown ? 1 : 0.98))
                .opacity(hoverShown ? 1 : 0)
                .offset(x: hoverRect.minX, y: hoverRect.minY)
                .animation(.easeOut(duration: 0.12), value: pressed)
        }
        .onHover { inside in if !inside { withAnimation(fade) { hoverShown = false } } }
        .padding(4)
        .frame(width: 220)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(SystmColors.overlay(scheme)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(SystmColors.hairline(scheme), lineWidth: 1))
        .shadow(color: .black.opacity(scheme == .dark ? 0.3 : 0.04), radius: 1, y: 1)
        .shadow(color: .black.opacity(scheme == .dark ? 0.45 : 0.08), radius: 8, y: 6)
        .padding(EdgeInsets(top: 4, leading: 12, bottom: 20, trailing: 12)) // room for the shadow
        .font(.custom("Geist", size: 13))
    }

    private func enter(_ id: String) {
        guard let rect = frames[id] else { return }
        if hoverShown {
            withAnimation(glide) { hoverRect = rect } // slide from the last row
        } else {
            hoverRect = rect // appear in place rather than sliding from the last spot
            withAnimation(fade) { hoverShown = true }
        }
    }

    private func set(typeface new: RenderOptions.Typeface) { typeface = new; ViewerPrefs.shared.typeface = new }
    private func set(theme new: RenderOptions.Theme) { theme = new; ViewerPrefs.shared.theme = new }

    // Group label: small and faint, lined up with the row text
    private func label(_ text: String) -> some View {
        Text(text)
            .font(.custom("Geist", size: 12).weight(.medium))
            .foregroundStyle(SystmColors.fgSubtle(scheme))
            .padding(EdgeInsets(top: 8, leading: 8, bottom: 4, trailing: 8))
    }

    // Separator: a hairline across the card's inner width, 4px above and below
    private var separator: some View {
        Rectangle().fill(SystmColors.hairline(scheme)).frame(height: 1).padding(.vertical, 4).padding(.horizontal, -4)
    }

    /// A 36pt systm menu row: 8pt around 13/20 text, a check on the current choice.
    private func row(_ id: String, _ title: String, detail: String? = nil, keys: String? = nil,
                     checked: Bool, action: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Text(title).foregroundStyle(SystmColors.fg(scheme))
            if let detail { Text(detail).foregroundStyle(SystmColors.fgSubtle(scheme)) }
            Spacer(minLength: 8)
            // Keys: plain faint letters, like systm's menu
            if let keys, !checked {
                Text(keys).font(.custom("Geist", size: 12)).foregroundStyle(SystmColors.fgSubtle(scheme))
            }
            if checked, let check = NSImage.moji(MojiIcons.check) {
                Image(nsImage: check).renderingMode(.template).foregroundStyle(SystmColors.fg(scheme))
            }
        }
        .frame(height: 20)
        .padding(8)
        .contentShape(Rectangle())
        .background(GeometryReader { geo in
            Color.clear.preference(key: MenuRowFrames.self, value: [id: geo.frame(in: .named("menu"))])
        })
        .onContinuousHover { phase in if case .active = phase { enter(id) } }
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in if !pressed { pressed = true } }
                .onEnded { _ in pressed = false; action() }
        )
    }
}

private struct MenuRowFrames: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}
