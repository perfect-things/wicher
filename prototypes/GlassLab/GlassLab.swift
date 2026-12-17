// GlassLab — a standalone playground for Liquid Glass and blur settings.
//
// One resizable, see-through panel over whatever is behind the window, built
// from three layers (bottom to top): a backdrop blur, a tint, and an
// NSGlassEffectView. The ⚙︎ button in the corner opens the controls.
//
// Not part of Wicher: no shared code, its own build (build.sh).
// Uses private API on purpose (CABackdropLayer / CAFilter for a tunable blur,
// NSGlassEffectView's hidden `_variant` & co.) — that is what is being tried.

import AppKit
import QuartzCore
import SwiftUI

// MARK: - Settings

@Observable @MainActor
final class LabModel {
    enum Glass: String, CaseIterable, Identifiable {
        case none = "None", regular = "Regular", clear = "Clear", variant = "Hidden variant"
        var id: Self { self }
    }

    enum Blur: String, CaseIterable, Identifiable {
        case none = "None"
        case backdrop = "Backdrop (tunable radius)"
        case material = "NSVisualEffectView"
        var id: Self { self }
    }

    enum Look: String, CaseIterable, Identifiable {
        case system = "System", light = "Light", dark = "Dark"
        var id: Self { self }
    }

    /// Called after any change; the panel redraws from the model.
    @ObservationIgnored var onChange: (() -> Void)?

    // Glass (top layer)
    // Defaults: the closest found to the native ⌘Tab plate (variant 15 has its
    // rim but no blur; the backdrop adds a light one).
    var glass = Glass.variant { didSet { onChange?() } }
    var variant = 15 { didSet { onChange?() } }
    var subdued = 0 { didSet { onChange?() } }
    var scrim = 0 { didSet { onChange?() } }
    var adaptive = 0 { didSet { onChange?() } }
    var lensing = 0 { didSet { onChange?() } }
    var glassTint = Color.black.opacity(0) { didSet { onChange?() } }

    // Blur (bottom layer)
    var blur = Blur.backdrop { didSet { onChange?() } }
    var blurRadius = 5.0 { didSet { onChange?() } }
    var saturation = 1.4 { didSet { onChange?() } }
    var brightness = 0.0 { didSet { onChange?() } }
    var material = NSVisualEffectView.Material.hudWindow { didSet { onChange?() } }

    // Tint (middle layer)
    var tint = Color.black.opacity(0.12) { didSet { onChange?() } }

    // Shape & scene
    var cornerRadius = 28.0 { didSet { onChange?() } }
    var showIcons = true { didSet { onChange?() } }
    var look = Look.system { didSet { onChange?() } }

    static let materials: [(String, NSVisualEffectView.Material)] = [
        ("HUD window", .hudWindow), ("Popover", .popover), ("Menu", .menu), ("Sidebar", .sidebar),
        ("Header view", .headerView), ("Sheet", .sheet), ("Window background", .windowBackground),
        ("Under window", .underWindowBackground), ("Full-screen UI", .fullScreenUI), ("Tool tip", .toolTip),
        ("Content background", .contentBackground), ("Selection", .selection), ("Titlebar", .titlebar),
    ]

    /// Everything, for pasting into a note or back into Wicher.
    var summary: String {
        func rgba(_ c: Color) -> String {
            let n = NSColor(c).usingColorSpace(.sRGB) ?? .black
            return String(format: "#%02X%02X%02X @ %.0f%%", Int(n.redComponent * 255), Int(n.greenComponent * 255),
                          Int(n.blueComponent * 255), n.alphaComponent * 100)
        }
        var lines = ["GlassLab settings",
                     "glass: \(glass.rawValue)" + (glass == .variant ? " \(variant)" : ""),
                     "  subdued \(subdued), scrim \(scrim), adaptive \(adaptive), lensing \(lensing), tint \(rgba(glassTint))",
                     "blur: \(blur.rawValue)"]
        switch blur {
        case .backdrop: lines.append(String(format: "  radius %.1f, saturation %.2f, brightness %.2f",
                                            blurRadius, saturation, brightness))
        case .material: lines.append("  material \(Self.materials.first { $0.1 == material }?.0 ?? "?")")
        case .none: break
        }
        lines.append("tint: \(rgba(tint))")
        lines.append(String(format: "corner radius %.0f, look %@", cornerRadius, look.rawValue))
        return lines.joined(separator: "\n")
    }
}

// MARK: - The panel

/// Backdrop blur, tint and glass, stacked and clipped to one continuous
/// rounded rect. Rebuilds only the layer whose kind changed.
final class PanelView: NSView {
    private let blurHost = NSView()
    private var backdrop: CALayer?
    private var effect: NSVisualEffectView?
    private let tintView = NSView()
    private var glass: NSGlassEffectView?
    private var glassKey = ""
    private let icons = NSStackView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        blurHost.wantsLayer = true
        tintView.wantsLayer = true
        for v in [blurHost, tintView] {
            v.layer?.cornerCurve = .continuous
            v.layer?.masksToBounds = true
            addSubview(v)
        }
        icons.orientation = .horizontal
        icons.spacing = 18
        for id in ["com.apple.finder", "com.apple.Safari", "com.apple.mail", "com.apple.iCal", "com.apple.Notes",
                   "com.apple.Music"] {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { continue }
            let view = NSImageView(image: NSWorkspace.shared.icon(forFile: url.path))
            view.imageScaling = .scaleProportionallyUpOrDown
            view.translatesAutoresizingMaskIntoConstraints = false
            view.widthAnchor.constraint(equalToConstant: 96).isActive = true
            view.heightAnchor.constraint(equalToConstant: 96).isActive = true
            icons.addArrangedSubview(view)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    func apply(_ m: LabModel) {
        let radius = CGFloat(m.cornerRadius)

        // Blur
        switch m.blur {
        case .none:
            backdrop?.removeFromSuperlayer(); backdrop = nil
            effect?.removeFromSuperview(); effect = nil
        case .backdrop:
            effect?.removeFromSuperview(); effect = nil
            if backdrop == nil, let layer = Private.makeBackdropLayer() {
                blurHost.layer?.addSublayer(layer)
                backdrop = layer
            }
            backdrop?.filters = Private.filters(radius: m.blurRadius, saturation: m.saturation,
                                                brightness: m.brightness)
        case .material:
            backdrop?.removeFromSuperlayer(); backdrop = nil
            if effect == nil {
                let view = NSVisualEffectView()
                view.blendingMode = .behindWindow
                view.state = .active
                addSubview(view, positioned: .below, relativeTo: tintView)
                effect = view
            }
            effect?.material = m.material
            effect?.maskImage = Self.roundedMask(radius: radius)
        }
        blurHost.layer?.cornerRadius = radius

        // Tint
        tintView.layer?.cornerRadius = radius
        tintView.layer?.backgroundColor = NSColor(m.tint).cgColor

        // Glass: a new view when its kind or hidden settings change (setting
        // `_variant` on a live view isn't always picked up).
        let key = "\(m.glass)-\(m.variant)-\(m.subdued)-\(m.scrim)-\(m.adaptive)-\(m.lensing)"
        if key != glassKey {
            glassKey = key
            glass?.contentView = nil
            glass?.removeFromSuperview()
            glass = nil
            icons.removeFromSuperview()
            if m.glass != .none {
                let view = NSGlassEffectView()
                switch m.glass {
                case .clear: view.style = .clear
                case .variant: view.setValue(m.variant, forKey: "_variant")
                default: view.style = .regular
                }
                for (key, value) in [("_subduedState", m.subdued), ("_scrimState", m.scrim),
                                     ("_adaptiveAppearance", m.adaptive), ("_contentLensing", m.lensing)] {
                    view.setValue(value, forKey: key)
                }
                let content = NSView()
                content.addSubview(icons)
                view.contentView = content
                addSubview(view)
                glass = view
            } else {
                addSubview(icons)
            }
        }
        glass?.cornerRadius = radius
        let glassTint = NSColor(m.glassTint)
        glass?.tintColor = glassTint.alphaComponent > 0 ? glassTint : nil
        icons.isHidden = !m.showIcons
        needsLayout = true
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        blurHost.frame = bounds
        backdrop?.frame = blurHost.bounds
        effect?.frame = bounds
        tintView.frame = bounds
        glass?.frame = bounds
        CATransaction.commit()
        let size = icons.fittingSize
        icons.frame = NSRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2,
                             width: size.width, height: size.height)
    }

    /// A stretchable continuous rounded rect: NSVisualEffectView has no
    /// corner radius of its own.
    private static func roundedMask(radius: CGFloat) -> NSImage {
        let cap = (radius * 1.53).rounded(.up)
        let edge = 2 * cap + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let shape = CALayer()
            shape.frame = rect
            shape.backgroundColor = NSColor.black.cgColor
            shape.cornerRadius = radius
            shape.cornerCurve = .continuous
            shape.render(in: context)
            return true
        }
        image.capInsets = NSEdgeInsets(top: cap, left: cap, bottom: cap, right: cap)
        image.resizingMode = .stretch
        return image
    }
}

/// The private Core Animation pieces behind a tunable blur: CABackdropLayer
/// samples what the window server draws behind the window (what
/// NSVisualEffectView uses inside), CAFilter blurs and adjusts it.
@MainActor
enum Private {
    static func makeBackdropLayer() -> CALayer? {
        guard let type = NSClassFromString("CABackdropLayer") as? CALayer.Type else { return nil }
        let layer = type.init()
        layer.setValue(true, forKey: "windowServerAware")
        layer.setValue(0.5, forKey: "scale")   // sample at half resolution, like the system's
        layer.setValue("GlassLab", forKey: "groupName")
        return layer
    }

    static func filters(radius: Double, saturation: Double, brightness: Double) -> [Any] {
        var out: [Any] = []
        if let blur = filter("gaussianBlur") {
            blur.setValue(radius, forKey: "inputRadius")
            blur.setValue(true, forKey: "inputNormalizeEdges")
            out.append(blur)
        }
        if let saturate = filter("colorSaturate") {
            saturate.setValue(saturation, forKey: "inputAmount")
            out.append(saturate)
        }
        if brightness != 0, let bright = filter("colorBrightness") {
            bright.setValue(brightness, forKey: "inputAmount")
            out.append(bright)
        }
        return out
    }

    private static func filter(_ type: String) -> NSObject? {
        guard let cls = NSClassFromString("CAFilter") as? NSObject.Type else { return nil }
        let selector = NSSelectorFromString("filterWithType:")
        guard cls.responds(to: selector) else { return nil }
        return cls.perform(selector, with: type)?.takeUnretainedValue() as? NSObject
    }
}

// MARK: - Controls

struct ControlsView: View {
    @Bindable var model: LabModel
    @State private var copied = false

    var body: some View {
        Form {
            Section("Glass (top)") {
                Picker("Glass", selection: $model.glass) {
                    ForEach(LabModel.Glass.allCases) { Text($0.rawValue).tag($0) }
                }
                if model.glass == .variant {
                    Stepper("Variant \(model.variant)", value: $model.variant, in: 0...40)
                }
                if model.glass != .none {
                    Stepper("Subdued \(model.subdued)", value: $model.subdued, in: 0...3)
                    Stepper("Scrim \(model.scrim)", value: $model.scrim, in: 0...3)
                    Stepper("Adaptive \(model.adaptive)", value: $model.adaptive, in: 0...3)
                    Stepper("Content lensing \(model.lensing)", value: $model.lensing, in: 0...3)
                    ColorPicker("Glass tint", selection: $model.glassTint, supportsOpacity: true)
                }
            }
            Section("Blur (bottom)") {
                Picker("Blur", selection: $model.blur) {
                    ForEach(LabModel.Blur.allCases) { Text($0.rawValue).tag($0) }
                }
                switch model.blur {
                case .backdrop:
                    slider("Radius", $model.blurRadius, 0...60, "%.1f")
                    slider("Saturation", $model.saturation, 0...3, "%.2f")
                    slider("Brightness", $model.brightness, -0.5...0.5, "%.2f")
                case .material:
                    Picker("Material", selection: $model.material) {
                        ForEach(LabModel.materials, id: \.1) { Text($0.0).tag($0.1) }
                    }
                case .none:
                    EmptyView()
                }
            }
            Section("Tint (middle)") {
                ColorPicker("Tint", selection: $model.tint, supportsOpacity: true)
            }
            Section("Panel") {
                slider("Corner radius", $model.cornerRadius, 0...80, "%.0f")
                Toggle("Sample icons", isOn: $model.showIcons)
                Picker("Appearance", selection: $model.look) {
                    ForEach(LabModel.Look.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                Button(copied ? "Copied ✓" : "Copy settings") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(model.summary, forType: .string)
                    copied = true
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 360)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>,
                        _ format: String) -> some View {
        LabeledContent(title) {
            HStack {
                Slider(value: value, in: range).frame(width: 150)
                Text(String(format: format, value.wrappedValue)).monospacedDigit().frame(width: 44, alignment: .trailing)
            }
        }
    }
}

// MARK: - Window and app

@MainActor
final class LabWindowController: NSObject {
    let model = LabModel()
    let window: NSWindow
    private let panel = PanelView()
    private let popover = NSPopover()
    private let button: NSButton

    /// Room around the panel: glass draws a soft edge past its bounds.
    static let margin: CGFloat = 24

    override init() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 300),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        button = NSButton(image: NSImage(systemSymbolName: "slider.horizontal.3",
                                         accessibilityDescription: "Glass settings")!,
                          target: nil, action: nil)
        super.init()
        window.title = "GlassLab"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.isMovableByWindowBackground = true
        window.minSize = NSSize(width: 240, height: 140)

        let root = NSView()
        root.addSubview(panel)
        panel.autoresizingMask = [.width, .height]
        button.bezelStyle = .glass
        button.target = self
        button.action = #selector(toggleControls)
        root.addSubview(button)
        window.contentView = root
        layout()
        NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: window,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.layout() }
        }

        popover.behavior = .semitransient
        popover.contentViewController = NSHostingController(rootView: ControlsView(model: model))
        model.onChange = { [weak self] in self?.apply() }
        apply()
        window.center()
    }

    private func layout() {
        guard let root = window.contentView else { return }
        let m = Self.margin
        panel.frame = root.bounds.insetBy(dx: m, dy: m)
        let size = button.fittingSize
        button.frame = NSRect(x: root.bounds.maxX - m - size.width - 12, y: root.bounds.maxY - m - size.height - 12,
                              width: size.width, height: size.height)
    }

    private func apply() {
        switch model.look {
        case .system: window.appearance = nil
        case .light: window.appearance = NSAppearance(named: .aqua)
        case .dark: window.appearance = NSAppearance(named: .darkAqua)
        }
        panel.apply(model)
    }

    @objc private func toggleControls() {
        if popover.isShown { popover.close() } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .maxY)
        }
    }
}

@main
@MainActor
final class GlassLabApp: NSObject, NSApplicationDelegate {
    private var controller: LabWindowController?

    static func main() {
        let app = NSApplication.shared
        let delegate = GlassLabApp()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = LabWindowController()
        controller.window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        self.controller = controller
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
