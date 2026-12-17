import AppKit

/// The light blur under Frosted glass, from private Core Animation:
/// `CABackdropLayer` samples what is drawn behind it (in the window, and
/// behind the window), and `CAFilter`s blur and adjust that. The public
/// blur (`NSVisualEffectView`) is built on the same layer but its blur can't
/// be turned down, and glass blurs either heavily (Glass) or hardly at all
/// (Clear glass); the system ⌘Tab panel sits in between. Values were tuned
/// against it in `prototypes/GlassLab`.
///
/// If the classes are ever unavailable, `makeLayer` returns nil and Frosted
/// glass draws as plain Clear glass.
@MainActor
enum BackdropBlur {
    /// Blur radius in points of an unscaled surface.
    static let radius: Double = 5.4
    static let saturation: Double = 1.4
    static let brightness: Double = -0.1

    /// A backdrop layer blurring by `radius` × `scale` (the Appearance
    /// previews draw the panel scaled down, and blur it as much relatively).
    static func makeLayer(scale: CGFloat = 1) -> CALayer? {
        guard let type = NSClassFromString("CABackdropLayer") as? CALayer.Type else { return nil }
        let layer = type.init()
        layer.setValue(true, forKey: "windowServerAware")
        // Sample at half resolution, as the system's blurs do.
        layer.setValue(0.5, forKey: "scale")
        // Its own group: layers sharing a name share one capture.
        layer.setValue("wicher.\(UUID().uuidString)", forKey: "groupName")
        layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        layer.needsDisplayOnBoundsChange = false
        setScale(scale, of: layer)
        return layer
    }

    static func setScale(_ scale: CGFloat, of layer: CALayer) {
        layer.filters = filters(radius: radius * Double(scale))
    }

    private static func filters(radius: Double) -> [Any] {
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
        if let bright = filter("colorBrightness") {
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
