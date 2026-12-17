import XCTest
@testable import WicherCore

final class LiveUpdateTests: XCTestCase {
    private func win(_ title: String, id: CGWindowID, pid: pid_t = 1) -> WindowInfo {
        WindowInfo(pid: pid, bundleID: nil, appName: "App", appIcon: nil, title: title,
                   axWindow: nil, isMinimized: false, isAppHidden: false, cgWindowID: id)
    }

    private func session(_ windows: [WindowInfo]) -> SwitcherSession {
        SwitcherSession(profile: profile(), enumeration: enumeration(windows), activeAppPID: nil, forward: true)
    }

    func testKeys() {
        XCTAssertEqual(win("a", id: 7).key, .window(7))
        XCTAssertEqual(appOnly("Finder", pid: 3).key, .app(3))
        XCTAssertEqual(window("t", pid: 4).key, .untracked(4, "t"))
    }

    func testSelectionFollowsWindowWhenItMoves() {
        let a = win("A", id: 1), b = win("B", id: 2), c = win("C", id: 3)
        var s = session([a, b, c])
        XCTAssertEqual(s.selectedWindow?.key, .window(2))
        // A new window appears at the top; B is now third.
        XCTAssertTrue(s.update(enumeration: enumeration([win("New", id: 9), a, b, c])))
        XCTAssertEqual(s.selectedWindow?.key, .window(2))
    }

    func testABadgeChangeRedraws() {
        var s = session([win("A", id: 1), win("B", id: 2)])
        var badged = win("B", id: 2)
        badged.badge = "3"
        XCTAssertTrue(s.update(enumeration: enumeration([win("A", id: 1), badged])))
    }

    func testRetitledWindowStaysSelectedAndRedraws() {
        var s = session([win("A", id: 1), win("B", id: 2)])
        XCTAssertTrue(s.update(enumeration: enumeration([win("A", id: 1), win("B — edited", id: 2)])))
        XCTAssertEqual(s.selectedWindow?.displayTitle, "B — edited")
    }

    func testSelectedWindowClosedClampsSelection() {
        var s = session([win("A", id: 1), win("B", id: 2)])
        XCTAssertTrue(s.update(enumeration: enumeration([win("A", id: 1)])))
        XCTAssertEqual(s.selectedWindow?.key, .window(1))
    }

    func testIdenticalUpdateReportsNoChange() {
        var s = session([win("A", id: 1), win("B", id: 2)])
        s.advance(by: 1)
        let selected = s.selectedRowIndex
        XCTAssertFalse(s.update(enumeration: enumeration([win("A", id: 1), win("B", id: 2)])))
        XCTAssertEqual(s.selectedRowIndex, selected)
    }

    func testBottomNoteChangeRedraws() {
        var s = session([win("A", id: 1), window("B", minimized: true, wid: 2)])
        XCTAssertTrue(s.update(enumeration: enumeration([win("A", id: 1), window("B", hidden: true, wid: 2)])),
                      "Minimized → Hidden changes the note")
    }

    func testUpdateRespectsActiveQuery() {
        var s = session([win("Mail", id: 1), win("Notes", id: 2)])
        s.appendToQuery("n")
        XCTAssertEqual(s.selectedWindow?.key, .window(2))
        XCTAssertTrue(s.update(enumeration: enumeration([win("Mail", id: 1), win("Notes", id: 2), win("Numbers", id: 3)])))
        XCTAssertEqual(s.selectedWindow?.key, .window(2), "still on Notes, not the new match")
        XCTAssertEqual(s.query, "n")
    }
}

@MainActor
final class SettingsTests: XCTestCase {
    // Read by the nonisolated setUp/tearDown too; XCTest runs those and the
    // tests one after another on the main thread.
    private let suite = "wicher.tests.settings"
    nonisolated(unsafe) private let defaults = UserDefaults(suiteName: "wicher.tests.settings")!

    override func setUp() {
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    func testDefaultsAndClamping() {
        let settings = Settings(defaults: defaults)
        XCTAssertEqual(settings.iconSize, Settings.Default.iconSize)
        settings.iconSize = 1000
        XCTAssertEqual(settings.iconSize, HUDMetrics.iconRange.upperBound)
        settings.showDelayMs = -5
        XCTAssertEqual(settings.showDelayMs, 0)
    }

    func testLayoutResetRestoresDefaults() {
        let settings = Settings(defaults: defaults)
        XCTAssertTrue(settings.isListLayoutDefault)
        XCTAssertTrue(settings.isIconsLayoutDefault)

        settings.rowPadding = 20
        settings.gridIconSpacing = 30
        XCTAssertFalse(settings.isListLayoutDefault)
        XCTAssertFalse(settings.isIconsLayoutDefault)

        settings.resetListLayout()
        XCTAssertTrue(settings.isListLayoutDefault)
        XCTAssertFalse(settings.isIconsLayoutDefault, "each section resets only its own values")
        settings.resetIconsLayout()
        XCTAssertTrue(settings.isIconsLayoutDefault)
        // Stored values are removed, not overwritten with today's defaults.
        let stored = Set(defaults.persistentDomain(forName: suite)?.keys ?? [:].keys)
        XCTAssertTrue(stored.isDisjoint(with: ["rowPadding", "gridIconSpacing"]), "\(stored)")
    }

    func testProfilesRoundTripAndAreObserved() {
        let settings = Settings(defaults: defaults)
        XCTAssertEqual(settings.profiles.count, SwitcherProfile.defaults().count)

        let one = [profile()]
        XCTAssertTrue(changes(of: { _ = settings.profiles }) { settings.profiles = one })
        XCTAssertTrue(changes(of: { _ = settings.appearanceMode }) { settings.appearanceMode = .dark })
        XCTAssertFalse(changes(of: { _ = settings.appearanceMode }) { settings.iconSize = 40 },
                       "only the properties read are tracked")
        XCTAssertEqual(settings.profiles.map(\.id), one.map(\.id))
        // Persisted, not just cached.
        XCTAssertEqual(Settings(defaults: defaults).profiles.map(\.id), one.map(\.id))
    }

    func testEmptyProfilesFallBackToDefaults() {
        let settings = Settings(defaults: defaults)
        settings.profiles = []
        XCTAssertEqual(settings.profiles.count, SwitcherProfile.defaults().count)
        XCTAssertEqual(Settings(defaults: defaults).profiles.map(\.id), settings.profiles.map(\.id),
                       "restored defaults are persisted")
    }

    func testGeneratedDefaultProfilesKeepTheirIDs() {
        let first = Settings(defaults: defaults).profiles.map(\.id)
        XCTAssertEqual(Settings(defaults: defaults).profiles.map(\.id), first)
    }

    func testSetClampsAndPersists() {
        let settings = Settings(defaults: defaults)
        XCTAssertTrue(changes(of: { _ = settings.textSize }) { settings.textSize = 1 })
        XCTAssertEqual(settings.textSize, HUDMetrics.textRange.lowerBound)
        XCTAssertEqual(Settings(defaults: defaults).textSize, HUDMetrics.textRange.lowerBound)
        settings.showMenuBarIcon = false
        XCTAssertFalse(Settings(defaults: defaults).showMenuBarIcon)
    }

    func testSurfacesAndGridSizesRoundTrip() {
        let settings = Settings(defaults: defaults)
        XCTAssertEqual(settings.listSurfaces, .defaultList)
        XCTAssertEqual(settings.iconsSurfaces, .defaultIcons)
        XCTAssertEqual(settings.gridIconSize, Settings.Default.gridIconSize)

        let red = Surface(style: .blurred, tint: Tint(color: RGBColor(red: 1, green: 0, blue: 0), opacity: 50))
        XCTAssertTrue(changes(of: { _ = settings.listSurfaces }) { settings.listSurfaces.background.dark = red })
        settings.iconsSurfaces.highlight.light.style = .solid
        settings.gridIconSize = 1000
        settings.gridIconSpacing = 3
        settings.gridIconPadding = 20
        XCTAssertEqual(settings.gridIconSize, IconGridLayout.iconRange.upperBound)

        let reloaded = Settings(defaults: defaults)
        XCTAssertEqual(reloaded.listSurfaces.background.dark, red)
        XCTAssertEqual(reloaded.listSurfaces.background.light, SurfaceAppearance.defaultBackground.light,
                       "each mode is its own")
        XCTAssertEqual(reloaded.iconsSurfaces.highlight.light.style, .solid)
        XCTAssertEqual(reloaded.listSurfaces.highlight, .defaultHighlight, "each layout is its own")
        XCTAssertEqual(reloaded.surfaces(for: .icons), reloaded.iconsSurfaces)
        XCTAssertEqual(reloaded.gridIconSize, IconGridLayout.iconRange.upperBound)
        XCTAssertEqual(reloaded.gridIconSpacing, 3)
        XCTAssertEqual(reloaded.gridIconPadding, 20)
        XCTAssertEqual(reloaded.iconSize, Settings.Default.iconSize, "List sizes are separate")
    }

    /// The old global surfaces go to both layouts, both modes; the old keys go.
    func testLegacySurfacesMigrate() throws {
        let background = LegacySurfaceAppearance(style: .solid, light: Tint(color: .white, opacity: 80),
                                                 dark: Tint(color: .black, opacity: 70))
        defaults.set(try JSONEncoder().encode(background), forKey: "backgroundSurface")
        let settings = Settings(defaults: defaults)
        for layout in SwitcherLayout.allCases {
            let surfaces = settings.surfaces(for: layout)
            XCTAssertEqual(surfaces.background, background.migrated)
            XCTAssertEqual(surfaces.highlight, LayoutSurfaces.default(for: layout).highlight,
                           "no stored highlight: the layout's default")
        }
        let stored = Set(defaults.persistentDomain(forName: suite)?.keys ?? [:].keys)
        XCTAssertFalse(stored.contains("backgroundSurface"), "\(stored)")
        XCTAssertTrue(stored.isSuperset(of: ["listSurfaces", "iconsSurfaces"]), "\(stored)")

        // The next launch reads the new keys.
        settings.listSurfaces.highlight.dark.style = .blurred
        XCTAssertEqual(Settings(defaults: defaults).listSurfaces.highlight.dark.style, .blurred)
        XCTAssertEqual(Settings(defaults: defaults).iconsSurfaces.background, background.migrated)
    }

    func testLegacyPanelWidthBecomesAShareOfTheScreen() {
        defaults.set(85, forKey: "panelWidthScale")
        defaults.set(44, forKey: "iconSize")
        let settings = Settings(defaults: defaults, screenWidth: 1728)
        XCTAssertEqual(settings.panelWidthPercent, 35)
        let stored = Set(defaults.persistentDomain(forName: suite)?.keys ?? [:].keys)
        XCTAssertFalse(stored.contains("panelWidthScale"), "\(stored)")
        XCTAssertEqual(Settings(defaults: defaults, screenWidth: 800).panelWidthPercent, 35,
                       "converted once, not again on another screen")
    }

    func testBadgesDefaultOnAndReset() {
        let settings = Settings(defaults: defaults)
        XCTAssertTrue(settings.listShowsBadges)
        XCTAssertTrue(settings.iconsShowsBadges)
        settings.iconsShowsBadges = false
        XCTAssertFalse(Settings(defaults: defaults).iconsShowsBadges)
        XCTAssertFalse(settings.isIconsLayoutDefault)
        XCTAssertTrue(settings.isListLayoutDefault, "each layout has its own")
        XCTAssertFalse(settings.showsBadges(for: .icons))
        settings.resetIconsLayout()
        XCTAssertTrue(settings.iconsShowsBadges)
        XCTAssertTrue(settings.isIconsLayoutDefault)
    }

    func testDefaultSizes() {
        let settings = Settings(defaults: defaults)
        XCTAssertEqual([settings.iconSize, settings.rowPadding, settings.panelWidthPercent, settings.textSize],
                       [44, 5, 40, 16])
        XCTAssertTrue(settings.showAppNames)
        XCTAssertEqual([settings.gridIconSize, settings.gridIconPadding, settings.gridIconSpacing, settings.gridTextSize],
                       [128, 9, 10, 14])
        XCTAssertEqual(settings.showDelayMs, 200)
    }

    func testPanelWidthDefaultsWithoutAStoredValue() {
        XCTAssertEqual(Settings(defaults: defaults).panelWidthPercent, HUDMetrics.defaultWidthPercent)
        let settings = Settings(defaults: defaults)
        settings.panelWidthPercent = 60
        XCTAssertEqual(Settings(defaults: defaults).panelWidthPercent, 60)
        settings.panelWidthPercent = 5
        XCTAssertEqual(settings.panelWidthPercent, HUDMetrics.widthPercentRange.lowerBound)
    }

    func testNoLegacySurfacesMeansDefaultsAndNothingStored() {
        let settings = Settings(defaults: defaults)
        XCTAssertEqual(settings.listSurfaces, .defaultList)
        let stored = Set(defaults.persistentDomain(forName: suite)?.keys ?? [:].keys)
        XCTAssertFalse(stored.contains("listSurfaces"), "defaults aren't written: \(stored)")
    }

    func testLayoutResetIncludesSurfaces() {
        let settings = Settings(defaults: defaults)
        settings.listSurfaces.background.light.style = .solid
        settings.iconsSurfaces.highlight.dark.tint.opacity = 20
        XCTAssertFalse(settings.isListLayoutDefault)
        XCTAssertFalse(settings.isIconsLayoutDefault)
        settings.resetListLayout()
        XCTAssertEqual(settings.listSurfaces, .defaultList)
        XCTAssertFalse(settings.isIconsLayoutDefault)
        settings.resetIconsLayout()
        XCTAssertEqual(settings.iconsSurfaces, .defaultIcons)
        let stored = Set(defaults.persistentDomain(forName: suite)?.keys ?? [:].keys)
        XCTAssertTrue(stored.isDisjoint(with: ["listSurfaces", "iconsSurfaces"]), "\(stored)")
    }

    func testProfileLayoutRoundTrips() {
        let settings = Settings(defaults: defaults)
        XCTAssertTrue(settings.profiles.allSatisfy { $0.layout == .list })
        settings[profileID: settings.profiles[0].id].layout = .icons
        XCTAssertEqual(Settings(defaults: defaults).profiles[0].layout, .icons)
    }

    func testSameValueIsNotObserved() {
        let settings = Settings(defaults: defaults)
        XCTAssertFalse(changes(of: { _ = settings.iconSize; _ = settings.selectOnHover; _ = settings.profiles }) {
            settings.iconSize = settings.iconSize
            settings.selectOnHover = settings.selectOnHover
            settings.profiles = settings.profiles
            settings[profileID: settings.profiles[0].id] = settings.profiles[0]
        })
    }

    func testProfileSubscriptSurvivesRemoval() {
        let settings = Settings(defaults: defaults)
        var renamed = settings.profiles[0]
        renamed.name = "Renamed"
        settings[profileID: renamed.id] = renamed
        XCTAssertEqual(settings.profiles[0].name, "Renamed")

        let removed = settings.profiles[1].id
        settings.profiles.remove(at: 1)
        _ = settings[profileID: removed]                    // reads without trapping
        settings[profileID: removed] = profile()            // and ignores the write
        XCTAssertEqual(settings.profiles.map(\.id), [renamed.id])
    }

    private final class Flag: @unchecked Sendable { var value = false }   // set synchronously, in `write`

    /// Whether `write` changes anything `read` reads, as Observation sees it.
    private func changes(of read: () -> Void, after write: () -> Void) -> Bool {
        let fired = Flag()
        withObservationTracking(read) { fired.value = true }
        write()
        return fired.value
    }
}
