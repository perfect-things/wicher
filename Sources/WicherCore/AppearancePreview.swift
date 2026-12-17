import AppKit
import ImageIO
import SwiftUI

// The Appearance pane's previews: a scaled-down slice of the display with a
// fake switcher panel on it (see `PreviewGeometry`), drawn with real
// `SurfaceView`s so the materials and tints being edited show as they will
// on screen. Glass doesn't render in an offscreen snapshot, hence views.

/// What every preview shares: the fixed set of app icons, the desktop
/// picture, and the width of the display the Settings window is on (the
/// previews' scale). Loaded off the main thread, once; the picture again when
/// the window moves to another display.
@Observable @MainActor
final class PreviewResources {
    static let shared = PreviewResources()

    /// The fake items' icons, in order. Placeholders until looked up.
    private(set) var icons: [NSImage]
    private(set) var wallpaper: CGImage?
    private(set) var screenWidth: CGFloat

    /// Apps every Mac has, so the previews look the same everywhere.
    static let iconBundleIDs = ["com.apple.finder", "com.apple.Safari", "com.apple.mail",
                                "com.apple.iCal", "com.apple.Notes"]
    /// The desktop picture is scaled down to this many pixels across.
    nonisolated static let wallpaperPixels = 1200

    @ObservationIgnored private var iconsLoaded = false
    @ObservationIgnored private var wallpaperURL: URL?

    private init() {
        icons = Array(repeating: AppIcons.placeholder, count: Self.iconBundleIDs.count)
        screenWidth = NSScreen.main?.frame.width ?? 1440
    }

    /// The display the previews are shown on: its width, and its picture.
    /// Called when the pane appears, when its window changes screens and when
    /// displays change (resolution, arrangement), so neither goes stale.
    func show(on screen: NSScreen?) {
        guard let screen = screen ?? NSScreen.main else { return }
        if screen.frame.width != screenWidth { screenWidth = screen.frame.width }
        loadIcons()
        let url = NSWorkspace.shared.desktopImageURL(for: screen)
        guard url != wallpaperURL else { return }
        wallpaperURL = url
        guard let url else { wallpaper = nil; return }
        Task {
            let image = await Task.detached(priority: .userInitiated) { Self.thumbnail(of: url) }.value
            if wallpaperURL == url { wallpaper = image?.image }
        }
    }

    private func loadIcons() {
        guard !iconsLoaded else { return }
        iconsLoaded = true
        Task {
            for (i, id) in Self.iconBundleIDs.enumerated() {
                icons[i] = await AppIcons.icon(for: AppRef(bundleID: id, name: id))
            }
        }
    }

    /// CGImage crosses from the loading task as an immutable value.
    private struct Thumbnail: @unchecked Sendable { let image: CGImage }

    nonisolated private static func thumbnail(of url: URL) -> Thumbnail? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: wallpaperPixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map(Thumbnail.init)
    }
}

/// One preview: the desktop picture, the panel's background `SurfaceView`
/// and, on it, the highlight, icons and text bars, all placed by frame from
/// the `PreviewGeometry` for its own width. Draws `dark` mode whatever the
/// app's.
final class AppearancePreviewView: NSView {
    override var isFlipped: Bool { true }

    private let wallpaperView = NSView()
    /// `.withinWindow`: Blurred blurs the picture under it, not the desktop
    /// behind the Settings window.
    private let backdrop = SurfaceView(surface: .defaultBackground, cornerRadius: 10,
                                       blending: .withinWindow, castsShadow: true)
    /// The panel's content, flipped like the geometry.
    private let canvas = PreviewCanvas()
    private var highlight: SurfaceView?
    private var iconViews: [NSImageView] = []
    private var barViews: [NSView] = []
    private var badgeView: BadgeView?
    private var inputs: Inputs?
    /// What `layout` last drew: SwiftUI calls `update` on every render of
    /// the pane, and touching views when nothing changed kept the hosting
    /// view laying out.
    private var drawn: (inputs: Inputs, width: CGFloat)?
    /// Told the scale once it is known (it depends on this view's width).
    var onScale: (@MainActor @Sendable (CGFloat) -> Void)?
    private var reportedScale: CGFloat?

    private struct Inputs: Equatable {
        var spec: PreviewSpec
        var surfaces: LayoutSurfaces
        var dark: Bool
        var icons: [ObjectIdentifier]
        var wallpaper: CGImage?
    }
    private var icons: [NSImage] = []

    static let cornerRadius: CGFloat = 8

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = Self.cornerRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        wallpaperView.wantsLayer = true
        wallpaperView.layer?.contentsGravity = .resizeAspectFill
        addSubview(wallpaperView)
        addSubview(backdrop)
        canvas.frame = backdrop.content.bounds
        canvas.autoresizingMask = [.width, .height]
        backdrop.content.addSubview(canvas)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { preconditionFailure("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(_ spec: PreviewSpec, surfaces: LayoutSurfaces, dark: Bool, icons: [NSImage], wallpaper: CGImage?) {
        let new = Inputs(spec: spec, surfaces: surfaces, dark: dark,
                         icons: icons.map(ObjectIdentifier.init), wallpaper: wallpaper)
        guard new != inputs else { return }
        inputs = new
        self.icons = icons
        needsLayout = true
    }

    override func layout() {
        super.layout()
        guard let inputs, drawn?.inputs != inputs || drawn?.width != bounds.width else { return }
        let previous = drawn?.inputs
        drawn = (inputs, bounds.width)
        let geometry = inputs.spec.geometry(width: bounds.width)
        draw(geometry, inputs, previous: previous)
        if geometry.scale != reportedScale, let onScale {
            reportedScale = geometry.scale
            let scale = geometry.scale
            Task { @MainActor in onScale(scale) }
        }
    }

    private func draw(_ geometry: PreviewGeometry, _ inputs: Inputs, previous: Inputs?) {
        let dark = inputs.dark, surfaces = inputs.surfaces
        if previous?.dark != dark { appearance = NSAppearance(named: dark ? .darkAqua : .aqua) }
        wallpaperView.frame = bounds
        wallpaperView.layer?.contents = inputs.wallpaper
        wallpaperView.layer?.backgroundColor = (dark
            ? NSColor(srgbRed: 0.10, green: 0.18, blue: 0.34, alpha: 1)
            : NSColor(srgbRed: 0.40, green: 0.58, blue: 0.86, alpha: 1)).cgColor

        backdrop.forcedDarkMode = dark
        backdrop.surface = surfaces.background
        backdrop.cornerRadius = geometry.panelCornerRadius
        backdrop.blurScale = geometry.scale
        backdrop.frame = geometry.panel

        if let frame = geometry.highlight {
            let view = highlight ?? makeHighlight(surfaces.highlight)
            view.isHidden = false
            view.forcedDarkMode = dark
            view.surface = surfaces.highlight
            view.cornerRadius = geometry.highlightCornerRadius
            view.blurScale = geometry.scale
            view.frame = frame
        } else {
            highlight?.isHidden = true
        }

        while iconViews.count < geometry.icons.count {
            let view = NSImageView()
            view.imageScaling = .scaleProportionallyUpOrDown
            canvas.addSubview(view)
            iconViews.append(view)
        }
        for (i, view) in iconViews.enumerated() {
            view.isHidden = i >= geometry.icons.count
            guard !view.isHidden else { continue }
            view.frame = geometry.icons[i]
            view.image = icons.isEmpty ? AppIcons.placeholder : icons[i % icons.count]
        }

        // Light or dark text, as `TextContrast` would pick for real labels.
        let onPanel = TextContrast.isDark([surfaces.background.surface(dark: dark).tint], darkMode: dark)
        let onHighlight = TextContrast.isDark([surfaces.background.surface(dark: dark).tint,
                                               surfaces.highlight.surface(dark: dark).tint], darkMode: dark)
        while barViews.count < geometry.bars.count {
            let view = NSView()
            view.wantsLayer = true
            canvas.addSubview(view)
            barViews.append(view)
        }
        for (i, view) in barViews.enumerated() {
            view.isHidden = i >= geometry.bars.count
            guard !view.isHidden else { continue }
            let bar = geometry.bars[i]
            let lightText = bar.onHighlight ? onHighlight : onPanel
            view.frame = bar.frame
            view.layer?.cornerRadius = bar.frame.height / 2
            view.layer?.backgroundColor = (lightText ? NSColor.white : NSColor.black)
                .withAlphaComponent(bar.secondary ? 0.5 : 0.85).cgColor
        }
        drawBadge(geometry.badge)
    }

    private func drawBadge(_ frame: CGRect?) {
        guard let frame else { badgeView?.isHidden = true; return }
        let view = badgeView ?? {
            let view = BadgeView()
            badgeView = view
            return view
        }()
        // Above the icons and bars, which are pooled and may be added later.
        if canvas.subviews.last !== view { canvas.addSubview(view, positioned: .above, relativeTo: nil) }
        view.configure(label: PreviewGeometry.badgeLabel, iconSize: frame.height / BadgeGeometry.heightFraction)
        view.frame = frame
        view.isHidden = false
    }

    private func makeHighlight(_ surface: SurfaceAppearance) -> SurfaceView {
        let view = SurfaceView(surface: surface, cornerRadius: 4, shapedGlass: true,
                               blending: .withinWindow, castsShadow: false)
        canvas.addSubview(view, positioned: .below, relativeTo: nil)
        highlight = view
        return view
    }
}

private final class PreviewCanvas: NSView {
    override var isFlipped: Bool { true }
}

struct AppearancePreview: NSViewRepresentable {
    let spec: PreviewSpec
    let surfaces: LayoutSurfaces
    let dark: Bool
    let icons: [NSImage]
    let wallpaper: CGImage?
    var onScale: (@MainActor @Sendable (CGFloat) -> Void)?

    func makeNSView(context: Context) -> AppearancePreviewView { AppearancePreviewView() }

    func updateNSView(_ view: AppearancePreviewView, context: Context) {
        view.onScale = onScale
        view.update(spec, surfaces: surfaces, dark: dark, icons: icons, wallpaper: wallpaper)
    }
}

/// Side-by-side previews sharing the width, as tall as their geometry for
/// that width. A `Layout`, so the height follows straight from the proposed
/// width: measuring the width into state and sizing from that made the
/// Form re-measure the row, forever.
struct PreviewStrip: Layout {
    let spec: PreviewSpec
    let spacing: CGFloat

    /// For a measurement without a width.
    static let fallbackWidth: CGFloat = 480

    private func width(_ proposal: ProposedViewSize) -> CGFloat {
        proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? Self.fallbackWidth
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let total = width(proposal)
        let each = PreviewSpec.renderWidth(total: total, count: subviews.count, spacing: spacing)
        return CGSize(width: total, height: spec.geometry(width: each).size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let each = PreviewSpec.renderWidth(total: bounds.width, count: subviews.count, spacing: spacing)
        for (i, subview) in subviews.enumerated() {
            subview.place(at: CGPoint(x: bounds.minX + CGFloat(i) * (each + spacing), y: bounds.minY),
                          anchor: .topLeading, proposal: ProposedViewSize(width: each, height: bounds.height))
        }
    }
}

/// A layout's previews: Light and Dark side by side when the theme follows
/// the system, else the one mode, each the whole width it gets. Each carries
/// the controls for its own mode's surfaces in its bottom-right corner.
struct LayoutPreviews: View {
    let layout: SwitcherLayout
    /// The previews' scale, for the section header.
    @Binding var scale: CGFloat
    @Bindable private var settings = Settings.shared
    private let resources = PreviewResources.shared

    static let spacing: CGFloat = 10
    /// Between the previews and the sliders under them.
    static let bottomSpace: CGFloat = 8
    /// Between the controls and the preview's edges.
    static let controlsInset: CGFloat = 8

    private var modes: [Bool] {
        switch settings.appearanceMode {
        case .system: [false, true]
        case .light: [false]
        case .dark: [true]
        }
    }

    var body: some View {
        let spec = spec
        let modes = modes
        PreviewStrip(spec: spec, spacing: Self.spacing) {
            ForEach(modes, id: \.self) { dark in
                preview(spec: spec, dark: dark, tagged: modes.count > 1, reportsScale: dark == modes.first)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func preview(spec: PreviewSpec, dark: Bool, tagged: Bool, reportsScale: Bool) -> some View {
        let binding = $scale
        let onScale: (@MainActor @Sendable (CGFloat) -> Void)? = reportsScale ? { @MainActor @Sendable value in binding.wrappedValue = value } : nil
        return AppearancePreview(spec: spec, surfaces: settings.surfaces(for: layout), dark: dark,
                                 icons: resources.icons, wallpaper: resources.wallpaper, onScale: onScale)
            .overlay(alignment: .topLeading) {
                if tagged { ModeTag(dark: dark) }
            }
            .overlay(alignment: .bottomTrailing) {
                SurfaceControls(layout: layout, dark: dark, surfaces: surfaces)
                    .padding(Self.controlsInset)
            }
    }

    private var surfaces: Binding<LayoutSurfaces> {
        switch layout {
        case .list: $settings.listSurfaces
        case .icons: $settings.iconsSurfaces
        }
    }

    private var spec: PreviewSpec {
        let sizes: PreviewSpec.Sizes = switch layout {
        case .list:
            .list(HUDMetrics.make(iconSize: settings.iconSize, textSize: settings.textSize,
                                  rowPadding: settings.rowPadding, widthPercent: settings.panelWidthPercent,
                                  screenWidth: resources.screenWidth,
                                  showAppNames: settings.showAppNames))
        case .icons:
            .icons(iconSize: settings.gridIconSize, padding: settings.gridIconPadding,
                   textSize: settings.gridTextSize, spacing: settings.gridIconSpacing)
        }
        return PreviewSpec(sizes: sizes, screenWidth: resources.screenWidth,
                           bottomReserve: SurfaceControls.height + Self.controlsInset,
                           showsBadges: settings.showsBadges(for: layout))
    }
}

/// The Theme picker's sun or moon in a preview's corner, when both are shown.
private struct ModeTag: View {
    let dark: Bool

    var body: some View {
        Image(systemName: (dark ? AppearanceMode.dark : .light).symbol)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(.black.opacity(0.35), in: Capsule())
            .padding(8)
            .accessibilityHidden(true)
    }
}

/// One mode's Panel and Highlight material and tint, on a dark plate that
/// stays readable over any desktop picture.
struct SurfaceControls: View {
    let layout: SwitcherLayout
    let dark: Bool
    @Binding var surfaces: LayoutSurfaces

    /// Its height (two rows of small controls), kept free under the panel.
    static let height: CGFloat = 58

    static let tintHint = "Set a tint's opacity in the color panel. Solid fills with the tint color. "
        + "Text switches to light or dark to stay readable on it."

    var body: some View {
        // Its natural size in the corner when it fits; else the whole width,
        // with the pop-ups giving way (a half-width preview in a narrow window).
        ViewThatFits(in: .horizontal) {
            plate(compact: false).fixedSize()
            plate(compact: true).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func plate(compact: Bool) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 6, verticalSpacing: 4) {
            row("Panel", info: Self.tintHint, compact: compact, surface: $surfaces.background[dark: dark])
            row("Highlight", compact: compact, surface: $surfaces.highlight[dark: dark])
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .environment(\.colorScheme, .dark)
        .controlSize(.small)
    }

    private func row(_ title: String, info: String? = nil, compact: Bool, surface: Binding<Surface>) -> some View {
        let name = "\(layout == .list ? "List" : "Icons") \(dark ? "Dark" : "Light") mode \(title.lowercased())"
        return GridRow {
            HStack(spacing: 3) {
                Text(title).font(.caption)
                if let info { InfoButton(text: info).font(.caption) }
            }
            Picker("\(name) material", selection: surface.style) {
                ForEach(SurfaceStyle.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            .fixedSize(horizontal: !compact, vertical: true)
            .frame(minWidth: compact ? 44 : nil, maxWidth: compact ? .infinity : nil)
            TintWell(title: "\(name) tint", tint: surface.tint)
        }
    }
}

/// Keeps `PreviewResources` on the display the Settings window is on.
struct PreviewScreenTracker: NSViewRepresentable {
    func makeNSView(context: Context) -> TrackerView { TrackerView() }
    func updateNSView(_ view: TrackerView, context: Context) {}

    final class TrackerView: NSView {
        private var observers: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard let window else { return }
            PreviewResources.shared.show(on: window.screen)
            let update: @Sendable (Notification) -> Void = { [weak window] _ in
                MainActor.assumeIsolated { PreviewResources.shared.show(on: window?.screen) }
            }
            let center = NotificationCenter.default
            observers = [
                center.addObserver(forName: NSWindow.didChangeScreenNotification, object: window,
                                   queue: .main, using: update),
                center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil,
                                   queue: .main, using: update),
            ]
        }
    }
}
