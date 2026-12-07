import Foundation
import Markdown

/// Walks the swift-markdown tree and writes HTML with Spacemark's class names.
struct HTMLRenderer: MarkupVisitor {
    typealias Result = String

    private var tableAlignments: [Table.ColumnAlignment?] = []
    private var inTableHead = false
    private var inLink = false
    /// Footnotes (GitHub style): numbered in the order they're referenced, listed at the end.
    private var footnoteNumbers: [String: Int] = [:]
    private var footnoteDefinitions: [(id: String, html: String)] = []

    static func render(_ document: Document) -> String {
        var renderer = HTMLRenderer()
        return renderer.visit(document)
    }

    // Footnotes are marked before parsing (private-use characters), so the parser can't read
    // "[^1]: Note" as a link definition or "[^1]" as a link. Code fences are left alone.
    static let refOpen = "\u{E000}fn:", defOpen = "\u{E000}fndef:", close = "\u{E001}"

    static func markFootnotes(_ markdown: String) -> String {
        guard markdown.contains("[^") else { return markdown }
        var inFence = false
        return markdown.components(separatedBy: "\n").map { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") { inFence.toggle(); return line }
            guard !inFence, line.contains("[^") else { return line }
            var out = line.replacingOccurrences(of: #"^\[\^([^\]\s]+)\]:[ \t]?"#, with: defOpen + "$1" + close, options: .regularExpression)
            out = out.replacingOccurrences(of: #"\[\^([^\]\s]+)\]"#, with: refOpen + "$1" + close, options: .regularExpression)
            return out
        }.joined(separator: "\n")
    }

    // MARK: Helpers

    private mutating func children(_ markup: Markup) -> String {
        markup.children.map { visit($0) }.joined()
    }

    mutating func defaultVisit(_ markup: Markup) -> String {
        children(markup)
    }

    // MARK: Blocks

    mutating func visitDocument(_ document: Document) -> String {
        let body = children(document)
        guard !footnoteDefinitions.isEmpty else { return body }
        let ordered = footnoteDefinitions.sorted { (footnoteNumbers[$0.id] ?? .max) < (footnoteNumbers[$1.id] ?? .max) }
        let items = ordered.map { note in
            let id = escape(note.id)
            let back = footnoteNumbers[note.id] != nil ? " <a href=\"#fnref-\(id)\" class=\"fnback\" aria-label=\"Back to text\">↩</a>" : ""
            return "<li id=\"fn-\(id)\">\(note.html)\(back)</li>"
        }.joined()
        return body + "<section class=\"footnotes\"><ol>\(items)</ol></section>\n"
    }

    mutating func visitHeading(_ heading: Heading) -> String {
        let level = min(max(heading.level, 1), 6)
        let inner = children(heading)
        let id = slug(heading.plainText)
        return "<h\(level) id=\"\(id)\">\(inner)</h\(level)>\n"
    }

    mutating func visitParagraph(_ paragraph: Paragraph) -> String {
        // A footnote definition, "[^1]: The note.": kept for the list at the end
        if let first = paragraph.child(at: 0) as? Text, first.string.hasPrefix(Self.defOpen),
           let end = first.string.range(of: Self.close) {
            let id = String(first.string[first.string.index(first.string.startIndex, offsetBy: Self.defOpen.count)..<end.lowerBound])
            let html = children(paragraph)
            let marker = Self.defOpen + id + Self.close
            footnoteDefinitions.append((id, html.hasPrefix(marker) ? String(html.dropFirst(marker.count)) : html))
            return ""
        }
        // Inside a tight list, items render without <p>, like GitHub does.
        if let item = paragraph.parent as? ListItem, isTight(item) {
            return children(paragraph)
        }
        return "<p>\(children(paragraph))</p>\n"
    }

    mutating func visitBlockQuote(_ blockQuote: BlockQuote) -> String {
        // GitHub-style alerts: > [!NOTE], > [!TIP], > [!IMPORTANT], > [!WARNING], > [!CAUTION]
        if let first = blockQuote.child(at: 0) as? Paragraph, let (kind, skip) = alertMarker(first) {
            var rest = Array(first.children).dropFirst(skip)
            if rest.first is SoftBreak || rest.first is LineBreak { rest = rest.dropFirst() }
            var body = ""
            let lead = rest.map { visit($0) }.joined()
            if !lead.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { body += "<p>\(lead)</p>\n" }
            for child in blockQuote.children.dropFirst() { body += visit(child) }
            return "<div class=\"alert\" data-kind=\"\(kind)\"><div class=\"alert__title\">\(kind.capitalized)</div>\(body)</div>\n"
        }
        return "<blockquote>\n\(children(blockQuote))</blockquote>\n"
    }

    mutating func visitCodeBlock(_ codeBlock: CodeBlock) -> String {
        let lang = (codeBlock.language ?? "").trimmingCharacters(in: .whitespaces)
        let code = escape(codeBlock.code.hasSuffix("\n") ? String(codeBlock.code.dropLast()) : codeBlock.code)
        let head = lang.isEmpty ? "" : "<div class=\"code__head\"><span class=\"code__lang\">\(escape(lang))</span></div>"
        let cls = lang.isEmpty ? "code code--bare" : "code"
        return "<div class=\"\(cls)\">\(head)<pre><code>\(code)</code></pre></div>\n"
    }

    mutating func visitHTMLBlock(_ html: HTMLBlock) -> String {
        html.rawHTML
    }

    mutating func visitThematicBreak(_ thematicBreak: ThematicBreak) -> String {
        "<hr>\n"
    }

    mutating func visitOrderedList(_ orderedList: OrderedList) -> String {
        let start = orderedList.startIndex == 1 ? "" : " start=\"\(orderedList.startIndex)\""
        return "<ol\(start)>\n\(children(orderedList))</ol>\n"
    }

    mutating func visitUnorderedList(_ unorderedList: UnorderedList) -> String {
        let isTasks = unorderedList.listItems.contains { $0.checkbox != nil }
        return "<ul\(isTasks ? " class=\"tasks\"" : "")>\n\(children(unorderedList))</ul>\n"
    }

    mutating func visitListItem(_ listItem: ListItem) -> String {
        switch listItem.checkbox {
        case .checked?:
            return "<li class=\"task\" data-done><span class=\"box\" aria-label=\"done\"></span><div>\(children(listItem))</div></li>\n"
        case .unchecked?:
            return "<li class=\"task\"><span class=\"box\" aria-label=\"to do\"></span><div>\(children(listItem))</div></li>\n"
        case nil:
            return "<li>\(children(listItem))</li>\n"
        }
    }

    // MARK: Tables

    mutating func visitTable(_ table: Table) -> String {
        tableAlignments = table.columnAlignments
        return "<div class=\"table\"><table>\n\(children(table))</table></div>\n"
    }

    mutating func visitTableHead(_ tableHead: Table.Head) -> String {
        inTableHead = true
        defer { inTableHead = false }
        return "<thead><tr>\(children(tableHead))</tr></thead>\n"
    }

    mutating func visitTableBody(_ tableBody: Table.Body) -> String {
        tableBody.isEmpty ? "" : "<tbody>\n\(children(tableBody))</tbody>\n"
    }

    mutating func visitTableRow(_ tableRow: Table.Row) -> String {
        "<tr>\(children(tableRow))</tr>\n"
    }

    mutating func visitTableCell(_ tableCell: Table.Cell) -> String {
        let tag = inTableHead ? "th" : "td"
        var attrs = ""
        let column = tableCell.indexInParent
        if column < tableAlignments.count, let alignment = tableAlignments[column] {
            switch alignment {
            case .left: attrs += " style=\"text-align:left\""
            case .center: attrs += " style=\"text-align:center\""
            case .right: attrs += " style=\"text-align:right\""
            }
        }
        if tableCell.colspan > 1 { attrs += " colspan=\"\(tableCell.colspan)\"" }
        if tableCell.rowspan > 1 { attrs += " rowspan=\"\(tableCell.rowspan)\"" }
        return "<\(tag)\(attrs)>\(children(tableCell))</\(tag)>"
    }

    // MARK: Inline

    mutating func visitText(_ text: Text) -> String {
        var html = escape(text.string)
        if !inLink {
            html = footnoteReferences(html)
            html = autolinks(html)
        }
        return highlightMarks(html)
    }

    /// [^1] in running text: a small numbered link to its note.
    private mutating func footnoteReferences(_ html: String) -> String {
        guard html.contains(Self.refOpen) else { return html }
        let regex = try! NSRegularExpression(pattern: Self.refOpen + "([^\u{E001}]+)" + Self.close)
        var out = html
        for m in regex.matches(in: html, range: NSRange(html.startIndex..., in: html)).reversed() {
            guard let r = Range(m.range, in: html), let idRange = Range(m.range(at: 1), in: html) else { continue }
            let id = String(html[idRange])
            let number = footnoteNumbers[id] ?? (footnoteNumbers.count + 1)
            footnoteNumbers[id] = number
            out.replaceSubrange(r, with: "<sup class=\"fnref\"><a href=\"#fn-\(escape(id))\" id=\"fnref-\(escape(id))\">\(number)</a></sup>")
        }
        return out
    }

    /// Bare web addresses become links, like on GitHub.
    private func autolinks(_ html: String) -> String {
        guard html.contains("http") || html.contains("www.") else { return html }
        let end = #"[^\s<]*[^\s<.,;:!?)\]'"]"#
        var out = html.replacingOccurrences(of: #"(?<![\w/="])(https?://"# + end + ")", with: "<a href=\"$1\">$1</a>", options: .regularExpression)
        out = out.replacingOccurrences(of: #"(?<![\w/.="])(www\."# + end + ")", with: "<a href=\"https://$1\">$1</a>", options: .regularExpression)
        return out
    }

    /// ==text== becomes a highlight (Obsidian/Bear/Typora convention; not part of GFM).
    private func highlightMarks(_ html: String) -> String {
        guard html.contains("==") else { return html }
        return html.replacingOccurrences(of: #"==(?=\S)([^=\n]*?\S)=="#, with: "<mark>$1</mark>", options: .regularExpression)
    }

    mutating func visitEmphasis(_ emphasis: Emphasis) -> String {
        "<em>\(children(emphasis))</em>"
    }

    mutating func visitStrong(_ strong: Strong) -> String {
        "<strong>\(children(strong))</strong>"
    }

    mutating func visitStrikethrough(_ strikethrough: Strikethrough) -> String {
        "<del>\(children(strikethrough))</del>"
    }

    mutating func visitInlineCode(_ inlineCode: InlineCode) -> String {
        "<code class=\"icode\">\(escape(inlineCode.code))</code>"
    }

    mutating func visitLink(_ link: Link) -> String {
        let href = escape(link.destination ?? "")
        let title = link.title.map { " title=\"\(escape($0))\"" } ?? ""
        inLink = true
        defer { inLink = false }
        return "<a href=\"\(href)\"\(title)>\(children(link))</a>"
    }

    mutating func visitImage(_ image: Image) -> String {
        let src = escape(image.source ?? "")
        let alt = escape(image.plainText)
        let title = image.title.map { " title=\"\(escape($0))\"" } ?? ""
        return "<img src=\"\(src)\" alt=\"\(alt)\"\(title)>"
    }

    mutating func visitInlineHTML(_ inlineHTML: InlineHTML) -> String {
        inlineHTML.rawHTML
    }

    mutating func visitSoftBreak(_ softBreak: SoftBreak) -> String {
        "\n"
    }

    mutating func visitLineBreak(_ lineBreak: LineBreak) -> String {
        "<br>\n"
    }

    // MARK: Utilities

    /// cmark's tight/loose flag isn't exposed, so derive it from source lines:
    /// a list is loose when a blank line separates its items or the blocks inside an item.
    private func isTight(_ item: ListItem) -> Bool {
        guard let list = item.parent else { return true }
        func hasGap(_ nodes: [Markup]) -> Bool {
            zip(nodes, nodes.dropFirst()).contains { a, b in
                guard let end = a.range?.upperBound.line, let start = b.range?.lowerBound.line else { return false }
                return start - end > 1
            }
        }
        let items = Array(list.children)
        if hasGap(items) { return false }
        return !items.contains { hasGap(Array($0.children)) }
    }

    /// Returns the alert kind and how many leading inline nodes spell the marker (cmark may split "[!NOTE]").
    private func alertMarker(_ paragraph: Paragraph) -> (String, Int)? {
        let kinds = ["note", "tip", "important", "warning", "caution"]
        var text = ""
        for (index, child) in paragraph.children.enumerated() {
            guard let t = child as? Text else { return nil }
            text += t.string
            let key = text.trimmingCharacters(in: .whitespaces).lowercased()
            if let kind = kinds.first(where: { key == "[!\($0)]" }) { return (kind, index + 1) }
            if key.count > 12 { return nil }
        }
        return nil
    }

    private func slug(_ text: String) -> String {
        let lowered = text.lowercased()
        let allowed = lowered.unicodeScalars.map { scalar -> String in
            if CharacterSet.alphanumerics.contains(scalar) { return String(scalar) }
            if scalar == " " || scalar == "-" { return "-" }
            return ""
        }
        return allowed.joined()
    }
}

private func escape(_ string: String) -> String { HTML.escape(string) }
