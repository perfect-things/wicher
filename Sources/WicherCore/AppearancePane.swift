import AppKit
import SwiftUI

// Settings → Appearance.

struct AppearancePane: View {
    @Bindable private var settings = Settings.shared
    @State private var listScale: CGFloat = 0
    @State private var iconsScale: CGFloat = 0

    var body: some View {
        SettingsForm {
            SettingsSection {
                LabeledContent {
                    ThemePicker(mode: $settings.appearanceMode).fixedSize()
                } label: {
                    SettingLabel("Theme")
                }
            }

            SettingsSection {
                LayoutPreviews(layout: .list, scale: $listScale)
                    .padding(.bottom, LayoutPreviews.bottomSpace)
                ValueSlider(title: "Icon size", value: $settings.iconSize,
                            range: HUDMetrics.iconRange, unit: "pt")
                ValueSlider(title: "Row padding", value: $settings.rowPadding,
                            range: HUDMetrics.paddingRange, unit: "pt")
                ValueSlider(title: "Panel width", info: "A share of the screen's width.",
                            value: $settings.panelWidthPercent,
                            range: HUDMetrics.widthPercentRange, step: 5, unit: "%")
                ValueSlider(title: "Text size", value: $settings.textSize,
                            range: HUDMetrics.textRange, unit: "pt")
                SettingToggle("Show app names on the left", isOn: $settings.showAppNames)
            } header: {
                ResettableHeader(title: "List", caption: Self.scaleCaption(listScale),
                                 isDefault: settings.isListLayoutDefault, reset: settings.resetListLayout)
            }

            SettingsSection {
                LayoutPreviews(layout: .icons, scale: $iconsScale)
                    .padding(.bottom, LayoutPreviews.bottomSpace)
                ValueSlider(title: "Icon size",
                            info: "Icons shrink to fit when there are too many for the screen.",
                            value: $settings.gridIconSize, range: IconGridLayout.iconRange, unit: "pt")
                ValueSlider(title: "Icon padding", value: $settings.gridIconPadding,
                            range: IconGridLayout.paddingRange, unit: "pt")
                ValueSlider(title: "Icon spacing", value: $settings.gridIconSpacing,
                            range: IconGridLayout.spacingRange, unit: "pt")
                ValueSlider(title: "Text size", value: $settings.gridTextSize,
                            range: IconGridLayout.textRange, unit: "pt")
            } header: {
                ResettableHeader(title: "Icons", caption: Self.scaleCaption(iconsScale),
                                 isDefault: settings.isIconsLayoutDefault, reset: settings.resetIconsLayout)
            }
        }
        .background(PreviewScreenTracker().frame(width: 0, height: 0))
    }

    static func scaleCaption(_ scale: CGFloat) -> String? {
        scale > 0 ? "Previews at \(Int((scale * 100).rounded()))% of your display" : nil
    }
}

/// A section title with a reset button at its end, shown once a value in
/// the section differs from its default. Hidden rather than removed, so the
/// header keeps its height and the boxes below don't jump.
private struct ResettableHeader: View {
    let title: String
    var caption: String?
    let isDefault: Bool
    let reset: () -> Void

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            if let caption {
                Text(caption)
                    .font(.caption)
                    .fontWeight(.regular)
                    .foregroundStyle(.secondary)
            }
            Button("Reset \(title) to default", systemImage: "arrow.counterclockwise", action: reset)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Reset to default")
                .opacity(isDefault ? 0 : 1)
                .disabled(isDefault)
                .accessibilityHidden(isDefault)
        }
    }
}

/// System / Light / Dark as a segmented control with a symbol and a title in
/// each segment. AppKit's: SwiftUI's segmented Picker drops the images.
private struct ThemePicker: NSViewRepresentable {
    @Binding var mode: AppearanceMode

    func makeNSView(context: Context) -> NSSegmentedControl {
        let modes = AppearanceMode.allCases
        let control = NSSegmentedControl(labels: modes.map(\.title), trackingMode: .selectOne,
                                         target: context.coordinator, action: #selector(Coordinator.changed(_:)))
        for (i, mode) in modes.enumerated() {
            control.setImage(NSImage(systemSymbolName: mode.symbol, accessibilityDescription: nil), forSegment: i)
            control.setImageScaling(.scaleProportionallyDown, forSegment: i)
        }
        control.setAccessibilityLabel("Theme")
        return control
    }

    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        context.coordinator.mode = $mode
        let index = AppearanceMode.allCases.firstIndex(of: mode) ?? 0
        if control.selectedSegment != index { control.selectedSegment = index }
    }

    func makeCoordinator() -> Coordinator { Coordinator(mode: $mode) }

    @MainActor final class Coordinator: NSObject {
        var mode: Binding<AppearanceMode>
        init(mode: Binding<AppearanceMode>) { self.mode = mode }

        @objc func changed(_ control: NSSegmentedControl) {
            let modes = AppearanceMode.allCases
            guard modes.indices.contains(control.selectedSegment) else { return }
            mode.wrappedValue = modes[control.selectedSegment]
        }
    }
}
