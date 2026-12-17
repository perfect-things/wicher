import AppKit
import SwiftUI

// Rows shared by the Settings panes.

/// A color well whose color panel sets the opacity too, and a clear button
/// that takes the tint to 0% — no tint at all.
struct TintWell: View {
    let title: String
    @Binding var tint: Tint

    /// A small control's well: the representable would take all it's offered.
    static let wellSize = CGSize(width: 34, height: 18)

    var body: some View {
        HStack(spacing: 4) {
            CheckerColorWell.Representable(title: title, color: color)
                .frame(width: Self.wellSize.width, height: Self.wellSize.height)
                .help("\(tint.opacity) %")
            // Hidden, not removed, when there's nothing to clear, so the
            // columns don't shift.
            Button("Clear \(title)", systemImage: "xmark.circle.fill") { tint.opacity = 0 }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("No tint")
                .opacity(tint.opacity == 0 ? 0 : 1)
                .disabled(tint.opacity == 0)
                .accessibilityHidden(tint.opacity == 0)
        }
    }

    private var color: Binding<NSColor> {
        Binding(get: { tint.color.nsColor.withAlphaComponent(tint.alpha) },
                set: { picked in
                    let rgb = RGBColor(picked)
                    var opacity = Int(((picked.usingColorSpace(.sRGB)?.alphaComponent ?? 1) * 100).rounded())
                    // A cleared tint hands the panel a transparent color, and
                    // picking another color would keep it invisible: a new
                    // color on a cleared tint comes in opaque.
                    if opacity == 0, tint.opacity == 0, !rgb.isClose(to: tint.color) { opacity = 100 }
                    tint = Tint(color: rgb, opacity: opacity)
                })
    }
}

/// A color well that shows a translucent color as one swatch over a
/// checkerboard, not AppKit's diagonal split into opaque and translucent.
/// SwiftUI's `ColorPicker` can't change that, and the well draws itself with
/// SwiftUI inside (`drawWell(inside:)` is never called), so the swatch is a
/// view laid over the well's own, which keeps the well's ring, clicks and
/// color panel.
final class CheckerColorWell: NSColorWell {
    /// The well's own swatch sits this far inside its bounds (measured; the
    /// ring around it is the well's).
    private static let swatchInset: CGFloat = 3

    private let swatch = Swatch()

    override init(frame: NSRect) {
        super.init(frame: frame)
        addSubview(swatch)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var color: NSColor {
        didSet { swatch.color = color }
    }

    override func layout() {
        super.layout()
        // On top of the well's hosting view, which may be (re)added later.
        if subviews.last !== swatch { addSubview(swatch, positioned: .above, relativeTo: nil) }
        swatch.frame = bounds.insetBy(dx: Self.swatchInset, dy: Self.swatchInset)
    }

    private final class Swatch: NSView {
        var color: NSColor = .clear {
            didSet { needsDisplay = true }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func draw(_ dirtyRect: NSRect) {
            NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).addClip()
            NSColor.white.setFill()
            bounds.fill()
            NSColor(white: 0.78, alpha: 1).setFill()
            let side: CGFloat = 4
            for row in 0..<Int((bounds.height / side).rounded(.up)) {
                for column in stride(from: row % 2, to: Int((bounds.width / side).rounded(.up)), by: 2) {
                    NSRect(x: CGFloat(column) * side, y: CGFloat(row) * side, width: side, height: side).fill()
                }
            }
            color.setFill()
            bounds.fill(using: .sourceOver)
        }
    }

    struct Representable: NSViewRepresentable {
        let title: String
        @Binding var color: NSColor

        func makeNSView(context: Context) -> CheckerColorWell {
            let well = CheckerColorWell()
            well.supportsAlpha = true
            well.target = context.coordinator
            well.action = #selector(Coordinator.colorChanged(_:))
            return well
        }

        func updateNSView(_ well: CheckerColorWell, context: Context) {
            context.coordinator.color = $color
            well.setAccessibilityLabel(title)
            if well.color != color { well.color = color }
        }

        func makeCoordinator() -> Coordinator { Coordinator(color: $color) }

        @MainActor final class Coordinator: NSObject {
            var color: Binding<NSColor>
            init(color: Binding<NSColor>) { self.color = color }
            @objc func colorChanged(_ well: NSColorWell) { color.wrappedValue = well.color }
        }
    }
}

/// A labelled slider with its value printed beside it.
struct ValueSlider: View {
    let title: String
    var subtitle: String?
    var info: String?
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step = 1
    let unit: String

    var body: some View {
        LabeledContent {
            HStack(spacing: 10) {
                // Snapped here, not with `Slider(step:)`, which draws tick marks.
                Slider(value: $value[sliderStep: step],
                       in: Double(range.lowerBound)...Double(range.upperBound))
                    .labelsHidden()
                    .frame(minWidth: 120, maxWidth: 220)
                Text("\(value) \(unit)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 64, alignment: .trailing)
            }
        } label: {
            SettingLabel(title, hint: subtitle, info: info)
        }
    }
}

private extension Int {
    /// The value as a slider position; set, it snaps to a multiple of `step`
    /// and writes only when that differs, so a drag doesn't write (and post)
    /// once per pixel.
    subscript(sliderStep step: Int) -> Double {
        get { Double(self) }
        set {
            let snapped = Int((newValue / Double(step)).rounded()) * step
            if snapped != self { self = snapped }
        }
    }
}

/// A setting's title with an optional hint under it — spaced and leaded more
/// generously than a grouped Form's built-in subtitle — and an optional info
/// button beside it for text that shouldn't take up a line.
struct SettingLabel: View {
    let title: String
    let hint: String?
    let info: String?

    init(_ title: String, hint: String? = nil, info: String? = nil) {
        self.title = title
        self.hint = hint
        self.info = info
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Text(title)
                if let info { InfoButton(text: info) }
            }
            if let hint {
                Text(hint)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineSpacing(2.5)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, hint == nil ? 0 : 2)
    }
}

/// An ⓘ that shows `text` as a tooltip on hover, and in a popover when
/// clicked or pressed with Space (a tooltip can't be opened from the
/// keyboard). VoiceOver reads the text as the button's help.
struct InfoButton: View {
    let text: String
    @State private var isShown = false

    var body: some View {
        Button { isShown.toggle() } label: {
            Image(systemName: "info.circle")
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .help(text)
        .accessibilityLabel("More Info")
        .popover(isPresented: $isShown, arrowEdge: .bottom) {
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 240, alignment: .leading)
                .padding(12)
        }
    }
}

/// A switch sized to sit beside the Form's sliders and pop-ups: regular is
/// too big next to them, the Form's default mini too small.
struct SettingToggle: View {
    let title: String
    var hint: String?
    @Binding var isOn: Bool

    init(_ title: String, hint: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.hint = hint
        self._isOn = isOn
    }

    var body: some View {
        Toggle(isOn: $isOn) { SettingLabel(title, hint: hint) }
            .toggleStyle(SettingsToggleStyle())
    }
}

// MARK: - Grouped layout

/// The panes' scrolling column of boxes. It stands in for
/// `Form { … }.formStyle(.grouped)`, which looks the same but caps its column's
/// width: in a wide window its boxes sat in the middle with wide margins, and
/// widening one row (which a Form allows) left its separators behind.
/// This spans the whole pane, at any width.
struct SettingsForm<Content: View>: View {
    @ViewBuilder var content: Content

    /// Around the column, and between a box's edge and its rows.
    static var margin: CGFloat { 20 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) { content }
                .padding(.horizontal, Self.margin)
                .padding(.top, 12)
                .padding(.bottom, Self.margin)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .labeledContentStyle(SettingsRowStyle())
    }
}

/// A titled box of rows with a separator between rows, like a grouped Form's
/// Section. Header and footer sit outside the box, aligned with its rows.
struct SettingsSection<Content: View, Header: View, Footer: View>: View {
    @ViewBuilder var content: Content
    @ViewBuilder var header: Header
    @ViewBuilder var footer: Footer

    /// Between a box's edge and its rows' content.
    static var inset: CGFloat { 10 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
                .font(.headline)
                .padding(.horizontal, Self.inset)
            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(rows) { row in
                        if row.id != rows.first?.id {
                            Divider().padding(.horizontal, Self.inset)
                        }
                        row
                            .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
                            .padding(.horizontal, Self.inset)
                            .padding(.vertical, 8)
                    }
                }
            }
            .padding(.vertical, 2)
            .background(.quinary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(.separator.opacity(0.5), lineWidth: 0.5)
            }
            footer
        }
    }
}

extension SettingsSection where Header == EmptyView, Footer == EmptyView {
    init(@ViewBuilder content: () -> Content) {
        self.init(content: content, header: { EmptyView() }, footer: { EmptyView() })
    }
}

extension SettingsSection where Footer == EmptyView {
    init(@ViewBuilder content: () -> Content, @ViewBuilder header: () -> Header) {
        self.init(content: content, header: header, footer: { EmptyView() })
    }
}

extension SettingsSection where Header == Text, Footer == EmptyView {
    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.init(content: content, header: { Text(title) }, footer: { EmptyView() })
    }
}

/// A row's two sides, label and control, centered on the label's first line
/// (so a hint under the label doesn't push the control down).
extension VerticalAlignment {
    private enum SettingsRowAlignment: AlignmentID {
        /// The middle of a 13 pt line's height, for a label.
        static func defaultValue(in d: ViewDimensions) -> CGFloat { d[.top] + 8 }
    }

    static let settingsRow = VerticalAlignment(SettingsRowAlignment.self)
}

/// Label at the leading edge, control at the trailing edge, as in a grouped
/// Form.
struct SettingsRowStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .settingsRow, spacing: 16) {
            configuration.label
                .frame(maxWidth: .infinity, alignment: .leading)
            configuration.content
                .alignmentGuide(.settingsRow) { $0[VerticalAlignment.center] }
        }
    }
}

/// A switch at the trailing edge of its row, its label at the leading one.
struct SettingsToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        LabeledContent {
            // Small: regular is too big beside the sliders and pop-ups.
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        } label: {
            configuration.label
        }
    }
}
