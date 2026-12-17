import AppKit

/// Persistent, UserDefaults-backed settings. Deliberately tiny — no database.
/// Per-switcher filter options live on each `SwitcherProfile`; this holds the
/// global, cross-switcher preferences.
///
/// `@Observable`: SwiftUI binds straight to it, and AppKit code watches the
/// properties it cares about with `Observations` (see `AppController`). Every
/// value is loaded from `defaults` once, in `init`, and each `didSet` clamps
/// and persists — only when the value really changed. A `defaults write`
/// while wicher runs is therefore not picked up.
@Observable @MainActor
final class Settings {
    static let shared = Settings()

    @ObservationIgnored private let defaults: UserDefaults

    private enum Key {
        static let appearance = "appearanceMode"
        static let iconSize = "iconSize"
        static let textSize = "textSize"
        static let rowPadding = "rowPadding"
        static let hoverSelects = "selectOnHover"
        static let scrollSelects = "selectOnScroll"
        static let showDelayMs = "showDelayMs"
        static let profiles = "profiles"
        static let showMenuBarIcon = "showMenuBarIcon"
        static let listSurfaces = "listSurfaces"
        static let iconsSurfaces = "iconsSurfaces"
        /// Before surfaces were per layout and per mode; migrated in `init`.
        static let legacyBackgroundSurface = "backgroundSurface"
        static let legacyHighlightSurface = "highlightSurface"
        static let showAppNames = "showAppNames"
        static let listShowsBadges = "listShowsBadges"
        static let iconsShowsBadges = "iconsShowsBadges"
        static let panelWidthPercent = "panelWidthPercent"
        /// Before the width was a share of the screen; migrated in `init`.
        static let legacyPanelWidthScale = "panelWidthScale"
        static let gridIconSize = "gridIconSize"
        static let gridTextSize = "gridTextSize"
        static let gridIconSpacing = "gridIconSpacing"
        static let gridIconPadding = "gridIconPadding"
        static let exceptionRules = "exceptionRules"
        static let seenApps = "seenApps"
    }

    /// First-launch values of the layout sizes, and what the Appearance
    /// pane's reset buttons put back.
    enum Default {
        static let iconSize = 44
        static let textSize = 16
        static let rowPadding = 5
        static let panelWidthPercent = HUDMetrics.defaultWidthPercent
        static let showAppNames = true
        static let showsBadges = true
        static let showDelayMs = 200
        static let gridIconSize = 128
        static let gridTextSize = 14
        static let gridIconSpacing = 10
        static let gridIconPadding = 9
    }

    /// `screenWidth`: the main screen's, by default; it turns a stored old
    /// panel width (a share of the icon-derived width) into a share of the
    /// screen.
    init(defaults: UserDefaults = .standard, screenWidth: CGFloat? = nil) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.appearance: AppearanceMode.system.rawValue,
            Key.iconSize: Default.iconSize,
            Key.textSize: Default.textSize,
            Key.rowPadding: Default.rowPadding,
            Key.hoverSelects: true,
            Key.scrollSelects: true,
            Key.showDelayMs: Default.showDelayMs,
            Key.showMenuBarIcon: true,
            Key.showAppNames: Default.showAppNames,
            Key.listShowsBadges: Default.showsBadges,
            Key.iconsShowsBadges: Default.showsBadges,
            Key.gridIconSize: Default.gridIconSize,
            Key.gridTextSize: Default.gridTextSize,
            Key.gridIconSpacing: Default.gridIconSpacing,
            Key.gridIconPadding: Default.gridIconPadding,
        ])
        appearanceMode = AppearanceMode(rawValue: defaults.integer(forKey: Key.appearance)) ?? .system
        let legacy = Self.migratedLegacySurfaces(defaults)
        listSurfaces = Self.decode(defaults.data(forKey: Key.listSurfaces))
            ?? legacy?.surfaces(defaults: .defaultList) ?? .defaultList
        iconsSurfaces = Self.decode(defaults.data(forKey: Key.iconsSurfaces))
            ?? legacy?.surfaces(defaults: .defaultIcons) ?? .defaultIcons
        iconSize = defaults.integer(forKey: Key.iconSize).clamped(to: HUDMetrics.iconRange)
        textSize = defaults.integer(forKey: Key.textSize).clamped(to: HUDMetrics.textRange)
        // Not registered, so a stored value can be told from none (then an
        // old-style value is migrated, or the default applies).
        let legacyWidthScale = defaults.object(forKey: Key.panelWidthPercent) == nil
            ? defaults.object(forKey: Key.legacyPanelWidthScale) as? Int : nil
        if let stored = defaults.object(forKey: Key.panelWidthPercent) as? Int {
            panelWidthPercent = stored.clamped(to: HUDMetrics.widthPercentRange)
        } else if let legacyWidthScale {
            panelWidthPercent = HUDMetrics.widthPercent(
                fromLegacyScale: legacyWidthScale,
                iconSize: defaults.integer(forKey: Key.iconSize),
                screenWidth: screenWidth ?? NSScreen.main?.frame.width ?? 1440)
        } else {
            panelWidthPercent = Default.panelWidthPercent
        }
        showAppNames = defaults.bool(forKey: Key.showAppNames)
        listShowsBadges = defaults.bool(forKey: Key.listShowsBadges)
        iconsShowsBadges = defaults.bool(forKey: Key.iconsShowsBadges)
        rowPadding = defaults.integer(forKey: Key.rowPadding).clamped(to: HUDMetrics.paddingRange)
        gridIconSize = defaults.integer(forKey: Key.gridIconSize).clamped(to: IconGridLayout.iconRange)
        gridTextSize = defaults.integer(forKey: Key.gridTextSize).clamped(to: IconGridLayout.textRange)
        gridIconSpacing = defaults.integer(forKey: Key.gridIconSpacing).clamped(to: IconGridLayout.spacingRange)
        gridIconPadding = defaults.integer(forKey: Key.gridIconPadding).clamped(to: IconGridLayout.paddingRange)
        selectOnHover = defaults.bool(forKey: Key.hoverSelects)
        selectOnScroll = defaults.bool(forKey: Key.scrollSelects)
        showDelayMs = max(0, defaults.integer(forKey: Key.showDelayMs))
        showMenuBarIcon = defaults.bool(forKey: Key.showMenuBarIcon)

        let file: ExceptionRuleFile? = Self.decode(defaults.data(forKey: Key.exceptionRules))
        exceptionRules = file?.rules ?? []
        droppedExceptionRules = file?.dropped ?? 0
        seenApps = Self.decode(defaults.data(forKey: Key.seenApps)) ?? []

        let decoded: [SwitcherProfile]? = Self.decode(defaults.data(forKey: Key.profiles))
        if let decoded, !decoded.isEmpty {
            profiles = decoded
        } else {
            // Persisted (`didSet` doesn't run in `init`), so the generated
            // defaults keep their UUIDs across launches.
            profiles = SwitcherProfile.defaults()
            persist(profiles, Key.profiles)
        }

        if legacyWidthScale != nil {
            defaults.set(panelWidthPercent, forKey: Key.panelWidthPercent)
            forget(Key.legacyPanelWidthScale)
        }
        if legacy != nil {
            // Persisted (`didSet` doesn't run in `init`) before the old keys go.
            persist(listSurfaces, Key.listSurfaces)
            persist(iconsSurfaces, Key.iconsSurfaces)
            forget(Key.legacyBackgroundSurface, Key.legacyHighlightSurface)
        }
    }

    var appearanceMode: AppearanceMode {
        didSet { store(appearanceMode.rawValue, oldValue.rawValue, Key.appearance) }
    }

    /// The List layout's panel background and selection highlight, per mode.
    /// The background is applied when a session begins; the highlight is read
    /// by each row when its selection changes.
    var listSurfaces: LayoutSurfaces {
        didSet { if listSurfaces != oldValue { persist(listSurfaces, Key.listSurfaces) } }
    }

    /// The Icons layout's surfaces; see `listSurfaces`.
    var iconsSurfaces: LayoutSurfaces {
        didSet { if iconsSurfaces != oldValue { persist(iconsSurfaces, Key.iconsSurfaces) } }
    }

    func surfaces(for layout: SwitcherLayout) -> LayoutSurfaces {
        switch layout {
        case .list: listSurfaces
        case .icons: iconsSurfaces
        }
    }

    /// The old global surfaces (one style, a tint per mode), which both
    /// layouts start from; a missing one falls back to the layout's default.
    private struct LegacySurfaces {
        var background: SurfaceAppearance?
        var highlight: SurfaceAppearance?

        func surfaces(defaults: LayoutSurfaces) -> LayoutSurfaces {
            LayoutSurfaces(background: background ?? defaults.background, highlight: highlight ?? defaults.highlight)
        }
    }

    /// Nil when there are no old surfaces, or when the new keys are already there.
    private static func migratedLegacySurfaces(_ defaults: UserDefaults) -> LegacySurfaces? {
        guard defaults.data(forKey: Key.listSurfaces) == nil, defaults.data(forKey: Key.iconsSurfaces) == nil else {
            return nil
        }
        let background: LegacySurfaceAppearance? = decode(defaults.data(forKey: Key.legacyBackgroundSurface))
        let highlight: LegacySurfaceAppearance? = decode(defaults.data(forKey: Key.legacyHighlightSurface))
        guard background != nil || highlight != nil else { return nil }
        return LegacySurfaces(background: background?.migrated, highlight: highlight?.migrated)
    }

    /// List layout: icon size in points; panel width scales from it.
    var iconSize: Int {
        didSet {
            let clamped = iconSize.clamped(to: HUDMetrics.iconRange)
            if clamped != iconSize { iconSize = clamped; return }
            store(iconSize, oldValue, Key.iconSize)
        }
    }

    /// List layout: window-title text size in points.
    var textSize: Int {
        didSet {
            let clamped = textSize.clamped(to: HUDMetrics.textRange)
            if clamped != textSize { textSize = clamped; return }
            store(textSize, oldValue, Key.textSize)
        }
    }

    /// List layout: the panel's width, as a percentage of the screen's.
    var panelWidthPercent: Int {
        didSet {
            let clamped = panelWidthPercent.clamped(to: HUDMetrics.widthPercentRange)
            if clamped != panelWidthPercent { panelWidthPercent = clamped; return }
            store(panelWidthPercent, oldValue, Key.panelWidthPercent)
        }
    }

    /// The app-name column left of each row's icon. Off, rows are just
    /// icon + title. Part of `HUDMetrics`, so it applies on the next open.
    var showAppNames: Bool {
        didSet { store(showAppNames, oldValue, Key.showAppNames) }
    }

    /// Each layout's notification badges: the Dock's badge for a window's app,
    /// on its icon (see `DockBadges`). Applied when a session begins.
    var listShowsBadges: Bool {
        didSet { store(listShowsBadges, oldValue, Key.listShowsBadges) }
    }

    var iconsShowsBadges: Bool {
        didSet { store(iconsShowsBadges, oldValue, Key.iconsShowsBadges) }
    }

    func showsBadges(for layout: SwitcherLayout) -> Bool {
        switch layout {
        case .list: listShowsBadges
        case .icons: iconsShowsBadges
        }
    }

    /// Vertical padding above/below each row's content, in points.
    var rowPadding: Int {
        didSet {
            let clamped = rowPadding.clamped(to: HUDMetrics.paddingRange)
            if clamped != rowPadding { rowPadding = clamped; return }
            store(rowPadding, oldValue, Key.rowPadding)
        }
    }

    /// Icons layout: icon size in points, before it is scaled down to fit.
    var gridIconSize: Int {
        didSet {
            let clamped = gridIconSize.clamped(to: IconGridLayout.iconRange)
            if clamped != gridIconSize { gridIconSize = clamped; return }
            store(gridIconSize, oldValue, Key.gridIconSize)
        }
    }

    /// Icons layout: size of the title under the icons, in points.
    var gridTextSize: Int {
        didSet {
            let clamped = gridTextSize.clamped(to: IconGridLayout.textRange)
            if clamped != gridTextSize { gridTextSize = clamped; return }
            store(gridTextSize, oldValue, Key.gridTextSize)
        }
    }

    /// Icons layout: space between an icon and the edge of its selection
    /// highlight, in points.
    var gridIconPadding: Int {
        didSet {
            let clamped = gridIconPadding.clamped(to: IconGridLayout.paddingRange)
            if clamped != gridIconPadding { gridIconPadding = clamped; return }
            store(gridIconPadding, oldValue, Key.gridIconPadding)
        }
    }

    /// Icons layout: gap between neighboring icons' highlights, in points.
    var gridIconSpacing: Int {
        didSet {
            let clamped = gridIconSpacing.clamped(to: IconGridLayout.spacingRange)
            if clamped != gridIconSpacing { gridIconSpacing = clamped; return }
            store(gridIconSpacing, oldValue, Key.gridIconSpacing)
        }
    }

    var selectOnHover: Bool {
        didSet { store(selectOnHover, oldValue, Key.hoverSelects) }
    }

    var selectOnScroll: Bool {
        didSet { store(selectOnScroll, oldValue, Key.scrollSelects) }
    }

    /// Delay before the panel is drawn. A quick tap+release within this window
    /// switches to the previous window without the panel ever appearing.
    var showDelayMs: Int {
        didSet {
            if showDelayMs < 0 { showDelayMs = 0; return }
            store(showDelayMs, oldValue, Key.showDelayMs)
        }
    }

    /// Hidden, wicher keeps running; opening the app again shows Settings.
    var showMenuBarIcon: Bool {
        didSet { store(showMenuBarIcon, oldValue, Key.showMenuBarIcon) }
    }

    /// Never empty: setting `[]` puts the default switchers back.
    var profiles: [SwitcherProfile] {
        didSet {
            if profiles.isEmpty { profiles = SwitcherProfile.defaults(); return }
            guard profiles != oldValue else { return }
            persist(profiles, Key.profiles)
        }
    }

    /// Settings → Exceptions. Global: every switcher applies them, after its
    /// own placements (see `ExceptionRules`).
    var exceptionRules: [ExceptionRule] {
        didSet {
            guard exceptionRules != oldValue else { return }
            persist(ExceptionRuleFile(rules: exceptionRules), Key.exceptionRules)
        }
    }

    /// Stored rules the last launch couldn't read and dropped (for Copy
    /// Diagnostics). They are gone from storage once the list is next saved.
    @ObservationIgnored private(set) var droppedExceptionRules = 0

    /// One rule by id, for a binding that survives the rule's removal: a
    /// removed id ignores writes.
    subscript(exceptionID id: UUID) -> ExceptionRule {
        get { exceptionRules.first { $0.id == id } ?? ExceptionRule(id: id, target: .titleIs("?"), action: .hide) }
        set {
            guard let i = exceptionRules.firstIndex(where: { $0.id == id }) else { return }
            exceptionRules[i] = newValue
        }
    }

    /// Apps that have had a row in the switcher, newest first — the app
    /// picker's "Seen by Wicher" section, which catches system processes
    /// (loginwindow…) that are only around briefly.
    private(set) var seenApps: [AppRef] {
        didSet { if seenApps != oldValue { persist(seenApps, Key.seenApps) } }
    }

    static let seenAppsLimit = 200

    /// Adds the apps of `rows` not seen before (existing ones keep their
    /// place, so this writes only when a new app turns up).
    func noteSeenApps(in rows: [DisplayRow]) {
        var known = Set(seenApps.map(\.key))
        var new: [AppRef] = []
        for case let .item(info, _, _) in rows {
            let app = AppRef(bundleID: info.bundleID, name: info.appName)
            if known.insert(app.key).inserted { new.append(app) }
        }
        guard !new.isEmpty else { return }
        seenApps = Array((new + seenApps).prefix(Self.seenAppsLimit))
    }

    /// One profile by id, for a binding that survives the profile's removal:
    /// a removed id reads as a default profile and ignores writes. Equal
    /// writes are skipped by `profiles`' `didSet`.
    subscript(profileID id: UUID) -> SwitcherProfile {
        get { profiles.first { $0.id == id } ?? SwitcherProfile.defaults()[0] }
        set {
            guard let i = profiles.firstIndex(where: { $0.id == id }), profiles[i] != newValue else { return }
            profiles[i] = newValue
        }
    }

    var isListLayoutDefault: Bool {
        iconSize == Default.iconSize && textSize == Default.textSize && rowPadding == Default.rowPadding
            && panelWidthPercent == Default.panelWidthPercent && showAppNames == Default.showAppNames
            && listShowsBadges == Default.showsBadges && listSurfaces.looksLike(.defaultList)
    }

    var isIconsLayoutDefault: Bool {
        gridIconSize == Default.gridIconSize && gridTextSize == Default.gridTextSize
            && gridIconSpacing == Default.gridIconSpacing && gridIconPadding == Default.gridIconPadding
            && iconsShowsBadges == Default.showsBadges && iconsSurfaces.looksLike(.defaultIcons)
    }

    /// Back to `Default`, and the stored values removed, so a later change of
    /// a default reaches this user too.
    func resetListLayout() {
        iconSize = Default.iconSize
        textSize = Default.textSize
        rowPadding = Default.rowPadding
        panelWidthPercent = Default.panelWidthPercent
        showAppNames = Default.showAppNames
        listShowsBadges = Default.showsBadges
        listSurfaces = .defaultList
        forget(Key.iconSize, Key.textSize, Key.rowPadding, Key.panelWidthPercent, Key.showAppNames,
               Key.listShowsBadges, Key.listSurfaces)
    }

    func resetIconsLayout() {
        gridIconSize = Default.gridIconSize
        gridTextSize = Default.gridTextSize
        gridIconSpacing = Default.gridIconSpacing
        gridIconPadding = Default.gridIconPadding
        iconsShowsBadges = Default.showsBadges
        iconsSurfaces = .defaultIcons
        forget(Key.gridIconSize, Key.gridTextSize, Key.gridIconSpacing, Key.gridIconPadding,
               Key.iconsShowsBadges, Key.iconsSurfaces)
    }

    private func forget(_ keys: String...) {
        for key in keys { defaults.removeObject(forKey: key) }
    }

    private func store<T: Equatable>(_ value: T, _ oldValue: T, _ key: String) {
        guard value != oldValue else { return }
        defaults.set(value, forKey: key)
    }

    /// Values without a plist form go in as JSON.
    private func persist<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        }
    }

    private static func decode<T: Decodable>(_ data: Data?) -> T? {
        data.flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
}

extension Settings {
    /// Calls `apply` on the main actor whenever `value` changes, for as long
    /// as the app runs. Not with the current value: callers set things up
    /// from it themselves at launch. Delivery is on a later main-loop turn.
    static func observe<T: Sendable>(_ value: @escaping @MainActor @Sendable () -> T,
                                     _ apply: @escaping @MainActor @Sendable (T) -> Void) {
        Task { @MainActor in
            for await new in Observations(value).dropFirst() { apply(new) }
        }
    }
}
