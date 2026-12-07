import AppKit
import SpacemarkAssets

/// Theme and typeface for the viewer, shared by every window and remembered between launches.
final class ViewerPrefs {
    static let shared = ViewerPrefs()
    static let didChange = Notification.Name("ViewerPrefsDidChange")

    private let defaults = UserDefaults.standard

    var theme: RenderOptions.Theme {
        get { RenderOptions.Theme(rawValue: defaults.string(forKey: "theme") ?? "") ?? .auto }
        set { defaults.set(newValue.rawValue, forKey: "theme"); changed() }
    }

    var typeface: RenderOptions.Typeface {
        get { RenderOptions.Typeface(rawValue: defaults.string(forKey: "typeface") ?? "") ?? .sans }
        set { defaults.set(newValue.rawValue, forKey: "typeface"); changed() }
    }

    var toolbar: RenderOptions.Toolbar {
        get { RenderOptions.Toolbar(rawValue: defaults.string(forKey: "toolbar") ?? "") ?? .bottom }
        set { defaults.set(newValue.rawValue, forKey: "toolbar"); changed() }
    }

    var renderOptions: RenderOptions { RenderOptions(theme: theme, typeface: typeface, toolbar: toolbar) }

    /// The smallest window that still fits the formatting bar: the standing-up bar needs some height.
    var minimumWindowSize: NSSize {
        NSSize(width: 600, height: toolbar == .left ? 560 : 320)
    }

    /// The window chrome follows the chosen theme too.
    var appearance: NSAppearance? {
        switch theme {
        case .auto: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    private func changed() {
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }
}
