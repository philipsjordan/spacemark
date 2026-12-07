import SpacemarkAssets
import SwiftUI

/// First-run setup, also reachable as Settings (⌘,). Each switch acts straight away.
struct SetupView: View {
    @State private var openAtLogin = LoginItem.isEnabled
    @State private var loginNeedsApproval = LoginItem.needsApproval
    @State private var isDefault = DefaultApp.isSpacemark
    @State private var currentApp = DefaultApp.currentAppName
    @State private var error: String?
    @State private var typeface = ViewerPrefs.shared.typeface
    @State private var theme = ViewerPrefs.shared.theme
    @State private var toolbar = ViewerPrefs.shared.toolbar

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Spacemark")
                        .font(.system(size: 17, weight: .semibold))
                    Text("Select a Markdown file in Finder and press Space.")
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.bottom, 20)

            VStack(spacing: 0) {
                row(title: "Open Markdown files with Spacemark",
                    detail: isDefault ? "Double-click opens .md files here." : "Now: \(currentApp ?? "no app set"). Space works either way.",
                    isOn: Binding(get: { isDefault }, set: setDefault))
                Divider().padding(.leading, 12)
                row(title: "Open at login",
                    detail: loginNeedsApproval
                        ? "Allow Spacemark in System Settings → General → Login Items."
                        : "Runs hidden in the background so files open instantly.",
                    isOn: Binding(get: { openAtLogin }, set: setLogin))
            }
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.background))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.separator.opacity(0.6)))

            // Reading: the look of every document window (also under View and the … menu)
            VStack(spacing: 0) {
                pickerRow(title: "Typeface", detail: typeface == .sans ? "Geist" : "Geist Serif") {
                    SystmSegmentedControl(segments: typefaceSegments, selection: Binding(get: { typeface }, set: {
                        typeface = $0; ViewerPrefs.shared.typeface = $0
                    }))
                }
                Divider().padding(.leading, 12)
                pickerRow(title: "Appearance", detail: ["System", "Light", "Dark"][[RenderOptions.Theme.auto, .light, .dark].firstIndex(of: theme) ?? 0]) {
                    SystmSegmentedControl(segments: [
                        .init(value: .auto, icon: .moji(MojiIcons.monitor1), tooltip: "Follow the system"),
                        .init(value: .light, icon: .moji(MojiIcons.sun), tooltip: "Light"),
                        .init(value: .dark, icon: .moji(MojiIcons.moon), tooltip: "Dark"),
                    ], selection: Binding(get: { theme }, set: { theme = $0; ViewerPrefs.shared.theme = $0 }))
                }
                Divider().padding(.leading, 12)
                pickerRow(title: "Toolbar", detail: toolbar == .bottom ? "Along the bottom" : "Standing up on the left") {
                    SystmSegmentedControl(segments: [
                        .init(value: .bottom, label: "Bottom", tooltip: "Along the bottom of the page"),
                        .init(value: .left, label: "Left", tooltip: "Vertical, on the left"),
                    ], selection: Binding(get: { toolbar }, set: { toolbar = $0; ViewerPrefs.shared.toolbar = $0 }))
                }
            }
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.background))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.separator.opacity(0.6)))
            .padding(.top, 12)
            .onReceive(NotificationCenter.default.publisher(for: ViewerPrefs.didChange)) { _ in
                typeface = ViewerPrefs.shared.typeface
                theme = ViewerPrefs.shared.theme
                toolbar = ViewerPrefs.shared.toolbar
            }

            if let error {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .padding(.top, 8)
            }

            Text("No Space preview? Turn on Spacemark under System Settings → General → Login Items & Extensions → Quick Look.")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)

            HStack {
                Button("Quick Look settings…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.ExtensionsPreferences?extensionPointIdentifier=com.apple.quicklook.preview") {
                        NSWorkspace.shared.open(url)
                    }
                }
                Spacer()
                Button("Done") { NSApp.keyWindow?.performClose(nil) }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 16)
        }
        .font(.system(size: 13))
        .padding(.horizontal, 24)
        .padding(.top, 28)
        .padding(.bottom, 20)
        .frame(width: 440)
        .background(Color(nsColor: .windowBackgroundColor))
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
    }

    private func row(title: String, detail: String, isOn: Binding<Bool>) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: isOn)
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var typefaceSegments: [SystmSegmentedControl<RenderOptions.Typeface>.Segment] {
        if let sans = MojiIcons.typefaceSans.flatMap(NSImage.moji), let serif = MojiIcons.typefaceSerif.flatMap(NSImage.moji) {
            return [.init(value: .sans, icon: sans, tooltip: "Sans (Geist)"), .init(value: .serif, icon: serif, tooltip: "Serif (Geist Serif)")]
        }
        return [.init(value: .sans, label: "Sans", tooltip: "Geist"), .init(value: .serif, label: "Serif", tooltip: "Geist Serif")]
    }

    private func pickerRow<Control: View>(title: String, detail: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            control()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func refresh() {
        openAtLogin = LoginItem.isEnabled
        loginNeedsApproval = LoginItem.needsApproval
        isDefault = DefaultApp.isSpacemark
        currentApp = DefaultApp.currentAppName
    }

    private func setLogin(_ on: Bool) {
        do {
            try LoginItem.set(on)
            error = nil
        } catch {
            self.error = "Couldn't change the login item: \(error.localizedDescription)"
        }
        refresh()
    }

    private func setDefault(_ on: Bool) {
        isDefault = on
        Task { @MainActor in
            do {
                try await DefaultApp.set(on)
                error = nil
            } catch {
                self.error = "Couldn't change the default app: \(error.localizedDescription)"
            }
            refresh()
        }
    }
}
