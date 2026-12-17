import AppKit
import XCTest
@testable import WicherCore

final class SurfaceStyleTests: XCTestCase {
    func testZeroOpacityIsNoTint() {
        XCTAssertNil(Tint(color: .black, opacity: 0).nsColor)
        XCTAssertEqual(Tint(color: .white, opacity: 50).nsColor?.alphaComponent ?? 0, 0.5, accuracy: 0.001)
        XCTAssertEqual(Tint(color: .white, opacity: 250).alpha, 1, "clamped")
    }

    func testDefaults() {
        XCTAssertEqual(SurfaceStyle.allCases, [.glass, .clearGlass, .frostedGlass, .blurred, .solid], "the picker's order")
        let glass = Surface(style: .glass, tint: Tint(color: .white, opacity: 0))
        let list = LayoutSurfaces.defaultList, icons = LayoutSurfaces.defaultIcons
        XCTAssertEqual([list.background.light, list.background.dark, list.highlight.light, list.highlight.dark],
                       [glass, glass, glass, glass])
        XCTAssertEqual(icons.background.light, Surface(style: .frostedGlass, tint: Tint(color: .paleBlueGray, opacity: 46)))
        XCTAssertEqual(icons.background.dark.style, .frostedGlass)
        XCTAssertEqual(icons.background.dark.tint.opacity, 0)
        XCTAssertEqual(icons.highlight.light, Surface(style: .blurred, tint: Tint(color: .darkGray, opacity: 68)))
        XCTAssertEqual(icons.highlight.dark, Surface(style: .blurred, tint: Tint(color: .lightGray, opacity: 50)))
        XCTAssertEqual(RGBColor.gray.red * 255, 0x88, accuracy: 0.001)
        XCTAssertEqual(RGBColor.paleBlueGray.blue * 255, 0xF1, accuracy: 0.001)
        XCTAssertEqual(LayoutSurfaces.default(for: .icons), .defaultIcons)
    }

    /// The reset buttons hide for a look equal to the default's.
    func testLooksLikeIgnoresRoundingAndUnusedColors() {
        var surfaces = LayoutSurfaces.defaultList
        surfaces.highlight.light.tint.color.red = 0.99999994          // a color panel round trip
        surfaces.highlight.dark.tint.color = .black                     // at 0%, the color is moot
        XCTAssertTrue(surfaces.looksLike(.defaultList))
        XCTAssertNotEqual(surfaces, .defaultList)
        surfaces.highlight.dark.tint.opacity = 1
        XCTAssertFalse(surfaces.looksLike(.defaultList))
        XCTAssertFalse(LayoutSurfaces.defaultIcons.looksLike(.defaultList))
    }

    func testLegacyFormMigratesToBothModes() throws {
        let json = #"{"style":1,"light":{"color":{"red":1,"green":0,"blue":0},"opacity":40},"dark":{"color":{"red":0,"green":0,"blue":1},"opacity":60}}"#
        let legacy = try JSONDecoder().decode(LegacySurfaceAppearance.self, from: Data(json.utf8))
        let migrated = legacy.migrated
        XCTAssertEqual(migrated.light, Surface(style: .blurred, tint: Tint(color: RGBColor(red: 1, green: 0, blue: 0), opacity: 40)))
        XCTAssertEqual(migrated.dark, Surface(style: .blurred, tint: Tint(color: RGBColor(red: 0, green: 0, blue: 1), opacity: 60)))
    }

    func testRGBColorRoundTripsThroughNSColor() {
        let red = RGBColor(NSColor(srgbRed: 1, green: 0.25, blue: 0, alpha: 0.3))
        XCTAssertEqual(red, RGBColor(red: 1, green: 0.25, blue: 0))
    }

    /// The List's text sits on the panel and the highlight; the defaults keep
    /// each mode's own label colors there.
    func testDefaultTintsKeepTheModesOwnText() {
        for dark in [false, true] {
            let surfaces = LayoutSurfaces.defaultList
            let bg = surfaces.background.surface(dark: dark).tint
            let hl = surfaces.highlight.surface(dark: dark).tint
            XCTAssertEqual(TextContrast.isDark([bg], darkMode: dark), dark)
            XCTAssertEqual(TextContrast.isDark([bg, hl], darkMode: dark), dark)
        }
    }

    func testStrongTintsFlipTheText() {
        let accent = Tint(color: RGBColor(red: 0, green: 0.48, blue: 1), opacity: 100)
        XCTAssertTrue(TextContrast.isDark([accent], darkMode: false), "white text on a solid accent")
        XCTAssertFalse(TextContrast.isDark([Tint(color: .white, opacity: 90)], darkMode: true))
        XCTAssertTrue(TextContrast.isDark([Tint(color: .white, opacity: 10)], darkMode: true), "a faint tint changes nothing")
        // The highlight is laid over the background.
        let black = Tint(color: .black, opacity: 100)
        let faintWhite = Tint(color: .white, opacity: 20)
        XCTAssertTrue(TextContrast.isDark([black, faintWhite], darkMode: false))
    }
}
