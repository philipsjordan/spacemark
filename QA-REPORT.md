# Spacemark QA pass · 7 Dec 2026

An overnight test, clean-up and slimming pass. All work is in the repo, staged and not committed. The installed app in `~/Applications` is the final build.

## Results

| | Before | After |
|---|---|---|
| App size | 6.9 MB | **3.4 MB** |
| App binary | 3.1 MB | **0.58 MB** (no markdown parser in the app any more) |
| Preview extension | 1.8 MB | **1.0 MB** |
| Web processes with 6 tabs open | 6 (one per tab, ~90 MB each) | **1**, shared by every tab |
| Memory with 6 tabs open (idle, macOS footprint) | one process per tab | app 54 MB + web 171 MB |
| Cold start to first window | | 0.6 s |
| Opening a 2.6 MB file | editor froze for ~30 s | opens in ~1 s (Markdown mode), app footprint 84 MB |
| Re-colouring Markdown mode after an edit (2.6 MB file) | 3.9 s, window froze | **13 ms** |
| Re-colouring Markdown mode after an edit (640 KB file) | 260 ms | **3 ms** |

## Steps

1. **Measured the baseline**: bundle size, memory with 1 and 6 tabs, and timings for the preview renderer, the Formatted editor and the Markdown highlighter on four test files (1 KB, 65 KB, 640 KB, 2.6 MB). I read "other file sizes" as small to very large files; if you meant other file types (CSV, JSON, YAML), that's still open.
2. **Functional QA** with headless scripts plus the real app:
   - round-trip fidelity on a wide test file (GFM, alerts, footnotes, HTML, escapes)
   - editor commands, multi-tab behaviour and links
   - tab switching, large files and the Space preview
3. **Visual QA** in light and dark: document window, Settings, formatting bar, menus, link field, toast and Space preview.
4. **Fixed what I found** (below), then **slimmed and optimised**, then **cleaned up the code**.
5. **Re-ran every check** on the final build: 11/11 editor checks pass, the link flows pass, and the renderer handles every test file.

## Bugs fixed

- **GitHub alerts broke when you edited in Formatted mode**: `> [!NOTE]` was saved as `> \[!NOTE]`. Alerts are now saved unchanged, and in the editor they're tinted like the Space preview.
- **Opening a file that's already open did nothing.** Its tab now comes forward.
- **The Settings window ignored the Appearance setting.** It now follows System / Light / Dark.
- **The list button lost its icon** while I was pruning icons (caught in QA before you saw it).
- **The Space preview didn't link bare URLs or render footnotes.** Both now work like GitHub, including footnotes inside code blocks staying literal.
- **Big files froze the app**: the Formatted editor needed ~30 s at 2.6 MB, and Markdown mode re-coloured the whole file after every pause. Big files now open in Markdown mode with a toast explaining why, the first screen is coloured at once and the rest in the background, and edits only re-colour their own lines.

## Optimisations

- **One shared editor page for all tabs.** Before, each tab ran its own web process. Now every tab has a pane in one page, keeping its own undo history, and the page moves to the tab in front. Switching tabs is instant, with a short fade.
- **Leaner change tracking.** Milkdown's listener plugin is replaced by a small watcher. The first edit is reported at once, so the unsaved dot and the close prompt are always right. Later edits are reported when typing pauses. Saving and closing flush the last edits first, so nothing typed a moment ago can be lost.
- **The app no longer links the markdown parser.** The Swift package is split: `SpacemarkAssets` (fonts, CSS, the editor page) for the app, and `SpacemarkCore` (the renderer) for the preview extension only.
- **Fonts ship once.** The native UI now loads the same WOFF2 files as the pages, so the two TTFs (340 KB) are gone.
- **Release builds** optimise for size and strip unused code and symbols.

## Clean-up

- Removed dead code: the old source-view renderer and its CSS, the unused `showSource` option, old bar fallbacks, unused imports, the breadcrumb title, the Markdown-mark icon and unused Moji icons.
- The icon generator now lists only icons the app actually uses. `Editor/icons/README.md` says what's still wanted (a highlighter icon).
- README updated for the new structure and features.

## Known limits (not bugs, worth knowing)

- ~~Editing in Formatted rewrites some Markdown style when it saves.~~ **Fixed the same day**: only the blocks you edit are written fresh; every other block keeps its exact text (Milkdown's source preservation, checked to read back the same). An edited block still comes out in the editor's style, and a blank line can appear between two lists that were written with none.
- **Memory peaks while parsing**: opening a 65 KB file briefly uses ~270 MB in the web process, then macOS reclaims it within seconds (footprint settles around 85 MB). Bigger files go to Markdown mode partly for this reason.
- **The app is Apple-silicon only** right now. A release build for everyone should be universal (Intel too); that adds roughly 1 MB.
- **Not tested by hand**: anything that needs real clicks or keystrokes in the app (typing, the native … menu, hover animations, ⌘-click, clipboard prefill). Everything in the web editor was exercised through scripts.

## Files

- Test files and screenshots from this run are in the session scratchpad (temporary).
- `Editor/src/editor.js`: the editor (multi-tab panes, watcher, alerts).
- `App/RichEditorController.swift`: `EditorHost` (the shared page) and the per-document controller.
- `App/EditorController.swift` and `App/MarkdownHighlighter.swift`: incremental highlighting.
- `Core/Sources/SpacemarkAssets/`, `Core/Sources/SpacemarkCore/`: the split package.
