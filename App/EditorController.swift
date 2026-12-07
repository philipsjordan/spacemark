import AppKit

/// Edit mode: the raw markdown in a native text view, highlighted as you type.
final class EditorController: NSViewController, NSTextViewDelegate {
    var onChange: ((String) -> Void)?

    private let scrollView: NSScrollView = {
        let scroll = NSScrollView()
        let tv = MarkdownTextView(frame: .zero)
        tv.minSize = .zero
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.textContainer?.lineFragmentPadding = 0 // text starts exactly on the column edge, like the header
        tv.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        scroll.documentView = tv
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        return scroll
    }()
    var textView: NSTextView { scrollView.documentView as! NSTextView }
    private var highlightWork: DispatchWorkItem?
    /// What changed since the last colouring pass, so only those lines get coloured again.
    private var pendingEdit: NSRange?
    /// Bumped when a new chunked pass starts, so an older one stops.
    private var chunkPass = 0
    /// Above this size, colouring the whole text at once would stall the window; it's done in chunks instead.
    private static let chunkThreshold = 150_000
    /// The text view's own undo history. The document decides "edited" by comparing text with the file on disk,
    /// so loading text in here never marks the file as changed.
    private let undo = UndoManager()

    /// The same page colour as the read view: white, or systm's near-black in dark mode.
    static let paper = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.067, green: 0.067, blue: 0.067, alpha: 1)
            : .white
    }

    override func loadView() {
        let tv = textView
        tv.delegate = self
        tv.isRichText = false
        tv.allowsUndo = true
        tv.usesFindBar = true
        tv.isIncrementalSearchingEnabled = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isContinuousSpellCheckingEnabled = false
        tv.smartInsertDeleteEnabled = false
        tv.drawsBackground = true
        tv.backgroundColor = Self.paper
        tv.typingAttributes = MarkdownHighlighter.baseAttributes
        tv.textContainerInset = NSSize(width: 32, height: 32)
        scrollView.drawsBackground = true
        scrollView.backgroundColor = Self.paper
        view = scrollView
    }

    /// Keeps lines at a reading width in wide windows, like the read view.
    override func viewDidLayout() {
        super.viewDidLayout()
        let width = scrollView.contentSize.width
        let side = max(32, (width - 656) / 2) // the same 656pt text column as Formatted and the header
        if textView.textContainerInset.width != side {
            textView.textContainerInset = NSSize(width: side, height: 32)
        }
    }

    func setText(_ text: String) {
        guard textView.string != text else { return }
        let selection = textView.selectedRanges
        textView.string = text
        if let storage = textView.textStorage { colourAll(storage) }
        let length = (text as NSString).length
        textView.selectedRanges = selection.map {
            let r = $0.rangeValue
            return NSValue(range: NSRange(location: min(r.location, length), length: 0))
        }
    }

    func focus() {
        view.window?.makeFirstResponder(textView)
    }

    func undoManager(for view: NSTextView) -> UndoManager? { undo }

    func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString text: String?) -> Bool {
        let edited = NSRange(location: range.location, length: (text as NSString?)?.length ?? 0)
        pendingEdit = pendingEdit.map { NSUnionRange($0, edited) } ?? edited
        return true
    }

    func textDidChange(_ notification: Notification) {
        onChange?(textView.string)
        // Re-colour just after typing pauses: only the edited lines, unless a code fence or front matter changed
        highlightWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, let storage = self.textView.textStorage else { return }
            let selection = self.textView.selectedRanges
            let edit = self.pendingEdit
            self.pendingEdit = nil
            if let lines = Self.editedLines(edit, in: storage) {
                MarkdownHighlighter.highlight(storage, in: lines)
            } else {
                self.colourAll(storage)
            }
            self.textView.selectedRanges = selection
            self.textView.typingAttributes = MarkdownHighlighter.baseAttributes
        }
        highlightWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work)
    }

    /// The lines an edit touched, or nil when the whole text needs colouring again (small texts, fences, front matter).
    private static func editedLines(_ edit: NSRange?, in storage: NSTextStorage) -> NSRange? {
        let text = storage.string as NSString
        guard let edit, text.length > 20_000 else { return nil } // small texts: the whole pass is quick anyway
        let start = min(max(edit.location - 1, 0), text.length)
        let lines = text.lineRange(for: NSRange(location: start, length: min(edit.length + 2, text.length - start)))
        let changed = text.substring(with: lines)
        if changed.contains("```") || changed.contains("~~~") { return nil }
        if text.hasPrefix("---"), lines.location < 2_000 { return nil }
        return lines
    }

    /// Colours the whole text: at once when it's small, else the first screen now and the rest in chunks,
    /// so a big file opens straight away and the window never stalls.
    private func colourAll(_ storage: NSTextStorage) {
        chunkPass += 1
        guard storage.length > Self.chunkThreshold else {
            MarkdownHighlighter.highlight(storage)
            return
        }
        let pass = chunkPass
        var location = 0
        func step() {
            guard pass == chunkPass, location < storage.length else { return }
            let text = storage.string as NSString
            let end = min(location + 40_000, text.length)
            let range = text.lineRange(for: NSRange(location: location, length: end - location))
            MarkdownHighlighter.highlight(storage, in: range)
            location = NSMaxRange(range)
            if location < storage.length { DispatchQueue.main.async(execute: step) }
        }
        step()
    }
}

/// The Markdown editor's text view: the usual formatting shortcuts wrap the selection in markdown marks,
/// and pressing one again on already-wrapped text unwraps it (like Obsidian and iA Writer).
final class MarkdownTextView: NSTextView {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        switch (flags, key) {
        case ([.command], "b"): wrap("**")
        case ([.command], "i"): wrap("*")
        case ([.command], "u"): wrap("<u>", "</u>")
        case ([.command, .shift], "x"): wrap("~~")
        case ([.command, .shift], "h"): wrap("==")
        case ([.command], "e"): wrap("`")
        case ([.command], "k"): link()
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }

    private func replace(_ range: NSRange, with text: String, select: NSRange) {
        guard shouldChangeText(in: range, replacementString: text) else { return }
        textStorage?.replaceCharacters(in: range, with: text)
        didChangeText()
        setSelectedRange(select)
    }

    private func wrap(_ open: String, _ close: String? = nil) {
        let close = close ?? open
        let ns = string as NSString
        let sel = selectedRange()
        let o = (open as NSString).length, c = (close as NSString).length
        // Already wrapped just outside the selection: unwrap
        if sel.location >= o, NSMaxRange(sel) + c <= ns.length,
           ns.substring(with: NSRange(location: sel.location - o, length: o)) == open,
           ns.substring(with: NSRange(location: NSMaxRange(sel), length: c)) == close {
            let outer = NSRange(location: sel.location - o, length: sel.length + o + c)
            replace(outer, with: ns.substring(with: sel), select: NSRange(location: sel.location - o, length: sel.length))
            return
        }
        let inner = ns.substring(with: sel)
        replace(sel, with: open + inner + close, select: NSRange(location: sel.location + o, length: sel.length))
    }

    private func link() {
        let ns = string as NSString
        let sel = selectedRange()
        let label = ns.substring(with: sel)
        let text = "[\(label)](url)"
        // Select "url" so pasting a link replaces it straight away
        let urlStart = sel.location + 1 + (label as NSString).length + 2
        replace(sel, with: text, select: NSRange(location: urlStart, length: 3))
    }
}
