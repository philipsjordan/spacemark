import Foundation
import Markdown
@_exported import SpacemarkAssets

/// The Space preview: a full HTML page for a markdown file (front matter as a property card, then the body).
public enum Renderer {
    public static func page(markdown: String, title: String, options: RenderOptions = RenderOptions()) -> String {
        let (frontMatter, body) = FrontMatter.split(markdown)
        let content = FrontMatter.card(frontMatter) + HTMLRenderer.render(Document(parsing: HTMLRenderer.markFootnotes(body)))
        return """
        <!DOCTYPE html>
        <html lang="en" \(options.htmlAttributes)>
        <head>
        <meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; font-src data:; img-src data: file:">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(HTML.escape(title))</title>
        <style>\(Assets.fontFaces)\(Assets.stylesheet)</style>
        </head>
        <body>
        <article class="doc">
        \(content)
        </article>
        </body>
        </html>
        """
    }
}
