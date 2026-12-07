import AppKit
import SpacemarkAssets
import SwiftUI

@main
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private var setupWindow: NSWindow?
    private var openedDocumentAtLaunch = false
    private let launchedAtLogin: Bool = {
        // A login item is launched with an "open application" event flagged as such.
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              event.eventID == kAEOpenApplication,
              let prop = event.paramDescriptor(forKeyword: keyAEPropData)
        else { return false }
        return prop.enumCodeValue == keyAELaunchedAsLogInItem
    }()

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Spacemark draws its own tabs; windows join a tab group only when a document asks (see MarkdownDocument)
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApp.mainMenu = MainMenu.make()
        EditorFont.registerFonts()
        // At login, start hidden: no Dock icon and no window, just ready to open files instantly.
        NSApp.setActivationPolicy(launchedAtLogin ? .accessory : .regular)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NotificationCenter.default.addObserver(self, selector: #selector(windowWillClose(_:)),
                                               name: NSWindow.willCloseNotification, object: nil)
        // Files from Finder arrive just after launch; only show setup when nothing was opened.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in
            if !launchedAtLogin, !openedDocumentAtLaunch, NSDocumentController.shared.documents.isEmpty {
                showSetup(nil)
            }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        openedDocumentAtLaunch = true
        NSApp.setActivationPolicy(.regular)
        for url in urls {
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, _ in }
        }
        NSApp.activate()
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { false }

    /// Clicking the Dock icon with no windows open brings up the setup window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showSetup(nil) }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // With "Open at login" on, stay running in the background so the next file opens instantly.
        !LoginItem.isEnabled
    }

    @objc private func windowWillClose(_ note: Notification) {
        DispatchQueue.main.async {
            let visible = NSApp.windows.contains { $0.isVisible && $0.styleMask.contains(.titled) }
            if !visible, LoginItem.isEnabled { NSApp.setActivationPolicy(.accessory) }
        }
    }

    @objc func showNextTab(_ sender: Any?) { Tabs.next() }
    @objc func showPreviousTab(_ sender: Any?) { Tabs.previous() }

    /// New Tab (⌘T) and the strip's +: a new, untitled document in a new tab.
    @objc func newWindowForTab(_ sender: Any?) {
        NSDocumentController.shared.newDocument(sender)
    }

    // MARK: View ▸ Typeface and View ▸ Appearance

    @objc func setTypeface(_ sender: NSMenuItem) {
        ViewerPrefs.shared.typeface = sender.tag == 1 ? .serif : .sans
    }

    @objc func setAppearance(_ sender: NSMenuItem) {
        ViewerPrefs.shared.theme = [.auto, .light, .dark][sender.tag]
    }

    @objc func setToolbarPosition(_ sender: NSMenuItem) {
        ViewerPrefs.shared.toolbar = sender.tag == 1 ? .left : .bottom
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(setToolbarPosition(_:)) {
            item.state = (item.tag == 1) == (ViewerPrefs.shared.toolbar == .left) ? .on : .off
        }
        if item.action == #selector(setTypeface(_:)) {
            item.state = (item.tag == 1) == (ViewerPrefs.shared.typeface == .serif) ? .on : .off
        } else if item.action == #selector(setAppearance(_:)) {
            item.state = [RenderOptions.Theme.auto, .light, .dark][item.tag] == ViewerPrefs.shared.theme ? .on : .off
        }
        return true
    }

    @objc func showSetup(_ sender: Any?) {
        NSApp.setActivationPolicy(.regular)
        if setupWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SetupView()))
            window.title = "Spacemark"
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.tabbingMode = .disallowed // never a tab among the documents
            window.appearance = ViewerPrefs.shared.appearance
            window.center()
            setupWindow = window
            // Follows Appearance (System / Light / Dark) like the document windows
            NotificationCenter.default.addObserver(forName: ViewerPrefs.didChange, object: nil, queue: .main) { [weak window] _ in
                window?.appearance = ViewerPrefs.shared.appearance
            }
        }
        setupWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
}
