import AppKit
import SpacemarkAssets

/// Colours the markdown while you type: marks (#, **, `, >, -, [](…)) dimmed, the text they format
/// bold or linked, code and front matter muted. Fonts and colours are semantic, so light/dark just work.
enum MarkdownHighlighter {
    static let fontSize: CGFloat = 13
    static var font: NSFont { EditorFont.regular(fontSize) }
    static var boldFont: NSFont { EditorFont.bold(fontSize) }

    static let baseAttributes: [NSAttributedString.Key: Any] = {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 5
        return [.font: font, .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph]
    }()

    private static func regex(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines])
    }

    private static let heading = regex(#"^(\s{0,3}#{1,6})(\s.*)?$"#)
    private static let rule = regex(#"^\s{0,3}([-*_])(?:\s*\1){2,}\s*$"#)
    private static let quote = regex(#"^\s*(?:>\s?)+"#)
    private static let listMark = regex(#"^\s*(?:[-*+]|\d+[.)])\s+(?:\[[ xX]\]\s+)?"#)
    private static let strong = regex(#"(\*\*|__)(?=\S)(.+?)(?<=\S)\1"#)
    private static let emphasis = regex(#"(?<![\w*])([*_])(?=[^\s*_])(.+?)(?<=[^\s*_])\1(?![\w*])"#)
    private static let strike = regex(#"(~~)(?=\S)(.+?)(?<=\S)~~"#)
    private static let underline = regex(#"(<u>)(.+?)(</u>)"#)
    private static let mark = regex(#"(==)(?=\S)([^=\n]*?\S)=="#)
    private static let code = regex(#"(`+)([^`\n]+?)\1"#)
    private static let link = regex(#"(!?\[)([^\]\n]*)(\]\()([^)\s]*)([^)\n]*\))"#)
    private static let fence = regex(#"^\s*(```|~~~).*$"#)
    private static let table = regex(#"^\s*\|.*\|\s*$"#)

    /// Colours the whole text, or just `limit` (widened to whole lines) after an edit. Fenced code and front matter
    /// are always worked out from the whole text, since an edit can open or close them.
    static func highlight(_ storage: NSTextStorage, in limit: NSRange? = nil) {
        let text = storage.string as NSString
        let full = NSRange(location: 0, length: text.length)
        let target = limit.map { text.lineRange(for: NSIntersectionRange($0, full)) } ?? full
        guard target.length > 0 else { return }
        let dim = NSColor.tertiaryLabelColor
        let muted = NSColor.secondaryLabelColor

        storage.beginEditing()
        defer { storage.endEditing() }
        storage.setAttributes(baseAttributes, range: target)

        /// Adds an attribute where `range` overlaps the part being coloured.
        func add(_ key: NSAttributedString.Key, _ value: Any, _ range: NSRange) {
            let r = NSIntersectionRange(range, target)
            if r.length > 0 { storage.addAttribute(key, value: value, range: r) }
        }
        func each(_ re: NSRegularExpression, _ body: (NSTextCheckingResult) -> Void) {
            re.enumerateMatches(in: storage.string, range: target) { m, _, _ in if let m { body(m) } }
        }
        func valid(_ r: NSRange) -> Bool { r.location != NSNotFound && r.length > 0 }
        func dimMarks(_ m: NSTextCheckingResult, group: Int) {
            let len = m.range(at: group).length
            add(.foregroundColor, dim, NSRange(location: m.range.location, length: len))
            add(.foregroundColor, dim, NSRange(location: NSMaxRange(m.range) - len, length: len))
        }

        // Front matter at the very top, then fenced code blocks: muted, and nothing else inside them.
        // Kept in order, so "is this inside code?" is a binary search.
        var protected: [NSRange] = []
        if text.hasPrefix("---\n") {
            let end = text.range(of: "\n---", options: [], range: NSRange(location: 4, length: text.length - 4))
            if end.location != NSNotFound {
                let r = NSRange(location: 0, length: end.location + end.length)
                add(.foregroundColor, muted, r)
                protected.append(r)
            }
        }
        var fenceStart: Int?
        fence.enumerateMatches(in: storage.string, range: full) { m, _, _ in
            guard let m else { return }
            if let start = fenceStart {
                let r = NSRange(location: start, length: NSMaxRange(m.range) - start)
                add(.foregroundColor, muted, r)
                protected.append(r)
                fenceStart = nil
            } else {
                fenceStart = m.range.location
            }
            add(.foregroundColor, dim, m.range)
        }
        func isProtected(_ r: NSRange) -> Bool {
            var lo = 0, hi = protected.count - 1
            while lo <= hi {
                let mid = (lo + hi) / 2
                let p = protected[mid]
                if NSMaxRange(p) <= r.location { lo = mid + 1 } else if p.location >= NSMaxRange(r) { hi = mid - 1 } else { return true }
            }
            return false
        }

        each(heading) { m in
            guard !isProtected(m.range) else { return }
            add(.font, boldFont, m.range)
            add(.foregroundColor, dim, m.range(at: 1))
        }
        each(rule) { m in if !isProtected(m.range) { add(.foregroundColor, dim, m.range) } }
        each(quote) { m in
            guard !isProtected(m.range) else { return }
            add(.foregroundColor, dim, m.range)
            let line = text.lineRange(for: m.range)
            add(.foregroundColor, muted, NSRange(location: NSMaxRange(m.range), length: NSMaxRange(line) - NSMaxRange(m.range)))
        }
        each(listMark) { m in if !isProtected(m.range) { add(.foregroundColor, dim, m.range) } }
        each(table) { m in
            guard !isProtected(m.range) else { return }
            let line = text.substring(with: m.range) as NSString
            for i in 0..<line.length where "|:-".utf16.contains(line.character(at: i)) {
                add(.foregroundColor, dim, NSRange(location: m.range.location + i, length: 1))
            }
        }
        each(strong) { m in
            guard !isProtected(m.range) else { return }
            add(.font, boldFont, m.range(at: 2))
            dimMarks(m, group: 1)
        }
        each(emphasis) { m in
            guard !isProtected(m.range) else { return }
            add(.foregroundColor, dim, NSRange(location: m.range.location, length: 1))
            add(.foregroundColor, dim, NSRange(location: NSMaxRange(m.range) - 1, length: 1))
            add(.obliqueness, 0.12, m.range(at: 2))
        }
        each(strike) { m in
            guard !isProtected(m.range) else { return }
            add(.strikethroughStyle, NSUnderlineStyle.single.rawValue, m.range(at: 2))
            add(.foregroundColor, muted, m.range(at: 2))
            dimMarks(m, group: 1)
        }
        each(underline) { m in
            guard !isProtected(m.range) else { return }
            add(.underlineStyle, NSUnderlineStyle.single.rawValue, m.range(at: 2))
            add(.foregroundColor, dim, m.range(at: 1))
            add(.foregroundColor, dim, m.range(at: 3))
        }
        each(mark) { m in
            guard !isProtected(m.range) else { return }
            add(.backgroundColor, NSColor.systemBlue.withAlphaComponent(0.2), m.range(at: 2))
            dimMarks(m, group: 1)
        }
        each(link) { m in
            guard !isProtected(m.range) else { return }
            for g in [1, 3, 5] where valid(m.range(at: g)) { add(.foregroundColor, dim, m.range(at: g)) }
            if valid(m.range(at: 4)) { add(.foregroundColor, NSColor.controlAccentColor, m.range(at: 4)) }
        }
        each(code) { m in
            guard !isProtected(m.range) else { return }
            add(.backgroundColor, NSColor.quaternaryLabelColor.withAlphaComponent(0.08), m.range)
            dimMarks(m, group: 1)
        }
    }
}

/// Geist Mono for the editor, registered from the bundled font; SF Mono if that ever fails.
enum EditorFont {
    /// Registers Geist and Geist Mono for this app (toolbar labels and the Markdown editor).
    static func registerFonts() { _ = registered }

    private static let registered: Bool = {
        // The same WOFF2 files the pages use: CoreText reads them directly, so the app ships each font once
        let urls = ["Geist.woff2", "GeistMono.woff2"].compactMap(Assets.url)
        return !urls.isEmpty && urls.allSatisfy { CTFontManagerRegisterFontsForURL($0 as CFURL, .process, nil) }
    }()

    static func regular(_ size: CGFloat) -> NSFont { font(size, weight: .regular) }
    static func bold(_ size: CGFloat) -> NSFont { font(size, weight: .semibold) }

    private static func font(_ size: CGFloat, weight: NSFont.Weight) -> NSFont {
        if registered {
            let descriptor = NSFontDescriptor(fontAttributes: [
                .family: "Geist Mono",
                .traits: [NSFontDescriptor.TraitKey.weight: weight],
            ])
            if let font = NSFont(descriptor: descriptor, size: size), font.familyName == "Geist Mono" { return font }
        }
        return NSFont.monospacedSystemFont(ofSize: size, weight: weight)
    }
}
