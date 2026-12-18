import AppKit

/// Resolved pixel metrics for the switcher, derived from the user's sliders:
/// icon size, text size, row padding, and the panel's width as a share of
/// the screen's. Row padding is the vertical space above/below
/// the row content. Rows are packed with zero inter-row spacing; density is
/// controlled entirely by padding.
///
/// Corners are concentric: the selection highlight sits `listInset` in from
/// every edge of the panel, so its radius is the panel's minus that inset —
/// the same curve, offset — rather than an unrelated number.
struct HUDMetrics: Equatable {
    let iconSize: CGFloat
    let titleSize: CGFloat
    let appSize: CGFloat
    let rowHeight: CGFloat
    /// The gap between the main group and the bottom one; the line is in its middle.
    let separatorHeight: CGFloat
    let panelWidth: CGFloat
    /// Width of the right-aligned app-name column left of the icon:
    /// `appColumnFraction` of the panel, or zero when app names are turned
    /// off (`Settings.showAppNames`).
    let appColumnWidth: CGFloat
    let panelCornerRadius: CGFloat
    /// Gap between the panel edge and the rows, the same on all four sides.
    let listInset: CGFloat
    let rowCornerRadius: CGFloat
    /// Transparent space between the panel window's edge and the visible
    /// panel. Liquid Glass renders a soft edge slightly *outside* its bounds;
    /// with the window cut flush to the glass, the window's square corners
    /// clipped that edge into visible patches. Regular glass (the Glass style)
    /// also casts a soft shadow offset downward that fades out ~40 pt below
    /// it: at 24 pt the window cut it off into a hard-edged band.
    let windowMargin: CGFloat
    /// The panel window's size for a given visible panel height.
    func windowSize(panelHeight: CGFloat) -> CGSize {
        CGSize(width: panelWidth + 2 * windowMargin, height: panelHeight + 2 * windowMargin)
    }

    static let defaultPanelCornerRadius: CGFloat = 24
    static let defaultListInset: CGFloat = 8

    static let iconRange: ClosedRange<Int> = 16...56
    static let textRange: ClosedRange<Int> = 10...32
    static let paddingRange: ClosedRange<Int> = 0...40
    /// The panel's width, as a percentage of the screen's.
    static let widthPercentRange: ClosedRange<Int> = 20...95
    static let defaultWidthPercent = 40
    /// Before the width followed the screen, it followed the icon size:
    /// this many points, times a percentage (see `widthPercent(fromLegacyScale:)`).
    static func legacyBaseWidth(iconSize: Int) -> CGFloat {
        max(520, 440 + CGFloat(iconSize.clamped(to: iconRange)) * 6)
    }

    /// The share of a `screenWidth`-point screen that the old icon-derived
    /// width, scaled by `scale` percent, took up — what a stored old value
    /// becomes.
    static func widthPercent(fromLegacyScale scale: Int, iconSize: Int, screenWidth: CGFloat) -> Int {
        guard screenWidth > 0 else { return defaultWidthPercent }
        let width = legacyBaseWidth(iconSize: iconSize) * CGFloat(scale) / 100
        return Int((width / screenWidth * 100).rounded()).clamped(to: widthPercentRange)
    }

    /// Horizontal layout of a row (see `SwitcherRowView`).
    static let rowLeadingInset: CGFloat = 14
    static let rowTrailingInset: CGFloat = 16
    static let appToIcon: CGFloat = 10
    static let iconToTitle: CGFloat = 12
    /// Between the title and a bottom-group row's note.
    static let titleToNote: CGFloat = 10
    /// The note never takes more than this share of the row.
    static let maxNoteFraction: CGFloat = 0.3
    /// Share of the panel width given to the app-name column, so it keeps
    /// its proportion however wide or narrow the panel is.
    static let appColumnFraction: CGFloat = 0.25
    /// However narrow the width scale, a title keeps at least this much room.
    static let minTitleWidth: CGFloat = 120

    /// `widthPercent` of `screenWidth` (points) is the panel's width; never
    /// so narrow that a title has less than `minTitleWidth`.
    static func make(iconSize: Int, textSize: Int, rowPadding: Int, widthPercent: Int = defaultWidthPercent,
                     screenWidth: CGFloat = 1440, showAppNames: Bool = true) -> HUDMetrics {
        let i = CGFloat(iconSize.clamped(to: iconRange))
        let t = CGFloat(textSize.clamped(to: textRange))
        let pad = CGFloat(rowPadding.clamped(to: paddingRange))
        let share = CGFloat(widthPercent.clamped(to: widthPercentRange)) / 100
        // Everything in a row but the app column and the title, plus the list
        // inset either side; the narrowest panel still fits a minimum title.
        let fixed = 2 * defaultListInset + rowLeadingInset + (showAppNames ? appToIcon : 0)
            + i + iconToTitle + rowTrailingInset
        let minWidth = showAppNames
            ? ((fixed + minTitleWidth) / (1 - appColumnFraction)).rounded(.up)
            : fixed + minTitleWidth
        let panelWidth = max(minWidth, (max(0, screenWidth) * share).rounded())
        let content = max(i, t)
        let rowHeight = content + pad * 2
        return HUDMetrics(
            iconSize: i,
            titleSize: t,
            appSize: max(10, (t * 0.82).rounded()),
            rowHeight: rowHeight,
            separatorHeight: max(9, (t * 0.75).rounded()),
            panelWidth: panelWidth,
            appColumnWidth: showAppNames ? (panelWidth * appColumnFraction).rounded(.down) : 0,
            panelCornerRadius: defaultPanelCornerRadius,
            listInset: defaultListInset,
            // Concentric with the panel, but never more than a capsule.
            rowCornerRadius: min(defaultPanelCornerRadius - defaultListInset, rowHeight / 2),
            windowMargin: glassWindowMargin
        )
    }

    static let glassWindowMargin: CGFloat = 48
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
