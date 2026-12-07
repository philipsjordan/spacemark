import AppKit
import SpacemarkAssets

/// A Markdown document, editable in two modes: Formatted (rich text) and Markdown (raw source).
/// Classic Mac saving: edits mark the window, ⌘S saves, closing asks to save or discard.
final class MarkdownDocument: NSDocument {
    private(set) var text = ""
    private var content: DocumentContentController? { windowControllers.first?.contentViewController as? DocumentContentController }
    private var prefsObserver: NSObjectProtocol?
    private var titleBarObservers: [NSObjectProtocol] = []

    /// The text as it is on disk, so undoing every edit returns the window to "saved".
    private var savedText = ""
    /// The text the rich editor last showed, and the text it started from (to restore it exactly on full undo).
    private var richText: String?
    private var richStartText = ""
    /// A new tab next to others stays hidden until its page is drawn (see makeWindowControllers).
    private var awaitingReveal = false

    override class var autosavesInPlace: Bool { false }

    /// Above this size (characters) a file opens as Markdown: the Formatted editor needs ~2s at 640 KB, ~30s at 2.6 MB.
    static let largeFile = 400_000
    private var isLarge: Bool { text.utf16.count > Self.largeFile }

    deinit {
        if let prefsObserver { NotificationCenter.default.removeObserver(prefsObserver) }
        titleBarObservers.forEach(NotificationCenter.default.removeObserver)
    }

    // MARK: Reading and writing

    override func read(from data: Data, ofType typeName: String) throws {
        text = String(decoding: data, as: UTF8.self)
        savedText = text
        if content != nil { refreshViews() }
    }

    override func data(ofType typeName: String) throws -> Data {
        Data(text.utf8)
    }

    override func save(to url: URL, ofType typeName: String, for saveOperation: NSDocument.SaveOperationType,
                       completionHandler: @escaping (Error?) -> Void) {
        // The Formatted editor writes its markdown only when asked: collect it before writing
        flushEditor { [weak self] flushed in
            guard let self else { return }
            let snapshot = text
            superSave(to: url, ofType: typeName, for: saveOperation) { [weak self] (error: Error?) in
                if error == nil, saveOperation != .saveToOperation {
                    self?.savedText = snapshot
                    if flushed { self?.content?.rich.markSaved() }
                }
                completionHandler(error)
            }
        }
    }

    private func superSave(to url: URL, ofType typeName: String, for operation: NSDocument.SaveOperationType,
                           completionHandler: @escaping (Error?) -> Void) {
        super.save(to: url, ofType: typeName, for: operation, completionHandler: completionHandler)
    }

    // Same before the "save changes?" question when closing: an edit typed a moment ago must count
    override func canClose(withDelegate delegate: Any, shouldClose shouldCloseSelector: Selector?,
                           contextInfo: UnsafeMutableRawPointer?) {
        flushEditor { [weak self] _ in
            self?.superCanClose(withDelegate: delegate, shouldClose: shouldCloseSelector, contextInfo: contextInfo)
        }
    }

    private func superCanClose(withDelegate delegate: Any, shouldClose selector: Selector?, contextInfo: UnsafeMutableRawPointer?) {
        super.canClose(withDelegate: delegate, shouldClose: selector, contextInfo: contextInfo)
    }

    /// Brings `text` up to date with the Formatted editor; calls back with whether it did.
    private func flushEditor(then completion: @escaping (Bool) -> Void) {
        guard let content, content.mode == .formatted, richText != nil else { completion(false); return }
        content.rich.flush { [weak self] markdown in
            guard let self else { return }
            text = markdown ?? richStartText // nil: still the text it was loaded with, kept exactly
            richText = text
            updateChangeCount(text == savedText ? .changeCleared : .changeDone)
            completion(true)
        }
    }

    // MARK: Window

    override func makeWindowControllers() {
        let controller = DocumentContentController()
        let window = NSWindow(contentViewController: controller)
        // The tab strip is the title bar: content runs under it, the native title is hidden
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isRestorable = false // never reopen old files at login
        window.tabbingMode = .disallowed // Spacemark draws its own tabs
        window.animationBehavior = .none // switching tabs swaps windows; no open/close animation
        window.minSize = ViewerPrefs.shared.minimumWindowSize
        window.appearance = ViewerPrefs.shared.appearance
        controller.header.onModeChange = { [weak self] mode in self?.setMode(mode) }

        let windowController = NSWindowController(window: window)
        windowController.shouldCascadeWindows = true
        // Remember the size the reader picks; start at a comfortable reading width otherwise.
        if !window.setFrameUsingName("SpacemarkViewer") {
            window.setContentSize(NSSize(width: 820, height: 980))
            window.center()
        }
        windowController.windowFrameAutosaveName = "SpacemarkViewer"
        addWindowController(windowController)
        updateHeader()

        // Every file opens as a tab in Spacemark's one tab row (see Tabs). A tab added next to others loads out of
        // sight: its chip fades into the strip now, and the page crossfades in once it's drawn (at most 0.6s later).
        controller.tabs.window = window
        let joinsOthers = Tabs.hasOpenTab
        Tabs.add(window)
        titleBarObservers = TitleBar.keepApplied(to: window, height: DocumentContentController.tabStripHeight)
        if joinsOthers && !isLarge {
            window.layoutIfNeeded() // gives the editor its real size, so it can load before the window shows
            awaitingReveal = true
            let reveal = { [weak self, weak window] in
                guard let self, awaitingReveal, let window, Tabs.contains(window) else { return }
                awaitingReveal = false
                Tabs.select(window)
            }
            controller.rich.onReady = reveal
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: reveal)
        }

        controller.markdown.setText(text)
        controller.markdown.onChange = { [weak self] newText in
            guard let self, newText != text else { return }
            text = newText
            updateChangeCount(text == savedText ? .changeCleared : .changeDone) // edited = differs from the file on disk
        }
        controller.rich.onEdited = { [weak self] edited in
            guard let self else { return }
            if edited {
                updateChangeCount(.changeDone)
            } else {
                // Back to the last saved state (or the loaded text, before any save)
                updateChangeCount(richText == savedText || richStartText == savedText ? .changeCleared : .changeDone)
            }
        }
        prefsObserver = NotificationCenter.default.addObserver(forName: ViewerPrefs.didChange, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            windowControllers.first?.window?.appearance = ViewerPrefs.shared.appearance
            if let window = windowControllers.first?.window {
                window.minSize = ViewerPrefs.shared.minimumWindowSize
                // Grow a too-short window so the standing-up bar fits
                if window.frame.height < window.minSize.height {
                    var frame = window.frame
                    frame.origin.y -= window.minSize.height - frame.height
                    frame.size.height = window.minSize.height
                    window.setFrame(frame, display: true, animate: window.isVisible)
                }
            }
            content?.rich.apply(ViewerPrefs.shared.renderOptions)
        }
        if isLarge {
            // A big file opens as Markdown, straight away; Formatted loads only if you switch to it
            controller.header.mode = .markdown
            if joinsOthers { Tabs.select(window) }
            controller.showToast("Large file opened as Markdown", detail: "Formatted can take a while above 400 KB. Switch with ⌘/.")
        } else {
            loadRich()
            // `open -a Spacemark file.md --args -startMode markdown` opens straight into the raw text.
            if UserDefaults.standard.string(forKey: "startMode") == "markdown" { controller.header.mode = .markdown }
        }
    }

    // Tabs decides when a tab's window shows: a new tab next to others waits until its page is drawn;
    // opening a file that's already open brings its tab to the front
    override func showWindows() {
        guard let window = windowControllers.first?.window, Tabs.contains(window) else { return super.showWindows() }
        if awaitingReveal { return }
        Tabs.select(window)
    }

    // Show in Finder and the tab's name follow renames and Save As
    override var fileURL: URL? {
        didSet { DispatchQueue.main.async { [weak self] in self?.updateHeader() } }
    }

    private func updateHeader() {
        content?.header.url = fileURL
        Tabs.changed()
    }

    // The tab's unsaved dot follows every change, save and undo
    override func updateChangeCount(_ change: NSDocument.ChangeType) {
        super.updateChangeCount(change)
        Tabs.changed()
    }

    // MARK: Modes

    func setMode(_ mode: DocumentMode) {
        guard let content else { return }
        switch mode {
        case .formatted:
            if richText != text { loadRich() }
            content.setMode(mode)
        case .markdown:
            // Collect the Formatted editor's text first, then show it as Markdown
            flushEditor { [weak self] _ in
                guard let self, let content = self.content else { return }
                content.markdown.setText(text)
                content.setMode(mode)
            }
        }
    }

    @objc func showFormatted(_ sender: Any?) { setMode(.formatted) }
    @objc func showMarkdown(_ sender: Any?) { setMode(.markdown) }
    @objc func toggleMode(_ sender: Any?) { setMode(content?.mode == .markdown ? .formatted : .markdown) }

    private func loadRich() {
        richStartText = text
        richText = text
        content?.rich.load(markdown: text, options: ViewerPrefs.shared.renderOptions)
    }

    /// After the file changed underneath: bring both modes up to date.
    private func refreshViews() {
        guard let content else { return }
        content.markdown.setText(text)
        if content.mode == .formatted { loadRich() } else { richText = nil }
    }

    // Live reload: another app saved the file. Pick it up unless there are unsaved edits here.
    override func presentedItemDidChange() {
        DispatchQueue.main.async { [self] in
            guard !isDocumentEdited, let url = fileURL, let data = try? Data(contentsOf: url) else { return }
            let newText = String(decoding: data, as: UTF8.self)
            guard newText != text else { return }
            text = newText
            savedText = newText
            fileModificationDate = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            refreshViews()
        }
    }

    /// Prints what's on screen: the formatted page, or the raw text in Markdown mode.
    override func printOperation(withSettings printSettings: [NSPrintInfo.AttributeKey: Any]) throws -> NSPrintOperation {
        guard let content else { throw CocoaError(.featureUnsupported) }
        if content.mode == .markdown { return NSPrintOperation(view: content.markdown.textView, printInfo: printInfo) }
        content.rich.attach()
        return content.rich.webView.printOperation(with: printInfo)
    }
}
