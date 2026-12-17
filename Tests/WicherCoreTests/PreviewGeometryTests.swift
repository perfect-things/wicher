import XCTest
@testable import WicherCore

final class PreviewGeometryTests: XCTestCase {
    private func list(padding: Int = 5, width: Int = 40, names: Bool = true, renderWidth: CGFloat = 288,
                      screenWidth: CGFloat = 1440) -> (PreviewGeometry, HUDMetrics) {
        let m = HUDMetrics.make(iconSize: 44, textSize: 16, rowPadding: padding, widthPercent: width,
                                screenWidth: screenWidth, showAppNames: names)
        return (PreviewGeometry.list(m, width: renderWidth, screenWidth: screenWidth, bottomReserve: 70), m)
    }

    private func icons(icon: Int = 128, padding: Int = 10, spacing: Int = 15, renderWidth: CGFloat = 288,
                       screenWidth: CGFloat = 1440) -> PreviewGeometry {
        PreviewGeometry.icons(iconSize: icon, padding: padding, textSize: 14, spacing: spacing,
                              width: renderWidth, screenWidth: screenWidth, bottomReserve: 70)
    }

    func testScaleIsRenderOverScreenWidth() {
        let (g, m) = list()
        XCTAssertEqual(g.scale, 0.2, accuracy: 0.0001)
        XCTAssertEqual(g.panel.width, m.panelWidth * 0.2, accuracy: 0.001)
        XCTAssertEqual(g.panelCornerRadius, m.panelCornerRadius * 0.2, accuracy: 0.001)
        XCTAssertEqual(g.icons[0].width, 44 * 0.2, accuracy: 0.001, "icons at the same scale")
        XCTAssertEqual(list(renderWidth: 576).0.scale, 0.4, accuracy: 0.0001, "a wider render, a bigger scale")
        XCTAssertEqual(PreviewGeometry.scale(width: 100, screenWidth: 0), 0, "no screen: nothing drawn")
        // SwiftUI can measure an unbounded width on a first pass; NaN frames trap in AppKit.
        let unbounded = list(renderWidth: .infinity).0
        XCTAssertEqual(unbounded.scale, 0)
        XCTAssertTrue(([unbounded.panel] + unbounded.icons + unbounded.bars.map(\.frame)).allSatisfy {
            $0.minX.isFinite && $0.minY.isFinite && $0.width.isFinite && $0.height.isFinite
        })
    }

    func testPanelIsCenteredAndHeightFollowsIt() {
        let (g, m) = list()
        XCTAssertEqual(g.panel.midX, 144, accuracy: 0.5)
        XCTAssertEqual(g.panel.minY, PreviewGeometry.margin)
        let panelHeight = (2 * m.listInset + CGFloat(PreviewGeometry.listItemCount) * m.rowHeight) * 0.2
        XCTAssertEqual(g.panel.height, panelHeight, accuracy: 0.001)
        XCTAssertEqual(g.size.height, (PreviewGeometry.margin * 2 + panelHeight + 70).rounded(.up))
        XCTAssertGreaterThan(list(padding: 20).0.size.height, g.size.height, "taller rows, taller render")
    }

    func testPaddingKeepsItsProportionToTheIcon() {
        // Row height = icon + 2 × padding, so the gap above the icon doubles.
        let gap10 = list(padding: 10).0, gap20 = list(padding: 20).0
        let above = { (g: PreviewGeometry) in g.icons[0].minY - HUDMetrics.defaultListInset * g.scale }
        XCTAssertEqual(above(gap20), 2 * above(gap10), accuracy: 0.001)
    }

    func testPanelWidthIsThatShareOfThePreview() {
        // The preview is a slice of the display, so "85%" spans 85% of it.
        XCTAssertEqual(list(width: 85).0.panel.width, 288 * 0.85, accuracy: 0.5)
        XCTAssertEqual(list(width: 30, renderWidth: 576).0.panel.width, 576 * 0.3, accuracy: 0.5)
    }

    func testAppNamesSitLeftOfTheIcon() {
        let (g, _) = list(names: true)
        let names = g.bars.filter(\.secondary)
        XCTAssertEqual(names.count, PreviewGeometry.listItemCount)
        for (i, icon) in g.icons.enumerated() {
            let name = names[i].frame, title = g.bars.filter { !$0.secondary }[i].frame
            XCTAssertLessThan(name.maxX, icon.minX, "row \(i): name, then icon")
            XCTAssertGreaterThan(title.minX, icon.maxX, "row \(i): icon, then title")
        }
        // Right-aligned in their column: every name ends at the same x.
        XCTAssertEqual(Set(names.map { ($0.frame.maxX * 1000).rounded() }).count, 1)

        let (bare, _) = list(names: false)
        XCTAssertTrue(bare.bars.allSatisfy { !$0.secondary })
        XCTAssertLessThan(bare.icons[0].minX, g.icons[0].minX, "no column: the icon moves left")
    }

    func testSelectedRowIsHighlightedWithItsBarsOnIt() {
        let (g, m) = list()
        let highlight = try! XCTUnwrap(g.highlight)
        XCTAssertEqual(highlight.height, m.rowHeight * 0.2, accuracy: 0.001)
        XCTAssertTrue(highlight.contains(CGPoint(x: g.icons[PreviewGeometry.selectedIndex].midX,
                                                 y: g.icons[PreviewGeometry.selectedIndex].midY)))
        for bar in g.bars {
            XCTAssertEqual(bar.onHighlight, highlight.intersects(bar.frame), "\(bar)")
        }
    }

    func testIconsMatchTheRealLayout() {
        let g = icons()
        let layout = IconGridLayout.make(iconSize: 128, padding: 10, textSize: 14, spacing: 15,
                                         itemCount: PreviewGeometry.iconsItemCount, maxPanelWidth: 1368)
        XCTAssertEqual(g.panel.width, layout.panelSize.width * 0.2, accuracy: 0.001)
        XCTAssertEqual(g.icons.count, PreviewGeometry.iconsItemCount)
        XCTAssertEqual(g.icons[0].width, layout.iconSize * 0.2, accuracy: 0.001)
        XCTAssertEqual(g.highlight?.width ?? 0, layout.cellSize * 0.2, accuracy: 0.001)
        XCTAssertEqual(g.bars.count, 1, "one title")
        XCTAssertGreaterThan(g.bars[0].frame.minY, g.icons[0].maxY, "the title is under the icons")
    }

    func testIconsShrinkToFitTheScreen() {
        let small = icons(icon: 160, spacing: 40, screenWidth: 800)
        XCTAssertLessThanOrEqual(small.panel.width, 288 * IconGridLayout.maxScreenFraction + 0.5)
    }

    func testBadgeOnlyWhenShown() {
        let m = HUDMetrics.make(iconSize: 44, textSize: 16, rowPadding: 5)
        XCTAssertNil(PreviewGeometry.list(m, width: 288, screenWidth: 1440, bottomReserve: 0).badge)
        let list = PreviewGeometry.list(m, width: 288, screenWidth: 1440, bottomReserve: 0, showsBadges: true)
        let badge = try! XCTUnwrap(list.badge)
        let icon = list.icons[PreviewGeometry.badgedIndex]
        XCTAssertGreaterThan(badge.maxX, icon.midX, "on the right of its icon")
        XCTAssertLessThan(badge.minY, icon.midY, "at the top")
        XCTAssertEqual(badge.height, BadgeGeometry.height(iconSize: 44) * list.scale, accuracy: 0.01, "to scale")
        let icons = PreviewGeometry.icons(iconSize: 100, padding: 8, textSize: 14, spacing: 10, width: 288,
                                          screenWidth: 1440, bottomReserve: 0, showsBadges: true)
        XCTAssertNotNil(icons.badge)
    }

    func testZeroPaddingMeansNoHighlight() {
        XCTAssertNil(icons(padding: 0).highlight)
        XCTAssertNotNil(icons(padding: 1).highlight)
    }
}
