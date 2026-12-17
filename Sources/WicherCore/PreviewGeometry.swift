import CoreGraphics

/// Where everything goes in one of the Appearance pane's previews: a
/// scaled-down slice of the display, with the switcher panel drawn to the
/// same metrics as the real one (`HUDMetrics`, `IconGridLayout`) times one
/// factor, `scale` = render width ÷ screen width. So the sliders' values
/// keep their proportions — 10 pt of padding is half of 20 pt next to the
/// icon — even though nothing is drawn at full size.
///
/// The content is fixed and fake: `itemCount` icons, one selected, with
/// grey bars for text. Coordinates are flipped (y down). `panel` is in the
/// render; everything else is relative to the panel's top-left corner.
struct PreviewGeometry: Equatable {
    /// A bar standing in for a line of text.
    struct Bar: Equatable {
        var frame: CGRect
        /// An app name (secondary label color), else a title.
        var secondary: Bool
        /// Drawn on the selection highlight, so its contrast takes the
        /// highlight's tint into account too.
        var onHighlight: Bool
    }

    let scale: CGFloat
    /// The whole render: margin, panel, margin, then `bottomReserve`.
    let size: CGSize
    let panel: CGRect
    let panelCornerRadius: CGFloat
    /// Nil when the layout draws none (Icons with zero padding).
    let highlight: CGRect?
    let highlightCornerRadius: CGFloat
    let icons: [CGRect]
    let bars: [Bar]
    /// The fake badge (`badgeLabel`, on `badgedIndex`'s icon), when shown.
    let badge: CGRect?

    /// Above the panel, and between it and `bottomReserve`.
    static let margin: CGFloat = 14
    /// The fake items: enough to read as a list without a tall render.
    static let listItemCount = 5
    static let iconsItemCount = 5
    /// As in the real panel, the second item is preselected.
    static let selectedIndex = 1
    /// The fake item with a Dock badge, and its label (Mail, "3").
    static let badgedIndex = 2
    static let badgeLabel = "3"
    /// Bars are a text line's height times this (roughly its x-height).
    static let barHeightFraction: CGFloat = 0.5
    static let minBarHeight: CGFloat = 1.5
    /// Each fake title's / app name's share of the room it has, so the rows
    /// look like different windows.
    static let titleFractions: [CGFloat] = [0.42, 0.66, 0.3, 0.52, 0.38]
    static let appFractions: [CGFloat] = [0.45, 0.6, 0.38, 0.72, 0.5]

    /// The List layout's preview, `width` wide, for a `screenWidth`-point
    /// display. `bottomReserve`: room left under the panel (the controls).
    static func list(_ metrics: HUDMetrics, width: CGFloat, screenWidth: CGFloat,
                     bottomReserve: CGFloat, showsBadges: Bool = false) -> PreviewGeometry {
        let s = scale(width: width, screenWidth: screenWidth)
        let m = metrics
        let count = listItemCount
        let panelSize = CGSize(width: m.panelWidth, height: 2 * m.listInset + CGFloat(count) * m.rowHeight)
        let rowWidth = m.panelWidth - 2 * m.listInset

        var icons: [CGRect] = []
        var bars: [Bar] = []
        for i in 0..<count {
            let rowY = m.listInset + CGFloat(i) * m.rowHeight
            let selected = i == selectedIndex
            func centered(_ x: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
                CGRect(x: m.listInset + x, y: rowY + (m.rowHeight - h) / 2, width: max(0, w), height: h)
            }
            var iconX = HUDMetrics.rowLeadingInset
            if m.appColumnWidth > 0 {
                // Right-aligned in its column, like the real app name.
                let w = m.appColumnWidth * appFractions[i % appFractions.count]
                let h = barHeight(m.appSize, scale: s)
                bars.append(Bar(frame: centered(iconX + m.appColumnWidth - w, w, h),
                                secondary: true, onHighlight: selected))
                iconX += m.appColumnWidth + HUDMetrics.appToIcon
            }
            icons.append(centered(iconX, m.iconSize, m.iconSize))
            let titleX = iconX + m.iconSize + HUDMetrics.iconToTitle
            let room = rowWidth - HUDMetrics.rowTrailingInset - titleX
            let h = barHeight(m.titleSize, scale: s)
            bars.append(Bar(frame: centered(titleX, room * titleFractions[i % titleFractions.count], h),
                            secondary: false, onHighlight: selected))
        }
        let highlight = CGRect(x: m.listInset, y: m.listInset + CGFloat(selectedIndex) * m.rowHeight,
                               width: rowWidth, height: m.rowHeight)
        return make(scale: s, width: width, bottomReserve: bottomReserve, panelSize: panelSize,
                    panelCornerRadius: m.panelCornerRadius, highlight: highlight,
                    highlightCornerRadius: m.rowCornerRadius, icons: icons, bars: bars,
                    badge: showsBadges ? badgeFrame(icons) : nil)
    }

    /// The Icons layout's preview; see `list`. The layout is made here, for
    /// `iconsItemCount` icons on a `screenWidth`-point display, so the
    /// shrink-to-fit rule applies as it would on screen.
    static func icons(iconSize: Int, padding: Int, textSize: Int, spacing: Int, width: CGFloat,
                      screenWidth: CGFloat, bottomReserve: CGFloat, showsBadges: Bool = false) -> PreviewGeometry {
        let s = scale(width: width, screenWidth: screenWidth)
        let layout = IconGridLayout.make(iconSize: iconSize, padding: padding, textSize: textSize,
                                         spacing: spacing, itemCount: iconsItemCount,
                                         maxPanelWidth: (screenWidth * IconGridLayout.maxScreenFraction).rounded(.down))
        // The image is centered on its cell; it overhangs a small padding.
        let icons = layout.cellFrames.map { cell in
            CGRect(x: cell.midX - layout.iconSize / 2, y: cell.midY - layout.iconSize / 2,
                   width: layout.iconSize, height: layout.iconSize)
        }
        let titleLine = layout.titleFrame(forItem: selectedIndex, textWidth: layout.cellSize * 2)
        let h = barHeight(layout.titleSize, scale: s)
        let title = Bar(frame: CGRect(x: titleLine.minX, y: titleLine.midY - h / 2,
                                      width: titleLine.width, height: h),
                        secondary: false, onHighlight: false)
        let highlight = layout.padding > 0 && layout.cellFrames.indices.contains(selectedIndex)
            ? layout.cellFrames[selectedIndex] : nil
        return make(scale: s, width: width, bottomReserve: bottomReserve, panelSize: layout.panelSize,
                    panelCornerRadius: layout.panelCornerRadius, highlight: highlight,
                    highlightCornerRadius: layout.highlightCornerRadius, icons: icons, bars: [title],
                    badge: showsBadges ? badgeFrame(icons) : nil)
    }

    /// Zero, so nothing is drawn, for a width or screen not known yet.
    /// The fake badge on `badgedIndex`'s icon, full size; one digit's text is
    /// well inside a circle, so its width needs no measuring.
    private static func badgeFrame(_ icons: [CGRect]) -> CGRect? {
        guard icons.indices.contains(badgedIndex) else { return nil }
        let icon = icons[badgedIndex]
        let size = BadgeGeometry.size(iconSize: icon.width, label: badgeLabel, textWidth: 0)
        return BadgeGeometry.frame(iconFrame: icon, size: size, flipped: true)
    }

    static func scale(width: CGFloat, screenWidth: CGFloat) -> CGFloat {
        guard width.isFinite, width > 0, screenWidth.isFinite, screenWidth > 0 else { return 0 }
        return width / screenWidth
    }

    /// A text line's bar height, in full-size points: at least
    /// `minBarHeight` once scaled.
    private static func barHeight(_ textSize: CGFloat, scale: CGFloat) -> CGFloat {
        let natural = textSize * barHeightFraction
        return scale > 0 ? max(natural, minBarHeight / scale) : natural
    }

    /// Scales the panel-relative, full-size parts and centers the panel.
    private static func make(scale s: CGFloat, width: CGFloat, bottomReserve: CGFloat, panelSize: CGSize,
                             panelCornerRadius: CGFloat, highlight: CGRect?, highlightCornerRadius: CGFloat,
                             icons: [CGRect], bars: [Bar], badge: CGRect?) -> PreviewGeometry {
        func scaled(_ r: CGRect) -> CGRect {
            CGRect(x: r.minX * s, y: r.minY * s, width: r.width * s, height: r.height * s)
        }
        let width = width.isFinite ? max(0, width) : 0
        let panel = CGRect(x: ((width - panelSize.width * s) / 2).rounded(), y: margin,
                           width: panelSize.width * s, height: panelSize.height * s)
        return PreviewGeometry(
            scale: s,
            size: CGSize(width: width, height: (panel.maxY + margin + bottomReserve).rounded(.up)),
            panel: panel,
            panelCornerRadius: panelCornerRadius * s,
            highlight: highlight.map(scaled),
            highlightCornerRadius: highlightCornerRadius * s,
            icons: icons.map(scaled),
            bars: bars.map { Bar(frame: scaled($0.frame), secondary: $0.secondary, onHighlight: $0.onHighlight) },
            badge: badge.map(scaled))
    }
}

/// The inputs of a layout's preview but its width: the sliders' values, the
/// display and the room for the controls. Equatable, so a preview redraws
/// only when one of them changes; `geometry(width:)` gives the rest.
struct PreviewSpec: Equatable {
    enum Sizes: Equatable {
        case list(HUDMetrics)
        case icons(iconSize: Int, padding: Int, textSize: Int, spacing: Int)
    }

    var sizes: Sizes
    var screenWidth: CGFloat
    var bottomReserve: CGFloat
    var showsBadges = false

    func geometry(width: CGFloat) -> PreviewGeometry {
        switch sizes {
        case let .list(metrics):
            .list(metrics, width: width, screenWidth: screenWidth, bottomReserve: bottomReserve,
                  showsBadges: showsBadges)
        case let .icons(iconSize, padding, textSize, spacing):
            .icons(iconSize: iconSize, padding: padding, textSize: textSize, spacing: spacing,
                   width: width, screenWidth: screenWidth, bottomReserve: bottomReserve,
                   showsBadges: showsBadges)
        }
    }

    /// Each of `count` side-by-side previews' width in `totalWidth`.
    static func renderWidth(total totalWidth: CGFloat, count: Int, spacing: CGFloat) -> CGFloat {
        guard totalWidth.isFinite, count > 0 else { return 0 }
        return max(0, ((totalWidth - spacing * CGFloat(count - 1)) / CGFloat(count)).rounded(.down))
    }
}
