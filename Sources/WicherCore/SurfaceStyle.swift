import AppKit

/// What a surface — the panel's background, or the selected item's
/// highlight — is drawn with.
enum SurfaceStyle: Int, Codable, CaseIterable, Sendable {
    /// Liquid Glass (`NSGlassEffectView`), regular: frosted, it blurs what
    /// is behind it.
    case glass = 0
    /// Liquid Glass, clear: far more see-through, like the system ⌘Tab
    /// switcher's.
    case clearGlass = 3
    /// Clear glass over a light blur (`BackdropBlur`): close to the system
    /// ⌘Tab panel, between Glass and Clear glass.
    case frostedGlass = 4
    /// The pre-Liquid Glass blur (`NSVisualEffectView`).
    case blurred = 1
    /// A flat fill in the tint color.
    case solid = 2

    var title: String {
        switch self {
        case .glass: return "Glass"
        case .clearGlass: return "Clear glass"
        case .frostedGlass: return "Frosted glass"
        case .blurred: return "Blurred"
        case .solid: return "Solid"
        }
    }

    var isGlass: Bool { self == .glass || self == .clearGlass || self == .frostedGlass }
}

/// An sRGB color without alpha (opacity is a `Tint`'s own field), in a form
/// UserDefaults and `Settings.observe` can carry.
struct RGBColor: Codable, Equatable, Sendable {
    var red: Double
    var green: Double
    var blue: Double

    static let black = RGBColor(red: 0, green: 0, blue: 0)
    static let white = RGBColor(red: 1, green: 1, blue: 1)
    /// #888888
    static let gray = RGBColor(red: 136.0 / 255, green: 136.0 / 255, blue: 136.0 / 255)
    /// #959595
    static let midGray = RGBColor(red: 0x95 / 255.0, green: 0x95 / 255.0, blue: 0x95 / 255.0)
    /// #4F4F4F
    static let charcoal = RGBColor(red: 0x4F / 255.0, green: 0x4F / 255.0, blue: 0x4F / 255.0)
    /// #C7C7C7
    static let silver = RGBColor(red: 0xC7 / 255.0, green: 0xC7 / 255.0, blue: 0xC7 / 255.0)
    /// #E1E7E7
    static let paleGray = RGBColor(red: 0xE1 / 255.0, green: 0xE7 / 255.0, blue: 0xE7 / 255.0)

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// Any color the color panel hands over; alpha is dropped.
    init(_ color: NSColor) {
        guard let c = color.usingColorSpace(.sRGB) else { self = .black; return }
        self.init(red: Double(c.redComponent), green: Double(c.greenComponent), blue: Double(c.blueComponent))
    }

    var nsColor: NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: 1) }

    /// `other` laid over this color at `alpha` (0…1).
    func blended(with other: RGBColor, alpha: Double) -> RGBColor {
        RGBColor(red: red + (other.red - red) * alpha,
                 green: green + (other.green - green) * alpha,
                 blue: blue + (other.blue - blue) * alpha)
    }

    /// Equal but for rounding (a color's round trip through the color panel).
    func isClose(to other: RGBColor) -> Bool {
        max(abs(red - other.red), abs(green - other.green), abs(blue - other.blue)) < 0.01
    }

    /// Perceived brightness, 0…1 (the YIQ luma of the gamma-encoded values).
    var brightness: Double { 0.299 * red + 0.587 * green + 0.114 * blue }
}

/// A color laid over a surface at an opacity. Glass and Blurred are tinted
/// with it; Solid is filled with it.
struct Tint: Codable, Equatable, Sendable {
    var color: RGBColor
    /// Percent, 0…100.
    var opacity: Int

    static let opacityRange: ClosedRange<Int> = 0...100

    var alpha: Double { Double(opacity.clamped(to: Self.opacityRange)) / 100 }

    /// The same look: equal opacity and nearly equal color (a color panel
    /// round trip), or both at 0%, whatever their colors.
    func looksLike(_ other: Tint) -> Bool {
        opacity == other.opacity && (opacity == 0 || color.isClose(to: other.color))
    }

    /// Nil at 0%: an untinted glass, not one tinted with a clear color.
    var nsColor: NSColor? {
        alpha == 0 ? nil : color.nsColor.withAlphaComponent(alpha)
    }
}

/// One mode's look of a surface: what it is drawn with, and its tint.
struct Surface: Codable, Equatable, Sendable {
    var style: SurfaceStyle
    var tint: Tint

    func looksLike(_ other: Surface) -> Bool { style == other.style && tint.looksLike(other.tint) }
}

/// A surface — the panel's background, or the selection highlight — for
/// each of Light and Dark mode, each with its own style and tint.
struct SurfaceAppearance: Codable, Equatable, Sendable {
    var light: Surface
    var dark: Surface

    func surface(dark isDark: Bool) -> Surface { isDark ? dark : light }

    func looksLike(_ other: SurfaceAppearance) -> Bool {
        light.looksLike(other.light) && dark.looksLike(other.dark)
    }

    subscript(dark isDark: Bool) -> Surface {
        get { isDark ? dark : light }
        set { if isDark { dark = newValue } else { light = newValue } }
    }

    /// The List's default panel: untinted glass.
    static let defaultBackground = SurfaceAppearance(
        light: Surface(style: .glass, tint: Tint(color: .white, opacity: 0)),
        dark: Surface(style: .glass, tint: Tint(color: .white, opacity: 0)))
    /// The List's default highlight: untinted glass.
    static let defaultHighlight = SurfaceAppearance(
        light: Surface(style: .glass, tint: Tint(color: .white, opacity: 0)),
        dark: Surface(style: .glass, tint: Tint(color: .white, opacity: 0)))
    /// The Icons layout's default panel: frosted glass, tinted mid gray in
    /// Light mode and charcoal in Dark.
    static let defaultIconsBackground = SurfaceAppearance(
        light: Surface(style: .frostedGlass, tint: Tint(color: .midGray, opacity: 93)),
        dark: Surface(style: .frostedGlass, tint: Tint(color: .charcoal, opacity: 54)))
    /// The Icons layout's default highlight: clear glass, tinted silver in
    /// Light mode and a paler gray in Dark.
    static let defaultIconsHighlight = SurfaceAppearance(
        light: Surface(style: .clearGlass, tint: Tint(color: .silver, opacity: 80)),
        dark: Surface(style: .clearGlass, tint: Tint(color: .paleGray, opacity: 50)))
}

/// A layout's two surfaces. Each layout (List, Icons) has its own, in
/// `Settings`.
struct LayoutSurfaces: Codable, Equatable, Sendable {
    var background: SurfaceAppearance
    var highlight: SurfaceAppearance

    /// What a section's reset button goes by: an equal look, not equal bits.
    func looksLike(_ other: LayoutSurfaces) -> Bool {
        background.looksLike(other.background) && highlight.looksLike(other.highlight)
    }

    static let defaultList = LayoutSurfaces(background: .defaultBackground, highlight: .defaultHighlight)
    static let defaultIcons = LayoutSurfaces(background: .defaultIconsBackground, highlight: .defaultIconsHighlight)

    static func `default`(for layout: SwitcherLayout) -> LayoutSurfaces {
        switch layout {
        case .list: defaultList
        case .icons: defaultIcons
        }
    }

    /// The appearance for text on this layout's panel (`selected`: on the
    /// highlight too): nil when the mode's own label colors already fit.
    @MainActor
    func textAppearance(selected: Bool, darkMode: Bool) -> NSAppearance? {
        var tints = [background.surface(dark: darkMode).tint]
        if selected { tints.append(highlight.surface(dark: darkMode).tint) }
        return TextContrast.textAppearance(over: tints, darkMode: darkMode)
    }
}

/// The stored form before surfaces were per layout and per mode: one style,
/// a tint for each mode. Read once, to migrate (see `Settings`).
struct LegacySurfaceAppearance: Codable, Equatable, Sendable {
    var style: SurfaceStyle
    var light: Tint
    var dark: Tint

    var migrated: SurfaceAppearance {
        SurfaceAppearance(light: Surface(style: style, tint: light), dark: Surface(style: style, tint: dark))
    }
}

/// Picks text that stays readable on whatever the user tinted things with.
enum TextContrast {
    /// Roughly what an untinted panel looks like in each mode.
    static let lightBase = RGBColor(red: 0.93, green: 0.93, blue: 0.93)
    static let darkBase = RGBColor(red: 0.17, green: 0.17, blue: 0.17)

    /// True when `tints`, laid over the mode's base in order, come out dark.
    static func isDark(_ tints: [Tint], darkMode: Bool) -> Bool {
        tints.reduce(darkMode ? darkBase : lightBase) { $0.blended(with: $1.color, alpha: $1.alpha) }
            .brightness < 0.5
    }

    /// The appearance text over `tints` should be drawn in: nil when the
    /// mode's own label colors already fit, otherwise the opposite one.
    @MainActor
    static func textAppearance(over tints: [Tint], darkMode: Bool) -> NSAppearance? {
        let dark = isDark(tints, darkMode: darkMode)
        if dark == darkMode { return nil }
        return NSAppearance(named: dark ? .darkAqua : .aqua)
    }
}

extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}

@MainActor
extension NSApplication {
    /// Light or Dark, as the user chose it (`AppearanceManager`). Read from
    /// the app, not a view: views may carry a text-contrast override.
    var isDarkMode: Bool { effectiveAppearance.isDark }
}
