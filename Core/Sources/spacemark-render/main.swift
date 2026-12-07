import Foundation
import SpacemarkCore

guard CommandLine.arguments.count > 1 else {
    FileHandle.standardError.write(Data("usage: spacemark-render <file.md> [--serif] [--light|--dark] [--left] [--editor <editor.js>]\n".utf8))
    exit(1)
}
let url = URL(fileURLWithPath: CommandLine.arguments[1])
let data = try Data(contentsOf: url)
let args = Set(CommandLine.arguments.dropFirst(2))
let options = RenderOptions(
    theme: args.contains("--dark") ? .dark : args.contains("--light") ? .light : .auto,
    typeface: args.contains("--serif") ? .serif : .sans,
    toolbar: args.contains("--left") ? .left : .bottom
)
// --editor <editor.js>: the editor page with this file loaded, for checking the editor's look in a browser
if let i = CommandLine.arguments.firstIndex(of: "--editor"), i + 1 < CommandLine.arguments.count {
    let script = try String(contentsOfFile: CommandLine.arguments[i + 1], encoding: .utf8)
    let (frontMatter, body) = FrontMatter.split(String(decoding: data, as: UTF8.self))
    let json = String(data: try JSONEncoder().encode([body, FrontMatter.card(frontMatter)]), encoding: .utf8)!
    let boot = "<script>window.addEventListener('load',()=>{const [b,p]=\(json);window.spacemark.load('doc',b,p).then(()=>window.spacemark.show('doc'))})</script>"
    print(EditorPage.html(options: options, script: script).replacingOccurrences(of: "</body>", with: boot + "</body>"))
    exit(0)
}
print(Renderer.page(markdown: String(decoding: data, as: UTF8.self), title: url.lastPathComponent, options: options))
