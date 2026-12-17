import AppKit
import ApplicationServices

/// The Dock's notification badges ("3", "!", a dot…), by bundle id.
///
/// No public API reads another app's badge (`NSDockTile` sets one's own), but
/// the Dock's Accessibility tree carries it: each application item has an
/// `AXStatusLabel` next to its `AXURL`. One Dock process answers for every
/// app, so a read is ~20 round trips (~35 ms). The Dock posts no notification
/// when a badge changes, so `WindowEnumerator` reads it during its full scans
/// — never on the summon path. If a future macOS drops the attribute, there
/// are simply no badges.
enum DockBadges {
    /// One Dock item as read: its subrole, URL and badge, any of them missing.
    struct Item: Equatable {
        var subrole: String?
        var url: URL?
        var label: String?
    }

    static let statusLabelAttribute = "AXStatusLabel"
    static let applicationItemSubrole = "AXApplicationDockItem"

    /// Badges by bundle id: application items with a label, the URL turned
    /// into a bundle id by `bundleID` (an empty label is a badge too: a dot).
    static func badges(from items: [Item], bundleID: (URL) -> String?) -> [String: String] {
        var badges: [String: String] = [:]
        for item in items where item.subrole == applicationItemSubrole {
            guard let label = item.label, let url = item.url, let id = bundleID(url) else { continue }
            badges[id] = label
        }
        return badges
    }

    /// `windows` with each one's app badge set (every window of an app shows
    /// it), or cleared when its app has none.
    static func apply(_ badges: [String: String], to windows: [WindowInfo]) -> [WindowInfo] {
        windows.map { window in
            var window = window
            window.badge = window.bundleID.flatMap { badges[$0] }
            return window
        }
    }

    // MARK: - Reading (any thread; talks to the Dock)

    /// Reads the Dock's items. Empty if the Dock isn't running or doesn't
    /// answer within `timeout`.
    static func readItems(timeout: TimeInterval) -> [Item] {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
        else { return [] }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(app, Float(timeout))
        var items: [Item] = []
        for list in children(of: app) {
            for element in children(of: list) {
                var values: CFArray?
                let attributes = [kAXSubroleAttribute, kAXURLAttribute, statusLabelAttribute] as CFArray
                guard AXUIElementCopyMultipleAttributeValues(element, attributes, [], &values) == .success,
                      let values = values as? [Any], values.count == 3 else { continue }
                items.append(Item(subrole: values[0] as? String,
                                  url: values[1] as? URL,
                                  label: values[2] as? String))
            }
        }
        return items
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success
        else { return [] }
        return value as? [AXUIElement] ?? []
    }
}
