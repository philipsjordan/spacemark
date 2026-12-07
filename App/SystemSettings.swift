import AppKit
import ServiceManagement
import UniformTypeIdentifiers

/// "Open at login" through the modern login-item API (shows up in System Settings → Login Items).
enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }
    static var needsApproval: Bool { SMAppService.mainApp.status == .requiresApproval }

    static func set(_ on: Bool) throws {
        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }
}

/// "Open Markdown files with Spacemark": the default app for double-click, not just Space.
enum DefaultApp {
    static let markdown = UTType("net.daringfireball.markdown") ?? .plainText
    private static let previousKey = "previousMarkdownApp"

    static var isSpacemark: Bool {
        NSWorkspace.shared.urlForApplication(toOpen: markdown)?.resolvingSymlinksInPath().path
            == Bundle.main.bundleURL.resolvingSymlinksInPath().path
    }

    static var currentAppName: String? {
        guard let url = NSWorkspace.shared.urlForApplication(toOpen: markdown) else { return nil }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    /// Makes Spacemark the default, remembering the old app so switching off can hand it back.
    static func set(_ on: Bool) async throws {
        let workspace = NSWorkspace.shared
        if on {
            if let current = workspace.urlForApplication(toOpen: markdown), current != Bundle.main.bundleURL {
                UserDefaults.standard.set(current.path, forKey: previousKey)
            }
            try await workspace.setDefaultApplication(at: Bundle.main.bundleURL, toOpen: markdown)
        } else {
            let previous = UserDefaults.standard.string(forKey: previousKey).map(URL.init(fileURLWithPath:))
            let fallback = workspace.urlForApplication(withBundleIdentifier: "com.apple.TextEdit")
            guard let target = previous ?? fallback else { return }
            try await workspace.setDefaultApplication(at: target, toOpen: markdown)
        }
    }
}
