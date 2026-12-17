import XCTest
@testable import WicherCore

final class HUDMetricsTests: XCTestCase {
    func testClampsBelowRanges() {
        let m = HUDMetrics.make(iconSize: 0, textSize: 0, rowPadding: -5)
        XCTAssertEqual(m.iconSize, 16)
        XCTAssertEqual(m.titleSize, 10)
        XCTAssertEqual(m.rowHeight, 16)        // max(16, 10) + 0 padding
        XCTAssertEqual(m.appSize, 10)          // floor of 10
        XCTAssertEqual(m.separatorHeight, 9)   // floor of 9
        XCTAssertEqual(m.panelWidth, 576)      // 40% of 1440, whatever the icon size
        XCTAssertEqual(m.appColumnWidth, 144)  // 25% of 576
    }

    func testClampsAboveRanges() {
        let m = HUDMetrics.make(iconSize: 500, textSize: 500, rowPadding: 500)
        XCTAssertEqual(m.iconSize, 56)
        XCTAssertEqual(m.titleSize, 32)
        XCTAssertEqual(m.rowHeight, 56 + 40 * 2)
        XCTAssertEqual(m.appSize, 26)          // 32 * 0.82, rounded
        XCTAssertEqual(m.separatorHeight, 24)  // 32 * 0.75
        XCTAssertEqual(m.panelWidth, 576)      // 40% of 1440, whatever the icon size
        XCTAssertEqual(m.appColumnWidth, 144)  // 25% of 576
    }

    func testRangeBoundsPassThrough() {
        let lo = HUDMetrics.make(iconSize: HUDMetrics.iconRange.lowerBound,
                                 textSize: HUDMetrics.textRange.lowerBound,
                                 rowPadding: HUDMetrics.paddingRange.lowerBound)
        XCTAssertEqual(lo.iconSize, 16)
        XCTAssertEqual(lo.titleSize, 10)
        XCTAssertEqual(lo.rowHeight, 16)

        let hi = HUDMetrics.make(iconSize: HUDMetrics.iconRange.upperBound,
                                 textSize: HUDMetrics.textRange.upperBound,
                                 rowPadding: HUDMetrics.paddingRange.upperBound)
        XCTAssertEqual(hi.iconSize, 56)
        XCTAssertEqual(hi.titleSize, 32)
        XCTAssertEqual(hi.rowHeight, 136)
    }

    func testTextTallerThanIconDrivesRowHeight() {
        let m = HUDMetrics.make(iconSize: 16, textSize: 30, rowPadding: 4)
        XCTAssertEqual(m.rowHeight, 30 + 8)
    }

    func testHighlightCornersAreConcentricWithPanel() {
        let m = HUDMetrics.make(iconSize: 32, textSize: 16, rowPadding: 7)
        XCTAssertEqual(m.rowCornerRadius + m.listInset, m.panelCornerRadius)
    }

    func testHighlightRadiusNeverExceedsACapsule() {
        let tight = HUDMetrics.make(iconSize: 16, textSize: 10, rowPadding: 0)
        XCTAssertEqual(tight.rowCornerRadius, tight.rowHeight / 2)
    }

    func testWindowAddsMarginOnEverySide() {
        let m = HUDMetrics.make(iconSize: 32, textSize: 16, rowPadding: 7)
        XCTAssertEqual(m.windowSize(panelHeight: 100),
                       CGSize(width: m.panelWidth + 2 * m.windowMargin, height: 100 + 2 * m.windowMargin))
    }

    func testHidingAppNamesDropsTheColumnOnly() {
        let on = HUDMetrics.make(iconSize: 32, textSize: 16, rowPadding: 7)
        let off = HUDMetrics.make(iconSize: 32, textSize: 16, rowPadding: 7, showAppNames: false)
        XCTAssertEqual(off.appColumnWidth, 0)
        XCTAssertEqual(off.panelWidth, on.panelWidth)
        XCTAssertEqual(off.rowHeight, on.rowHeight)
        XCTAssertNotEqual(on, off, "a toggle must rebuild the row pool")
    }

    func testWidthIsAShareOfTheScreen() {
        let base = HUDMetrics.make(iconSize: 32, textSize: 16, rowPadding: 7)
        XCTAssertEqual(base.panelWidth, (1440 * CGFloat(HUDMetrics.defaultWidthPercent) / 100).rounded())
        let wide = HUDMetrics.make(iconSize: 32, textSize: 16, rowPadding: 7, widthPercent: 85, screenWidth: 1728)
        XCTAssertEqual(wide.panelWidth, (1728 * 0.85).rounded())
        let bigIcons = HUDMetrics.make(iconSize: 56, textSize: 16, rowPadding: 7, widthPercent: 85, screenWidth: 1728)
        XCTAssertEqual(bigIcons.panelWidth, wide.panelWidth, "no longer follows the icon size")
        XCTAssertEqual(HUDMetrics.make(iconSize: 32, textSize: 16, rowPadding: 7, widthPercent: 500).panelWidth,
                       (1440 * 0.95).rounded(), "clamped")
        XCTAssertEqual(wide.appColumnWidth, (wide.panelWidth / 4).rounded(.down))   // keeps its share
    }

    /// An old value (a share of the icon-derived width) becomes the share of
    /// the screen that width took up.
    func testLegacyWidthScaleConverts() {
        // 44 pt icons: 704 pt base; 85% of it is 598.4 pt, 35% of 1728.
        XCTAssertEqual(HUDMetrics.widthPercent(fromLegacyScale: 85, iconSize: 44, screenWidth: 1728), 35)
        XCTAssertEqual(HUDMetrics.widthPercent(fromLegacyScale: 150, iconSize: 56, screenWidth: 800), 95, "clamped")
        XCTAssertEqual(HUDMetrics.widthPercent(fromLegacyScale: 30, iconSize: 16, screenWidth: 2560), 20, "clamped")
        XCTAssertEqual(HUDMetrics.widthPercent(fromLegacyScale: 85, iconSize: 44, screenWidth: 0),
                       HUDMetrics.defaultWidthPercent)
    }

    func testNarrowestWidthStillLeavesRoomForATitle() {
        for names in [true, false] {
            let m = HUDMetrics.make(iconSize: 56, textSize: 16, rowPadding: 7, widthPercent: 0, screenWidth: 400,
                                    showAppNames: names)
            let used = 2 * m.listInset + HUDMetrics.rowLeadingInset
                + (names ? m.appColumnWidth + HUDMetrics.appToIcon : 0)
                + m.iconSize + HUDMetrics.iconToTitle + HUDMetrics.rowTrailingInset
            XCTAssertEqual(m.panelWidth - used, HUDMetrics.minTitleWidth, accuracy: 1)
        }
        let small = HUDMetrics.make(iconSize: 16, textSize: 16, rowPadding: 7, widthPercent: 20, screenWidth: 800,
                                    showAppNames: false)
        XCTAssertEqual(small.panelWidth, 194)    // 20% would be 160: the floor wins
    }
}
