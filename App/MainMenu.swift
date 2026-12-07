import AppKit

/// The menu bar, built in code (no storyboard).
enum MainMenu {
    static func make() -> NSMenu {
        let main = NSMenu()

        let app = submenu(in: main, title: "Spacemark")
        app.addItem(withTitle: "About Spacemark", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Settings…", action: #selector(AppDelegate.showSetup(_:)), keyEquivalent: ",")
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Spacemark", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let others = app.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        others.keyEquivalentModifierMask = [.command, .option]
        app.addItem(.separator())
        app.addItem(withTitle: "Quit Spacemark", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let file = submenu(in: main, title: "File")
        file.addItem(withTitle: "New", action: #selector(NSDocumentController.newDocument(_:)), keyEquivalent: "n")
        file.addItem(withTitle: "New Tab", action: #selector(AppDelegate.newWindowForTab(_:)), keyEquivalent: "t")
        file.addItem(withTitle: "Open…", action: #selector(NSDocumentController.openDocument(_:)), keyEquivalent: "o")
        let recent = NSMenuItem(title: "Open Recent", action: nil, keyEquivalent: "")
        let recentMenu = NSMenu(title: "Open Recent")
        recentMenu.addItem(withTitle: "Clear Menu", action: #selector(NSDocumentController.clearRecentDocuments(_:)), keyEquivalent: "")
        recent.submenu = recentMenu
        file.addItem(recent)
        file.addItem(.separator())
        file.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        file.addItem(withTitle: "Save", action: #selector(NSDocument.save(_:)), keyEquivalent: "s")
        let saveAs = file.addItem(withTitle: "Save As…", action: #selector(NSDocument.saveAs(_:)), keyEquivalent: "s")
        saveAs.keyEquivalentModifierMask = [.command, .shift]
        file.addItem(withTitle: "Revert to Saved", action: #selector(NSDocument.revertToSaved(_:)), keyEquivalent: "")
        file.addItem(.separator())
        file.addItem(withTitle: "Print…", action: #selector(NSDocument.printDocument(_:)), keyEquivalent: "p")

        let edit = submenu(in: main, title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(.separator())
        let find = edit.addItem(withTitle: "Find…", action: #selector(NSTextView.performFindPanelAction(_:)), keyEquivalent: "f")
        find.tag = Int(NSFindPanelAction.showFindPanel.rawValue)

        let view = submenu(in: main, title: "View")
        view.addItem(withTitle: "Formatted", action: #selector(MarkdownDocument.showFormatted(_:)), keyEquivalent: "")
        view.addItem(withTitle: "Markdown", action: #selector(MarkdownDocument.showMarkdown(_:)), keyEquivalent: "")
        view.addItem(withTitle: "Switch Formatted / Markdown", action: #selector(MarkdownDocument.toggleMode(_:)), keyEquivalent: "/")
        view.addItem(.separator())
        let typeface = NSMenu(title: "Typeface")
        typeface.addItem(withTitle: "Sans (Geist)", action: #selector(AppDelegate.setTypeface(_:)), keyEquivalent: "").tag = 0
        typeface.addItem(withTitle: "Serif (Geist Serif)", action: #selector(AppDelegate.setTypeface(_:)), keyEquivalent: "").tag = 1
        view.addItem(withTitle: "Typeface", action: nil, keyEquivalent: "").submenu = typeface
        let appearance = NSMenu(title: "Appearance")
        for (i, title) in ["System", "Light", "Dark"].enumerated() {
            appearance.addItem(withTitle: title, action: #selector(AppDelegate.setAppearance(_:)), keyEquivalent: "").tag = i
        }
        view.addItem(withTitle: "Appearance", action: nil, keyEquivalent: "").submenu = appearance
        let toolbar = NSMenu(title: "Toolbar")
        toolbar.addItem(withTitle: "Bottom", action: #selector(AppDelegate.setToolbarPosition(_:)), keyEquivalent: "").tag = 0
        toolbar.addItem(withTitle: "Left (Vertical)", action: #selector(AppDelegate.setToolbarPosition(_:)), keyEquivalent: "").tag = 1
        view.addItem(withTitle: "Toolbar", action: nil, keyEquivalent: "").submenu = toolbar
        view.addItem(.separator())
        view.addItem(withTitle: "Actual Size", action: #selector(RichEditorController.actualSize(_:)), keyEquivalent: "0")
        view.addItem(withTitle: "Zoom In", action: #selector(RichEditorController.zoomIn(_:)), keyEquivalent: "+")
        view.addItem(withTitle: "Zoom Out", action: #selector(RichEditorController.zoomOut(_:)), keyEquivalent: "-")

        let window = submenu(in: main, title: "Window")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        window.addItem(.separator())
        let previous = window.addItem(withTitle: "Show Previous Tab", action: #selector(AppDelegate.showPreviousTab(_:)), keyEquivalent: "[")
        previous.keyEquivalentModifierMask = [.command, .shift]
        let next = window.addItem(withTitle: "Show Next Tab", action: #selector(AppDelegate.showNextTab(_:)), keyEquivalent: "]")
        next.keyEquivalentModifierMask = [.command, .shift]
        NSApp.windowsMenu = window

        return main
    }

    private static func submenu(in menu: NSMenu, title: String) -> NSMenu {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let sub = NSMenu(title: title)
        item.submenu = sub
        menu.addItem(item)
        return sub
    }
}
