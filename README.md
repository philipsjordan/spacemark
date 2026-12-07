# Spacemark

Press **Space** on a Markdown file in Finder and read it as rich text instead of raw markdown. Double-click to open it and write in it like in a word processor, no markdown knowledge needed.

Free and open source (MIT).

## What it does

- **Space preview** in Finder through a Quick Look extension.
- **Two ways to edit**, both always editable:
  - **Formatted**: the rendered page. Click and type, with a compact formatting bar at the bottom: block style (text, headings), bold, italic, underline, more styles (strikethrough, highlight), lists and quote, code, code block, link and insert (table, divider). Typing markdown (`# `, `- `, `> `, `**bold**`, `==mark==`) converts as you go.
  - **Markdown**: the raw text, with its marks (`#`, `**`, `` ` ``, `>`) dimmed.
- **Links** like Raycast: ⌘K (or the link button) opens a one-line field right above the selected text, or the word under the cursor. Return saves, the trash removes, ↗ opens. Paste a URL over selected text to link it; ⌘-click a link to open it.
- **Highlight** with `==text==`, the convention of Obsidian, Bear, Typora and iA Writer, shown as a light blue marker stroke. (GitHub doesn't support it and shows the `==` as text.)
- **Underline** with `<u>text</u>`: Markdown has no underline syntax, and this HTML tag renders on GitHub, Obsidian and Typora alike.
- **Shortcuts** most editors share: ⌘B bold, ⌘I italic, ⌘U underline, ⌘⇧X strikethrough, ⌘⇧H highlight, ⌘E code, ⌘K link, ⌘⌥0–3 text and headings, ⌘⇧8 / ⌘⇧7 / ⌘⇧9 bulleted, numbered and checklist, ⌘⇧B quote, ⌘⌥C code block, ⌘⌥T table, ⌘/ to switch Formatted and Markdown. In Markdown mode the formatting keys wrap the selection in marks.
- **Classic saving**: ⌘S saves; closing a window with changes asks to save or discard. Opening a file never changes it.
- **Tabs**: every file opens as a tab in one window; + or ⌘T starts a new document, ⌘⇧[ and ⌘⇧] switch tabs, ⌘W closes one.
- **One slim top bar**: your tabs sit next to the traffic lights as systm chips (× on hover, a dot when unsaved), and on the right one icon (#) to switch Formatted ↔ Markdown plus a … menu for typeface (Geist or Geist Serif), appearance and Show in Finder. The options are also in the View menu and Settings.
- **Live reload**: when another app saves the file, the window updates.
- **Setup** on first launch (also under Settings, ⌘,): make Spacemark the default app for Markdown files, and open it at login so files open instantly. It then runs hidden in the background.

It renders GitHub-flavoured Markdown: headings, emphasis, strikethrough, links and bare URLs, lists, task lists, quotes, GitHub alerts (`> [!NOTE]`), code blocks, tables, footnotes, horizontal rules and inline HTML such as `<kbd>` and `<details>`. YAML front matter (Obsidian, Jekyll) shows as a small property card.

**Big files** (over 400 KB) open in Markdown mode straight away; switching to Formatted still works but takes a moment. Markdown mode colours only the lines you edit, so even multi-megabyte files stay smooth.

## Privacy

Spacemark loads nothing from the internet. A Content Security Policy blocks every network request, remote images and remote fonts included, so opening a file can't phone home. The Space preview runs no scripts at all; the editor runs only its own bundled script.

## Install

Needs macOS 14 Sonoma or later, on Apple silicon or Intel. Pick one:

```bash
brew install --cask philipsjordan/tap/spacemark
```

```bash
npx spacemark
```

```bash
curl -fsSL https://raw.githubusercontent.com/philipsjordan/spacemark/main/install.sh | bash
```

Or download the DMG from [Releases](https://github.com/philipsjordan/spacemark/releases/latest) and drag Spacemark to Applications. Run the same command again to update.

Then select a `.md` file in Finder and press Space. Open Spacemark once to make it your app for Markdown files and choose your settings.

**Not notarised yet.** Spacemark is signed ad hoc until it has an Apple Developer ID. The three commands above install it ready to open. If you downloaded the DMG in a browser, macOS stops the first open: go to System Settings → Privacy & Security and choose **Open Anyway** (once).

If Finder still shows plain text, go to System Settings → General → Login Items & Extensions → Quick Look and turn on Spacemark.

**Uninstall:** `brew uninstall --cask spacemark`, `npx spacemark uninstall`, or delete `Spacemark.app`. Settings live in `~/Library/Containers/app.spacemark`.

### For AI agents

To install Spacemark for a user on macOS, run `npx spacemark` (Node 18+) or the `curl … | bash` line above. Both download the latest release from GitHub, install `Spacemark.app` in `/Applications` (or `~/Applications`, or wherever it already is; set `SPACEMARK_DIR` to choose), and register the Space preview. They stop with a message if Spacemark is open: ask the user to quit it first. No sudo, no prompts.

## Build

Needs Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). `project.yml` is the source of truth for the Xcode project.

```bash
xcodegen generate
xcodebuild -project Spacemark.xcodeproj -scheme Spacemark -configuration Release -derivedDataPath build/DerivedData build
cp -R build/DerivedData/Build/Products/Release/Spacemark.app /Applications/
open /Applications/Spacemark.app
```

`scripts/release.sh` builds the universal release and packages it as `dist/Spacemark-<version>.zip` and `.dmg` for GitHub Releases. The formatted editor is bundled from `Editor/` (`cd Editor && npm install && npm run build`).

To work on the styling without reinstalling, render a file to HTML and open it in a browser:

```bash
cd Core && swift run spacemark-render ../Samples/sample.md --serif --dark > /tmp/spacemark.html && open /tmp/spacemark.html
```

## How it works

- `Core/`: a Swift package with two libraries.
  - `SpacemarkAssets`: fonts, `style.css`, `editor.css`, the render options, the editor page and front matter handling. No markdown parser; this is all the app needs.
  - `SpacemarkCore`: the Space preview's renderer. [swift-markdown](https://github.com/swiftlang/swift-markdown) (Apple's wrapper around GitHub's cmark-gfm) parses the file and `HTMLRenderer.swift` writes the HTML, adding highlights, footnotes and bare-URL links.
- `Extension/`: the Quick Look extension. A data-based preview (`QLPreviewReply`) that hands Quick Look a finished HTML page.
- `Editor/`: the Formatted editor, [Milkdown](https://milkdown.dev) (ProseMirror + remark, MIT) with Spacemark's formatting bar. `npm install && npm run build` writes `App/Resources/editor.js`, which is committed so the app builds without Node.
- `App/`: tabs (each a document window; only the open one shows), the Markdown editor (an `NSTextView` with incremental highlighting) and Settings. Every tab's Formatted editor lives in **one shared web page** (`EditorHost`): each tab gets its own pane and undo history, and the page moves into whichever tab is in front, so the app runs a single web process however many tabs are open.
- `App/AppIcon.icon`: the app icon, an Icon Composer file: ".Md" in DM Serif Text on near-black, with the letters and the dot as glass layers.

## Credits

- Typeface: [Geist and Geist Mono](https://vercel.com/font) by Vercel, SIL Open Font License 1.1 (`Core/Sources/SpacemarkAssets/Resources/OFL-Geist.txt`). Serif mode uses Geist Serif (same licence). The fonts are not covered by the MIT licence of the code.
- Parser: swift-markdown, Apache License 2.0. Editor: Milkdown, MIT.
- Icons: [Moji](https://mojilibrary.com) (smooth), MIT. Until Moji has them, the formatting icons in `Editor/icons/` are placeholders from [Remix Icon](https://remixicon.com), Apache License 2.0.
- Styling follows the systm RichText component.
