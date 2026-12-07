import Foundation

/// How a page looks: theme, typeface and (in the editor) where the formatting bar sits.
public struct RenderOptions: Equatable {
    public enum Theme: String, CaseIterable { case auto, light, dark }
    public enum Typeface: String, CaseIterable { case sans, serif }
    /// Where the editor's formatting bar sits: along the bottom, or standing up on the left.
    public enum Toolbar: String, CaseIterable { case bottom, left }

    public var theme: Theme
    public var typeface: Typeface
    public var toolbar: Toolbar

    public init(theme: Theme = .auto, typeface: Typeface = .sans, toolbar: Toolbar = .bottom) {
        self.theme = theme
        self.typeface = typeface
        self.toolbar = toolbar
    }

    /// The attributes the CSS keys off, for the page's <html> element.
    public var htmlAttributes: String {
        "data-theme=\"\(theme.rawValue)\" data-font=\"\(typeface.rawValue)\" data-bar=\"\(toolbar.rawValue)\""
    }
}

/// Fonts and stylesheets shared by the Space preview and the editor. Geist is embedded as data URLs: Quick Look
/// renders in a web process that can't see the bundle, and the Content Security Policy blocks every request.
public enum Assets {
    private static let folder: URL? = Bundle.module.url(forResource: "Resources", withExtension: nil)

    public static func url(_ name: String) -> URL? { folder?.appendingPathComponent(name) }

    private static func text(_ name: String) -> String {
        url(name).flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }

    private static func dataURL(_ name: String) -> String? {
        guard let url = url(name), let data = try? Data(contentsOf: url) else { return nil }
        return "data:font/woff2;base64,\(data.base64EncodedString())"
    }

    public static let fontFaces: String = {
        let faces: [(file: String, family: String, style: String, weight: String)] = [
            ("Geist.woff2", "Geist", "normal", "100 900"),
            ("Geist-Italic.woff2", "Geist", "italic", "100 900"),
            ("GeistSerif.woff2", "Geist Serif", "normal", "400"), // one weight; bold and italic are drawn by WebKit
            ("GeistMono.woff2", "Geist Mono", "normal", "100 900"),
        ]
        return faces.compactMap { face in
            dataURL(face.file).map {
                "@font-face{font-family:'\(face.family)';src:url(\($0)) format('woff2');font-weight:\(face.weight);font-style:\(face.style);}"
            }
        }.joined()
    }()

    public static let stylesheet = text("style.css")
    public static let editorStylesheet = text("editor.css")
}

/// The page the Formatted editor runs in: one page for every open tab (each tab gets a pane, see editor.js).
public enum EditorPage {
    public static func html(options: RenderOptions, script: String) -> String {
        """
        <!DOCTYPE html>
        <html lang="en" \(options.htmlAttributes)>
        <head>
        <meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; font-src data:; img-src data: file:">
        <style>\(Assets.fontFaces)\(Assets.stylesheet)\(Assets.editorStylesheet)</style>
        </head>
        <body>
        <div id="bar-slot"></div>
        <main id="panes"></main>
        <script>\(script.replacingOccurrences(of: "</script", with: "<\\/script"))</script>
        </body>
        </html>
        """
    }
}

/// YAML front matter (Obsidian, Jekyll): kept out of the editors and shown as a small property card.
public enum FrontMatter {
    /// Splits off the exact front matter text (fences included), so it can be put back unchanged after editing.
    public static func split(_ markdown: String) -> (frontMatter: String, body: String) {
        let pattern = #"^\u{FEFF}?---[ \t]*\r?\n[\s\S]*?\r?\n(?:---|\.\.\.)[ \t]*(?:\r?\n|$)"#
        guard let range = markdown.range(of: pattern, options: .regularExpression) else { return ("", markdown) }
        return (String(markdown[range]), String(markdown[range.upperBound...]))
    }

    /// Flat `key: value` lines; list items and nested lines are folded into the key above them.
    public static func properties(_ frontMatter: String) -> [(key: String, value: String)] {
        let lines = frontMatter.components(separatedBy: "\n").dropFirst().dropLast(frontMatter.hasSuffix("\n") ? 2 : 1)
        var props: [(key: String, value: String)] = []
        for line in lines where !line.trimmingCharacters(in: .whitespaces).isEmpty {
            if line.first != " ", line.first != "-", let colon = line.firstIndex(of: ":") {
                props.append((String(line[..<colon]).trimmingCharacters(in: .whitespaces),
                              String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)))
            } else if let last = props.popLast() {
                let item = line.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "^- ", with: "", options: .regularExpression)
                props.append((last.key, last.value.isEmpty ? item : "\(last.value), \(item)"))
            }
        }
        return props
    }

    /// The property card's HTML, or "" when there's no front matter.
    public static func card(_ frontMatter: String) -> String {
        let props = properties(frontMatter)
        guard !props.isEmpty else { return "" }
        let rows = props.map { key, value in
            let clean = value.trimmingCharacters(in: CharacterSet(charactersIn: "\"'[]"))
            return "<div class=\"props__row\"><dt>\(HTML.escape(key))</dt><dd>\(HTML.escape(clean))</dd></div>"
        }.joined()
        return "<dl class=\"props\">\(rows)</dl>\n"
    }
}

public enum HTML {
    public static func escape(_ string: String) -> String {
        var out = ""
        out.reserveCapacity(string.count)
        for ch in string {
            switch ch {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            default: out.append(ch)
            }
        }
        return out
    }
}
