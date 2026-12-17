import AppKit

/// Where a Dock-style badge goes and how big it is, for an icon of a given
/// size. Pure, so the switcher and the Appearance previews agree.
///
/// Like the Dock's: a red capsule over the top-right corner of the icon's
/// visible shape (app icons carry a transparent margin, see
/// `IconGridLayout.iconShapeFraction`), overhanging it a little. Its height
/// follows the icon; its width follows the text, from a circle up to the
/// shape's width. An empty label is a dot.
enum BadgeGeometry {
    /// Badge height as a share of the icon image's side.
    static let heightFraction: CGFloat = 0.36
    static let minHeight: CGFloat = 10
    /// Text size as a share of the badge's height.
    static let fontFraction: CGFloat = 0.62
    /// Room either side of the text, as a share of the height.
    static let textPaddingFraction: CGFloat = 0.3
    /// How far the badge reaches past the shape's top and right edges, as a
    /// share of its height.
    static let overhangFraction: CGFloat = 0.2
    /// A dot's side, as a share of a badge's height.
    static let dotFraction: CGFloat = 0.6

    static func height(iconSize: CGFloat) -> CGFloat {
        max(minHeight, (iconSize * heightFraction).rounded())
    }

    static func fontSize(height: CGFloat) -> CGFloat { (height * fontFraction).rounded() }

    /// The icon's visible shape inside its image's frame.
    static func shape(ofIcon frame: CGRect) -> CGRect {
        let inset = frame.width * (1 - IconGridLayout.iconShapeFraction) / 2
        return frame.insetBy(dx: inset, dy: inset)
    }

    /// The badge's size for a label whose text is `textWidth` wide (ignored
    /// for an empty label: a dot).
    static func size(iconSize: CGFloat, label: String, textWidth: CGFloat) -> CGSize {
        let h = height(iconSize: iconSize)
        if label.isEmpty { return CGSize(width: (h * dotFraction).rounded(), height: (h * dotFraction).rounded()) }
        let maxWidth = max(h, (iconSize * IconGridLayout.iconShapeFraction).rounded())
        let width = min(maxWidth, max(h, (textWidth + 2 * h * textPaddingFraction).rounded(.up)))
        return CGSize(width: width, height: h)
    }

    /// The badge's frame for an icon image at `iconFrame`. `flipped`: y grows
    /// downwards in the coordinates given.
    static func frame(iconFrame: CGRect, size: CGSize, flipped: Bool) -> CGRect {
        let shape = shape(ofIcon: iconFrame)
        let overhang = size.height * overhangFraction
        let x = shape.maxX + overhang - size.width
        let y = flipped ? shape.minY - overhang : shape.maxY + overhang - size.height
        return CGRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height)
    }
}

/// A Dock-style badge: white text on a red capsule, or a red dot for an empty
/// label. Sized by `BadgeGeometry`; its owner places it.
final class BadgeView: NSView {
    private(set) var label = ""

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(false)   // the row or cell reads it out instead
    }

    required init?(coder: NSCoder) { preconditionFailure("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Sets the label and the icon size it sits on; returns the size to give it.
    @discardableResult
    func configure(label: String, iconSize: CGFloat) -> CGSize {
        self.label = label
        needsDisplay = true
        let height = BadgeGeometry.height(iconSize: iconSize)
        return BadgeGeometry.size(iconSize: iconSize, label: label, textWidth: textSize(height: height).width)
    }

    /// Text below this height isn't drawn (the previews' tiny badges).
    static let minTextHeight: CGFloat = 8

    private func font(height: CGFloat) -> NSFont {
        .systemFont(ofSize: BadgeGeometry.fontSize(height: height), weight: .semibold)
    }

    private func textSize(height: CGFloat) -> CGSize {
        label.isEmpty ? .zero : (label as NSString).size(withAttributes: [.font: font(height: height)])
    }

    override func draw(_ dirtyRect: NSRect) {
        let radius = bounds.height / 2
        NSColor.systemRed.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
        // Text sized to the badge as drawn, so a scaled-down one keeps its look.
        guard !label.isEmpty, bounds.height >= Self.minTextHeight else { return }
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [.font: font(height: bounds.height),
                                                         .foregroundColor: NSColor.white, .paragraphStyle: style]
        let text = textSize(height: bounds.height)
        let inset = bounds.height * BadgeGeometry.textPaddingFraction / 2
        let rect = NSRect(x: inset, y: ((bounds.height - text.height) / 2).rounded(),
                          width: bounds.width - 2 * inset, height: text.height)
        (label as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                 attributes: attributes)
    }
}
