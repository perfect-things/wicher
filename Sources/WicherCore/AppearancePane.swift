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
                SettingToggle("Show badges", isOn: $settings.listShowsBadges)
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
                SettingToggle("Show badges", isOn: $settings.iconsShowsBadges)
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

/// System / Light / Dark, each with its symbol.
private struct ThemePicker: View {
    @Binding var mode: AppearanceMode

    var body: some View {
        GlassSegmentedControl(
            accessibilityLabel: "Theme",
            segments: AppearanceMode.allCases.map { .init(value: $0, title: $0.title, image: Self.images[$0] ?? nil) },
            selection: $mode)
    }

    /// Made once: the control compares segment images by identity.
    private static let images = Dictionary(uniqueKeysWithValues: AppearanceMode.allCases.map {
        ($0, NSImage(systemSymbolName: $0.symbol, accessibilityDescription: nil))
    })
}
