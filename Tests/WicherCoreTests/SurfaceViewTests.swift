import AppKit
import XCTest
@testable import WicherCore

@MainActor
final class SurfaceViewTests: XCTestCase {
    /// Solid → Glass left the content twice the glass's size, so the panel
    /// showed empty glass.
    func testContentFillsTheSurfaceAcrossStyleChanges() {
        let view = SurfaceView(surface: .defaultBackground, cornerRadius: 10, blending: .behindWindow, castsShadow: true)
        view.frame = NSRect(x: 0, y: 0, width: 200, height: 100)
        view.layoutSubtreeIfNeeded()
        for style in [SurfaceStyle.solid, .glass, .blurred, .glass, .clearGlass, .solid, .frostedGlass, .clearGlass, .blurred, .frostedGlass, .solid, .glass] {
            view.surface.light.style = style
            view.surface.dark.style = style
            view.layoutSubtreeIfNeeded()
            XCTAssertEqual(view.content.frame.size, view.bounds.size, "\(style)")
            XCTAssertEqual(view.content.convert(view.content.bounds, to: view), view.bounds, "\(style)")
        }
    }

    /// Each mode has its own style now: a forced mode draws that mode's.
    func testForcedModeDrawsThatModesStyle() {
        var surface = SurfaceAppearance.defaultBackground
        surface.light.style = .solid
        surface.dark.style = .blurred
        let view = SurfaceView(surface: surface, cornerRadius: 10, blending: .withinWindow, castsShadow: false)
        view.forcedDarkMode = false
        XCTAssertEqual(view.current.style, .solid)
        view.forcedDarkMode = true
        XCTAssertEqual(view.current.style, .blurred)
        view.frame = NSRect(x: 0, y: 0, width: 80, height: 40)
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(view.content.frame.size, view.bounds.size)
    }
}
