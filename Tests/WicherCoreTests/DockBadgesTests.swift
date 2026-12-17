import XCTest
@testable import WicherCore

final class DockBadgesTests: XCTestCase {
    private let ids = ["/Applications/Mail.app": "com.apple.mail",
                       "/Applications/Things3.app": "com.culturedcode.ThingsMac",
                       "/Applications/Slack.app": "com.tinyspeck.slackmacgap"]

    private func item(_ path: String?, _ label: String?, subrole: String = DockBadges.applicationItemSubrole)
        -> DockBadges.Item {
        DockBadges.Item(subrole: subrole, url: path.map { URL(fileURLWithPath: $0) }, label: label)
    }

    private func badges(_ items: [DockBadges.Item]) -> [String: String] {
        DockBadges.badges(from: items) { self.ids[$0.path] }
    }

    func testApplicationItemsWithALabel() {
        let found = badges([
            item("/Applications/Things3.app", "4"),
            item("/Applications/Mail.app", nil),                                   // no badge
            item("/Applications/Slack.app", ""),                                   // a dot
            item("/Users/me/Downloads", "2", subrole: "AXFolderDockItem"),         // not an app
            item(nil, "9"),                                                        // no URL
            item("/Applications/Unknown.app", "1"),                                // no bundle id
        ])
        XCTAssertEqual(found, ["com.culturedcode.ThingsMac": "4", "com.tinyspeck.slackmacgap": ""])
    }

    private func window(_ bundleID: String?, id: CGWindowID) -> WindowInfo {
        WindowInfo(pid: 1, bundleID: bundleID, appName: "App", appIcon: nil, title: "t", axWindow: nil,
                   isMinimized: false, isAppHidden: false, cgWindowID: id)
    }

    func testEveryWindowOfAnAppGetsItsBadge() {
        var stale = window("com.apple.mail", id: 3)
        stale.badge = "7"
        let windows = [window("com.culturedcode.ThingsMac", id: 1), window("com.culturedcode.ThingsMac", id: 2),
                       stale, window(nil, id: 4)]
        let badged = DockBadges.apply(["com.culturedcode.ThingsMac": "4"], to: windows)
        XCTAssertEqual(badged.map(\.badge), ["4", "4", nil, nil], "a badge that went away is cleared")
    }
}

final class BadgeGeometryTests: XCTestCase {
    func testHeightFollowsTheIconWithAFloor() {
        XCTAssertEqual(BadgeGeometry.height(iconSize: 100), 36)
        XCTAssertEqual(BadgeGeometry.height(iconSize: 16), BadgeGeometry.minHeight)
    }

    func testWidthFollowsTheText() {
        let one = BadgeGeometry.size(iconSize: 100, label: "3", textWidth: 10)
        XCTAssertEqual(one, CGSize(width: 36, height: 36), "a short label is a circle")
        let long = BadgeGeometry.size(iconSize: 100, label: "999", textWidth: 40)
        XCTAssertEqual(long.width, (40 + 2 * 36 * BadgeGeometry.textPaddingFraction).rounded(.up))
        let huge = BadgeGeometry.size(iconSize: 100, label: "a long one", textWidth: 500)
        XCTAssertEqual(huge.width, (100 * IconGridLayout.iconShapeFraction).rounded(), "capped at the shape")
        let dot = BadgeGeometry.size(iconSize: 100, label: "", textWidth: 0)
        XCTAssertEqual(dot.width, dot.height)
        XCTAssertLessThan(dot.height, 36)
    }

    func testSitsOnTheShapesTopRightCorner() {
        let icon = CGRect(x: 0, y: 0, width: 100, height: 100)
        let shape = BadgeGeometry.shape(ofIcon: icon)
        let size = CGSize(width: 36, height: 36)
        let overhang = 36 * BadgeGeometry.overhangFraction
        let flipped = BadgeGeometry.frame(iconFrame: icon, size: size, flipped: true)
        XCTAssertEqual(flipped.maxX, (shape.maxX + overhang).rounded(), accuracy: 1)
        XCTAssertEqual(flipped.minY, (shape.minY - overhang).rounded(), accuracy: 1)
        let unflipped = BadgeGeometry.frame(iconFrame: icon, size: size, flipped: false)
        XCTAssertEqual(unflipped.maxY, (shape.maxY + overhang).rounded(), accuracy: 1, "top is maxY when y grows up")
    }
}
