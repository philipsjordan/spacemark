import AppKit
import SpacemarkAssets
import WebKit

/// Formatted mode for one document. The editor itself lives in the app's single shared editor page (EditorHost):
/// each document gets its own pane there, and the page moves into whichever tab's window is in front.
/// The front matter is kept aside and put back unchanged; the editor only ever sees the body.
final class RichEditorController: NSViewController {
    /// Called when the tab becomes edited (true) or is undone back to how it was saved (false).
    var onEdited: ((Bool) -> Void)?
    /// Called once the editor has its content, so a new tab can be revealed fully drawn.
    var onReady: (() -> Void)?

    let id = UUID().uuidString
    private var frontMatter = ""
    private var keyObserver: NSObjectProtocol?

    var webView: WKWebView { EditorHost.shared.webView }

    override func loadView() {
        view = NSView()
    }

    deinit {
        if let keyObserver { NotificationCenter.default.removeObserver(keyObserver) }
        EditorHost.shared.destroy(id: id)
    }

    /// Shows `markdown` in this document's pane.
    func load(markdown: String, options: RenderOptions) {
        let (fm, body) = FrontMatter.split(markdown)
        frontMatter = fm
        EditorHost.shared.register(self)
        EditorHost.shared.apply(options)
        EditorHost.shared.load(id: id, body: body, propsHTML: FrontMatter.card(fm))
    }

    /// Theme, typeface and toolbar position change in place, for every pane at once.
    func apply(_ options: RenderOptions) {
        EditorHost.shared.apply(options)
    }

    /// Puts the shared editor page in this view and shows this document's pane.
    func attach() {
        guard view.window != nil else { return }
        EditorHost.shared.attach(to: view, id: id)
    }

    func focus() {
        attach()
        view.window?.makeFirstResponder(webView)
        EditorHost.shared.call("window.spacemark.focus()")
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        attach()
        // This tab came back to the front: take the editor page back
        if keyObserver == nil {
            keyObserver = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] note in
                guard let self, (note.object as? NSWindow) === view.window, view.superview != nil else { return }
                attach()
            }
        }
    }

    /// The full markdown as it is now (before saving, closing or switching mode), or nil while it's still the text
    /// it was loaded with. Blocks you didn't touch keep their original text; only edited ones are written fresh.
    func flush(then completion: @escaping (String?) -> Void) {
        guard EditorHost.shared.isReady else { completion(nil); return }
        EditorHost.shared.webView.evaluateJavaScript("window.spacemark.flush(\(EditorHost.shared.json(id)))") { [weak self] result, _ in
            guard let self, let md = result as? String else { completion(nil); return }
            completion(frontMatter + md)
        }
    }

    /// The last flushed text was saved: undoing back to it now counts as unedited.
    func markSaved() {
        EditorHost.shared.call("window.spacemark.saved(\(EditorHost.shared.json(id)))")
    }

    func handle(_ type: String, _ body: [String: Any]) {
        switch type {
        case "change":
            onEdited?(true)
        case "revert":
            onEdited?(false)
        case "ready":
            onReady?()
            onReady = nil
        default:
            break
        }
    }

    // MARK: Zoom (View menu)

    @objc func zoomIn(_ sender: Any?) { webView.pageZoom = min(webView.pageZoom + 0.1, 3) }
    @objc func zoomOut(_ sender: Any?) { webView.pageZoom = max(webView.pageZoom - 0.1, 0.5) }
    @objc func actualSize(_ sender: Any?) { webView.pageZoom = 1 }
}

/// The one editor page for the whole app: one web process however many tabs are open.
final class EditorHost: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    static let shared = EditorHost()

    let webView: EditorWebView
    private var isBooted = false
    var isReady: Bool { isBooted }
    private var queue: [String] = []
    private var documents: [String: WeakDocument] = [:]
    private var options: RenderOptions?

    private struct WeakDocument { weak var controller: RichEditorController? }

    override init() {
        let config = WKWebViewConfiguration()
        webView = EditorWebView(frame: NSRect(x: 0, y: 0, width: 820, height: 900), configuration: config)
        super.init()
        config.userContentController.add(WeakHandler(self), name: "spacemark")
        webView.setValue(false, forKey: "drawsBackground") // the page paints its own light/dark background
        webView.navigationDelegate = self
        webView.autoresizingMask = [.width, .height]
        let options = ViewerPrefs.shared.renderOptions
        self.options = options
        webView.loadHTMLString(EditorPage.html(options: options, script: Self.script), baseURL: nil)
    }

    func register(_ controller: RichEditorController) {
        documents[controller.id] = WeakDocument(controller: controller)
    }

    /// Runs JavaScript once the page is ready; calls made before then wait in order.
    func call(_ js: String) {
        if isBooted { webView.evaluateJavaScript(js) } else { queue.append(js) }
    }

    func load(id: String, body: String, propsHTML: String) {
        call("window.spacemark.load(\(json(id)), \(json(body)), \(json(propsHTML)))")
    }

    func destroy(id: String) {
        documents[id] = nil
        call("window.spacemark.destroy(\(json(id)))")
    }

    func apply(_ new: RenderOptions) {
        guard new != options else { return }
        options = new
        call("""
            document.documentElement.dataset.theme = '\(new.theme.rawValue)';
            document.documentElement.dataset.font = '\(new.typeface.rawValue)';
            window.spacemark.setBar('\(new.toolbar.rawValue)');
            """)
    }

    func attach(to container: NSView, id: String) {
        if webView.superview !== container {
            webView.removeFromSuperview()
            webView.frame = container.bounds
            container.addSubview(webView)
        }
        call("window.spacemark.show(\(json(id)))")
    }

    func json(_ value: String) -> String {
        String(data: (try? JSONEncoder().encode(value)) ?? Data(), encoding: .utf8) ?? "\"\""
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        switch type {
        case "boot":
            isBooted = true
            queue.forEach { webView.evaluateJavaScript($0) }
            queue.removeAll()
        case "open":
            // ⌘-click or ↗ on a link: web and mail addresses go to their apps; nothing else is opened
            if let raw = body["url"] as? String, let url = URL(string: raw),
               let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) {
                NSWorkspace.shared.open(url)
            }
        case "clipboard":
            // The link field asks what's on the clipboard, to prefill an address
            call("window.spacemark.clipboard(\(json(NSPasteboard.general.string(forType: .string) ?? "")))")
        default:
            if let id = body["id"] as? String { documents[id]?.controller?.handle(type, body) }
        }
    }

    // The page never navigates away: links open in the browser, dropped files are ignored.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if action.navigationType == .other, action.request.url?.scheme == "about" {
            decisionHandler(.allow) // our own loadHTMLString
        } else {
            if action.navigationType == .linkActivated, let url = action.request.url { NSWorkspace.shared.open(url) }
            decisionHandler(.cancel)
        }
    }

    /// The editor script, bundled from Editor/ into the app.
    private static let script: String = {
        guard let url = Bundle.main.url(forResource: "editor", withExtension: "js"),
              let js = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return js
    }()
}

/// Routes Edit ▸ Undo/Redo to the open tab's editor history.
final class EditorWebView: WKWebView {
    @objc func undo(_ sender: Any?) { evaluateJavaScript("window.spacemark && window.spacemark.undo()") }
    @objc func redo(_ sender: Any?) { evaluateJavaScript("window.spacemark && window.spacemark.redo()") }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(undo(_:)) || item.action == #selector(redo(_:)) { return true }
        return super.validateUserInterfaceItem(item)
    }
}

/// WKUserContentController keeps its handlers alive; this avoids a retain cycle.
private final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}
