import AppKit
import SwiftUI

/// systm's SegmentedControl, drawn natively. Sizes follow systm's `sm` variant.
/// - The white indicator glides to the choice (280ms), with no glide on first paint.
/// - One soft grey hover pill: fades in where the pointer enters, slides between segments (220ms),
///   darkens and shrinks a touch while pressed, fades out when the pointer leaves the control.
struct SystmSegmentedControl<Value: Hashable>: View {
    struct Segment: Identifiable {
        let value: Value
        var label: String?
        var icon: NSImage?
        var tooltip: String
        var id: Value { value }
    }

    let segments: [Segment]
    @Binding var selection: Value

    @State private var frames: [Value: CGRect] = [:]
    @State private var hovered: Value?
    @State private var hoverRect: CGRect = .zero
    @State private var hoverShown = false
    @State private var pressed = false
    @State private var ready = false
    @Environment(\.colorScheme) private var scheme

    private let pad: CGFloat = 3
    private let itemRadius: CGFloat = 6
    private let itemHeight: CGFloat = 26
    private let glide = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.28)
    private let hoverGlide = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.22)
    private let fade = Animation.timingCurve(0.2, 0, 0, 1, duration: 0.16)

    var body: some View {
        HStack(spacing: 2) { // a sliver of track between segments
            ForEach(segments) { segment in
                item(segment)
            }
        }
        .coordinateSpace(name: "segmented")
        .onPreferenceChange(SegmentFrames.self) { new in
            frames = new.reduce(into: [:]) { $0[$1.key as! Value] = $1.value }
            if !ready { DispatchQueue.main.async { ready = true } } // no glide on first paint
        }
        .background(alignment: .topLeading) { hoverPill }
        .background(alignment: .topLeading) { indicator }
        .padding(pad)
        .background(shape(itemRadius + pad).fill(palette.track)) // concentric: track = item + padding
        .onHover { inside in
            if !inside {
                withAnimation(fade) { hoverShown = false }
                hovered = nil
            }
        }
        .fixedSize()
    }

    // MARK: Moving shapes

    /// Selected: white, a hairline and a soft contact shadow; glides between items.
    @ViewBuilder private var indicator: some View {
        if let rect = frames[selection] {
            shape(itemRadius)
                .fill(palette.indicator)
                .overlay(shape(itemRadius).strokeBorder(palette.hairline, lineWidth: 0.5))
                .shadow(color: palette.shadow, radius: 1, y: 1)
                .frame(width: rect.width, height: rect.height)
                .offset(x: rect.minX, y: rect.minY)
                .animation(ready ? glide : nil, value: rect)
        }
    }

    /// Hover: one pill that follows the pointer. Sits under the indicator, like systm's z-order.
    private var hoverPill: some View {
        shape(itemRadius)
            .fill(pressed ? palette.pressed : palette.hover)
            .frame(width: hoverRect.width, height: hoverRect.height)
            .scaleEffect(pressed ? 0.97 : (hoverShown ? 1 : 0.96))
            .opacity(hoverShown ? 1 : 0)
            .offset(x: hoverRect.minX, y: hoverRect.minY)
            .animation(.easeOut(duration: 0.12), value: pressed)
    }

    private func enter(_ value: Value) {
        guard let rect = frames[value] else { return }
        hovered = value
        if hoverShown {
            withAnimation(hoverGlide) { hoverRect = rect } // slide from the last segment
        } else {
            hoverRect = rect // appear in place rather than sliding from the last spot
            withAnimation(fade) { hoverShown = true }
        }
    }

    // MARK: Segments

    private func item(_ segment: Segment) -> some View {
        let isOn = segment.value == selection
        let isHovered = hovered == segment.value
        return content(segment)
            .foregroundStyle(isOn ? palette.fg : isHovered ? palette.fgMuted : palette.fgSubtle)
            .animation(.timingCurve(0.2, 0, 0, 1, duration: 0.22), value: isOn)
            .animation(.timingCurve(0.2, 0, 0, 1, duration: 0.22), value: isHovered)
            .frame(width: segment.label == nil ? itemHeight : nil, height: itemHeight)
            .contentShape(Rectangle())
            .background(GeometryReader { geo in
                Color.clear.preference(key: SegmentFrames.self,
                                       value: [AnyHashable(segment.value): geo.frame(in: .named("segmented"))])
            })
            .onContinuousHover { phase in
                if case .active = phase, hovered != segment.value { enter(segment.value) }
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in if !pressed { pressed = true } }
                    .onEnded { _ in
                        pressed = false
                        selection = segment.value // the indicator glides on its own
                    }
            )
            .help(segment.tooltip)
            .accessibilityElement()
            .accessibilityLabel(segment.label ?? segment.tooltip)
            .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { selection = segment.value }
    }

    @ViewBuilder
    private func content(_ segment: Segment) -> some View {
        if let icon = segment.icon {
            Image(nsImage: icon).renderingMode(.template).frame(width: 16, height: 16)
        } else if let label = segment.label {
            Text(label)
                .font(.custom("Geist", size: 12).weight(.medium))
                .padding(.horizontal, 10)
        }
    }

    private func shape(_ radius: CGFloat) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: radius, style: .continuous) // smoothed corners, like systm's 60%
    }

    private var palette: SystmPalette { scheme == .dark ? .dark : .light }
}

private struct SegmentFrames: PreferenceKey {
    static let defaultValue: [AnyHashable: CGRect] = [:]
    static func reduce(value: inout [AnyHashable: CGRect], nextValue: () -> [AnyHashable: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

/// systm tokens for the segmented control, light and dark.
private struct SystmPalette {
    let track, indicator, hairline, shadow, hover, pressed, fg, fgMuted, fgSubtle: Color

    static let light = SystmPalette(
        track: Color(white: 0.953), indicator: .white,
        hairline: .black.opacity(0.08), shadow: .black.opacity(0.08),
        hover: .black.opacity(0.05), pressed: .black.opacity(0.09),
        fg: Color(white: 0.13), fgMuted: Color(white: 0.4), fgSubtle: Color(white: 0.55))

    static let dark = SystmPalette(
        track: Color(white: 0.155), indicator: Color(white: 0.255),
        hairline: .white.opacity(0.08), shadow: .black.opacity(0.4),
        hover: .white.opacity(0.06), pressed: .white.opacity(0.1),
        fg: Color(white: 0.93), fgMuted: Color(white: 0.7), fgSubtle: Color(white: 0.5))
}

extension NSImage {
    /// A Moji SVG as a template image, so it takes the segment's text colour.
    static func moji(_ svg: String) -> NSImage? {
        guard let image = NSImage(data: Data(svg.utf8)) else { return nil }
        image.size = NSSize(width: 16, height: 16)
        image.isTemplate = true
        return image
    }
}
