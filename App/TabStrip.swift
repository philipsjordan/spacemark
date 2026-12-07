import AppKit
import SwiftUI

/// Spacemark's own tabs. Every tab is a document window; they all share one frame and only the open tab's window
/// is on screen. Switching tabs swaps which window shows. Saving and close prompts stay per document.
enum Tabs {
    static let changedNotification = Notification.Name("SpacemarkTabsChanged")
    private(set) static var windows: [NSWindow] = []
    private(set) static weak var selected: NSWindow?
    private static var observers: [NSObjectProtocol] = []
    /// Where the open tab's surface was in the strip you came from, so the new tab's strip can glide it over.
    static var lastIndicator: CGRect?
    /// The tab that was widened (the open one) in the window you came from, so the next window can start like it.
    static var lastWide: ObjectIdentifier?
    /// The tab you were on while another tab with unsaved changes came forward to ask about saving; you return to it.
    private static weak var returnTo: NSWindow?

    static func changed() {
        DispatchQueue.main.async { NotificationCenter.default.post(name: changedNotification, object: nil) }
    }

    /// A new document's window joins as the last tab. The first one shows right away; later ones are only added
    /// to the strip here and shown with `select` once their page is ready (see MarkdownDocument).
    static func add(_ window: NSWindow) {
        startObserving()
        guard !windows.contains(window) else { return }
        let isFirst = selected == nil
        if let current = selected { window.setFrame(current.frame, display: false) }
        windows.append(window) // new tabs go at the end, in the order they open
        if isFirst { select(window) } else { changed() }
    }

    static var hasOpenTab: Bool { selected != nil }
    static func contains(_ window: NSWindow) -> Bool { windows.contains(window) }

    /// Shows a tab. The new page crossfades in on top of the old one (140ms), then the old one is hidden.
    /// Window swaps are instant; the Formatted page fades its pane in (see editor.css), so there's no double fade.
    static func select(_ window: NSWindow, crossfade: Bool = false) {
        guard windows.contains(window) else { return }
        returnTo = nil // picking a tab yourself cancels any pending return
        let previous = selected
        selected = window
        let fades = crossfade && previous != nil && previous !== window && previous?.isVisible == true
        if let previous, previous !== window, previous.isVisible {
            window.setFrame(previous.frame, display: false)
        }
        window.animationBehavior = .none
        if fades { window.alphaValue = 0 }
        window.makeKeyAndOrderFront(nil)
        let hideOthers = {
            for other in windows where other !== window && other !== selected { other.orderOut(nil) }
        }
        if fades {
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.14
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0, 0, 1)
                window.animator().alphaValue = 1
            }, completionHandler: hideOthers)
        } else {
            window.alphaValue = 1
            DispatchQueue.main.async(execute: hideOthers)
        }
        changed()
    }

    /// Closing a tab. A tab without changes closes where it is; one with unsaved changes comes to the front
    /// first, so its "save changes?" sheet appears where you can see it.
    static func close(_ window: NSWindow) {
        let document = window.windowController?.document as? NSDocument
        if selected === window || document?.isDocumentEdited != true {
            if selected === window { window.performClose(nil) } else { window.close() }
        } else {
            let current = selected
            select(window)
            returnTo = current
            window.performClose(nil)
        }
    }

    static func next() { step(1) }
    static func previous() { step(-1) }

    private static func step(_ offset: Int) {
        guard let current = selected, let i = windows.firstIndex(of: current), windows.count > 1 else { return }
        select(windows[(i + offset + windows.count) % windows.count])
    }

    static func newTab() {
        NSDocumentController.shared.newDocument(nil)
    }

    private static func startObserving() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        // A window that closes leaves the tabs; its neighbour takes its place
        observers.append(center.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
            guard let window = note.object as? NSWindow, let i = windows.firstIndex(of: window) else { return }
            windows.remove(at: i)
            if selected === window, !windows.isEmpty {
                // Back to where you were if this tab only came forward to ask about saving; else its neighbour
                let neighbour = returnTo.flatMap { windows.contains($0) ? $0 : nil } ?? windows[min(i, windows.count - 1)]
                neighbour.setFrame(window.frame, display: false)
                selected = nil
                select(neighbour, crossfade: false) // the closing window is already going: no fade over the desktop
            }
            changed()
        })
        // Brought forward some other way (Window menu, ⌘`): make it the open tab
        observers.append(center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { note in
            guard let window = note.object as? NSWindow, windows.contains(window), selected !== window else { return }
            select(window)
        })
    }
}

final class TabStripModel: ObservableObject {
    struct Tab: Identifiable {
        let id: ObjectIdentifier
        let title: String
        let edited: Bool
        weak var window: NSWindow?
    }

    @Published var tabs: [Tab] = []
    @Published var selected: ObjectIdentifier?
    /// Goes up each time this window's tab comes to the front, so the open tab's surface can glide in.
    @Published var activation = 0
    weak var window: NSWindow? { didSet { refresh() } }
    private var observers: [NSObjectProtocol] = []

    init() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: Tabs.changedNotification, object: nil, queue: .main) { [weak self] _ in
            self?.refresh()
        })
        observers.append(center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] note in
            guard let self, (note.object as? NSWindow) === window else { return }
            refresh()
            activation += 1
        })
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    func refresh() {
        tabs = Tabs.windows.map { w in
            let document = w.windowController?.document as? NSDocument
            return Tab(id: ObjectIdentifier(w), title: document?.displayName ?? w.title,
                       edited: document?.isDocumentEdited ?? false, window: w)
        }
        selected = Tabs.selected.map(ObjectIdentifier.init)
    }

    func select(_ tab: Tab) { if let w = tab.window { Tabs.select(w) } }
    func close(_ tab: Tab) { if let w = tab.window { Tabs.close(w) } }
}

/// The strip: sits in the title bar after the traffic lights. Each tab is a systm Chip with the file's name;
/// the open one has the chip's surface, the others are quiet text with the grey glide on hover.
struct TabStripView: View {
    @ObservedObject var model: TabStripModel
    let leadingInset: CGFloat
    /// What sits at the right end of the strip (the mode toggle and the … menu)
    var trailing: AnyView = AnyView(EmptyView())
    @Environment(\.colorScheme) private var scheme

    @State private var frames: [String: CGRect] = [:]
    @State private var hoverRect: CGRect = .zero
    @State private var hoverShown = false
    @State private var hovered: String?
    /// Which tab is laid out wide while switching windows; nil means the open one.
    @State private var wide: ObjectIdentifier?
    @State private var indicator: CGRect?

    private static let plusID = "plus"
    private let glide = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.2) // systm-glide
    private let fade = Animation.timingCurve(0.2, 0, 0, 1, duration: 0.12)
    /// The open tab's surface and the tabs sliding into place: systm's indicator glide
    private let move = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.28)

    var body: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: leadingInset)
            GeometryReader { geo in
                let wideIndex = model.tabs.firstIndex { $0.id == (wide ?? model.selected) }
                let widths = Self.tabWidths(model.tabs.map(\.title), wide: wideIndex, available: geo.size.width - 32 - 6 - 12)
                HStack(spacing: 6) {
                    ForEach(Array(model.tabs.enumerated()), id: \.element.id) { i, tab in
                        chip(tab, width: widths[i])
                            .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    }
                    plus
                }
                .animation(move, value: model.tabs.map(\.id)) // closing or adding a tab: the others slide over
                .coordinateSpace(name: "tabs")
                .onPreferenceChange(TabFrames.self) { new in
                    frames = new
                    placeIndicator(animated: indicator != nil)
                }
                .background(alignment: .topLeading) { indicatorShape }
                .background(alignment: .topLeading) { glidePill }
                .onChange(of: model.selected) { placeIndicator(animated: true) }
                .onChange(of: model.activation) { glideInFromLastTab() }
                // Tabs slide under a still pointer when one closes or opens: drop the hover, it returns on the next move
                .onChange(of: model.tabs.map(\.id)) {
                    hovered = nil
                    withAnimation(fade) { hoverShown = false }
                }
                .onHover { inside in if !inside { hovered = nil; withAnimation(fade) { hoverShown = false } } }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
            trailing.padding(.trailing, 8) // the 28pt buttons get 8pt on top, bottom and right
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading) // chips centred, level with the traffic lights
        .background(WindowDragArea())
        .background(SystmColors.secondary(scheme))
        .overlay(alignment: .bottom) { Rectangle().fill(SystmColors.hairline(scheme)).frame(height: 1) }
    }

    // MARK: Pieces

    /// A tab: a 32pt systm chip with the file's name. On hover the × appears over the end of the name,
    /// which fades out underneath it; no space is kept for it (an unsaved dot does the same).
    private func chip(_ tab: TabStripModel.Tab, width: CGFloat) -> some View {
        let key = "\(tab.id.hashValue)"
        let isOn = tab.id == model.selected
        let isHovered = hovered == key
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        let endMark = isHovered || tab.edited
        return Text(tab.title)
            .lineLimit(1)
            .truncationMode(.middle)
            .frame(width: max(width - 24, 0), alignment: .leading) // the tab's width minus its 12pt padding
            .foregroundStyle(isOn || isHovered ? SystmColors.fg(scheme) : SystmColors.fgMuted(scheme))
            .font(.custom("Geist", size: 14).weight(.medium))
            .padding(.horizontal, 12)
            .frame(height: 32)
            // The name is fully hidden under the × (its last 28pt) and fades out over the 18pt before it
            .mask {
                HStack(spacing: 0) {
                    Rectangle()
                    if endMark {
                        LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 18)
                        Color.clear.frame(width: 28)
                    }
                }
            }
            .overlay(alignment: .trailing) {
                if isHovered, let icon = NSImage.moji(MojiIcons.close) {
                    CloseButton(icon: icon) { model.close(tab) }
                        .padding(.trailing, 4)
                        .transition(.opacity.animation(.timingCurve(0.2, 0, 0, 1, duration: 0.14)))
                } else if tab.edited {
                    Circle().fill(SystmColors.fgMuted(scheme)).frame(width: 7, height: 7).padding(.trailing, 12) // unsaved
                }
            }
            .contentShape(shape)
            .background(frameReader(key))
            .onContinuousHover { phase in if case .active = phase, hovered != key { enter(key, glides: !isOn) } }
            .onTapGesture { model.select(tab) }
            .help(tab.title)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }

    /// Tab widths: each fits its name between 112 and 192pt. The open tab (`wide`) may grow 25% more, to 240pt, but only
    /// as far as its name needs. When they don't all fit, the widest give way first (one shared cap), down to 72pt, and
    /// the names truncate; the open tab still gets up to 25% more than the others' cap if its name needs it.
    static func tabWidths(_ titles: [String], wide: Int?, available: CGFloat) -> [CGFloat] {
        let normal: CGFloat = 192, grow: CGFloat = 1.25
        let descriptor = NSFontDescriptor(fontAttributes: [.family: "Geist", .traits: [NSFontDescriptor.TraitKey.weight: NSFont.Weight.medium]])
        let font = NSFont(descriptor: descriptor, size: 14) ?? .systemFont(ofSize: 14, weight: .medium)
        let ideal = titles.enumerated().map { i, title -> CGFloat in
            let text = ceil((title as NSString).size(withAttributes: [.font: font]).width) + 2
            return min(max(text + 24, 112), i == wide ? normal * grow : normal)
        }
        let room = available - CGFloat(max(titles.count - 1, 0)) * 6
        guard ideal.reduce(0, +) > room, !ideal.isEmpty else { return ideal }
        let cap = sharedCap(ideal, room: room)
        guard let wide, ideal[wide] > cap else { return ideal.map { max(min($0, cap), 72) } }
        // The open tab takes up to 25% more than the cap; the others share what's left
        let open = min(ideal[wide], cap * grow)
        var others = ideal
        others.remove(at: wide)
        let othersCap = sharedCap(others, room: room - open)
        return ideal.indices.map { i in i == wide ? max(open, 72) : max(min(ideal[i], othersCap), 72) }
    }

    /// The cap c where sum(min(width, c)) == room.
    private static func sharedCap(_ widths: [CGFloat], room: CGFloat) -> CGFloat {
        guard widths.reduce(0, +) > room else { return .greatestFiniteMagnitude }
        var remaining = room
        var cap: CGFloat = 0
        let sorted = widths.sorted()
        for (i, w) in sorted.enumerated() {
            let share = remaining / CGFloat(sorted.count - i)
            if w <= share { remaining -= w } else { cap = share; break }
            cap = w
        }
        return cap
    }

    private var plus: some View {
        Group {
            if let icon = NSImage.moji(MojiIcons.plus) {
                Image(nsImage: icon).renderingMode(.template)
                    .foregroundStyle(hovered == Self.plusID ? SystmColors.fg(scheme) : SystmColors.fgMuted(scheme))
            }
        }
        .frame(width: 32, height: 32)
        .contentShape(Rectangle())
        .background(frameReader(Self.plusID))
        .onContinuousHover { phase in if case .active = phase, hovered != Self.plusID { enter(Self.plusID, glides: true) } }
        .onTapGesture { Tabs.newTab() }
        .help("New document (⌘T)")
    }

    /// The open tab: flat, like systm, the surface and a faint hairline. One shape that glides to whichever tab is open.
    @ViewBuilder private var indicatorShape: some View {
        if let indicator {
            let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
            shape.fill(SystmColors.surface(scheme))
                .overlay(shape.strokeBorder(SystmColors.hairline(scheme), lineWidth: 1))
                .frame(width: indicator.width, height: indicator.height)
                .offset(x: indicator.minX, y: indicator.minY)
        }
    }

    private var selectedRect: CGRect? { model.selected.flatMap { frames["\($0.hashValue)"] } }

    private func placeIndicator(animated: Bool) {
        guard let target = selectedRect, target != indicator else { return }
        if animated { withAnimation(move) { indicator = target } } else { indicator = target }
        if model.window?.isKeyWindow == true { Tabs.lastIndicator = target }
    }

    /// This tab just came to the front: start the surface where it was in the previous tab, then glide it here.
    private func glideInFromLastTab() {
        // Start laid out like the window you came from, then let this tab widen (if its name needs it)
        if let last = Tabs.lastWide, last != model.selected, model.tabs.contains(where: { $0.id == last }) {
            wide = last
            DispatchQueue.main.async { withAnimation(move) { wide = nil } }
        }
        Tabs.lastWide = model.selected
        guard let target = selectedRect else { return }
        if let last = Tabs.lastIndicator, last != target {
            indicator = last
            DispatchQueue.main.async { withAnimation(move) { indicator = target } }
        } else {
            indicator = target
        }
        Tabs.lastIndicator = target
    }

    /// Hover: one grey rectangle that glides between tabs (systm useGlide). The open tab has its own surface.
    private var glidePill: some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(SystmColors.trayHover(scheme))
            .frame(width: hoverRect.width, height: hoverRect.height)
            .offset(x: hoverRect.minX, y: hoverRect.minY)
            .opacity(hoverShown ? 1 : 0)
    }

    private func frameReader(_ key: String) -> some View {
        GeometryReader { geo in Color.clear.preference(key: TabFrames.self, value: [key: geo.frame(in: .named("tabs"))]) }
    }

    private func enter(_ key: String, glides: Bool) {
        hovered = key
        guard glides, let rect = frames[key] else {
            withAnimation(fade) { hoverShown = false } // over the open tab: its own surface is enough
            return
        }
        if hoverShown {
            withAnimation(glide) { hoverRect = rect }
        } else {
            hoverRect = rect // jump into place, then fade in
            withAnimation(fade) { hoverShown = true }
        }
    }
}

/// The tab's ×: a 24pt hit area with a 16pt cross, at 70% until hovered, then full on a soft tint of the ink.
private struct CloseButton: View {
    let icon: NSImage
    let action: () -> Void
    @State private var hovered = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Image(nsImage: icon).renderingMode(.template)
            .foregroundStyle(SystmColors.fg(scheme))
            .frame(width: 24, height: 24)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(hovered ? SystmColors.fg(scheme).opacity(0.12) : .clear))
            .opacity(hovered ? 1 : 0.7)
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
            .onTapGesture(perform: action)
            .help("Close tab (⌘W)")
    }
}

private struct TabFrames: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Empty strip space behaves like a title bar: drag to move the window, double-click to zoom or minimise.
private struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            if event.clickCount == 2 {
                switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
                case "Minimize": window.performMiniaturize(nil)
                case "None": break
                default: window.performZoom(nil)
                }
            } else {
                window.performDrag(with: event)
            }
        }
    }
}

/// A taller title bar for the tab strip: grows the title bar to `height` and centres the traffic lights in it,
/// so they sit level with the tabs. macOS resets this on some window changes, so it's applied again on those.
enum TitleBar {
    static func apply(to window: NSWindow, height: CGFloat) {
        guard !window.styleMask.contains(.fullScreen),
              let close = window.standardWindowButton(.closeButton),
              let titlebarView = close.superview, let container = titlebarView.superview else { return }
        container.frame = NSRect(x: 0, y: window.frame.height - height, width: window.frame.width, height: height)
        titlebarView.frame = container.bounds
        let buttons: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
        for (i, type) in buttons.enumerated() {
            guard let button = window.standardWindowButton(type) else { continue }
            button.setFrameOrigin(NSPoint(x: 16 + CGFloat(i) * 20, y: (height - button.frame.height) / 2))
        }
    }

    static func keepApplied(to window: NSWindow, height: CGFloat) -> [NSObjectProtocol] {
        apply(to: window, height: height)
        let names: [Notification.Name] = [NSWindow.didResizeNotification, NSWindow.didEndLiveResizeNotification,
                                          NSWindow.didExitFullScreenNotification, NSWindow.didBecomeKeyNotification,
                                          NSWindow.didChangeScreenNotification]
        return names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak window] _ in
                guard let window else { return }
                apply(to: window, height: height)
            }
        }
    }
}
