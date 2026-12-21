import AppKit

/// An icon for an app that is a bare executable, not a bundle — e.g.
/// Homebrew's `mpv`. Such an app has no bundle id and
/// `NSRunningApplication.icon` gives the generic "exec" icon; the Dock and
/// ⌘Tab show the icon the app set at runtime (`applicationIconImage`), which
/// nothing outside the Dock can read. Unix apps usually ship their icon in the
/// freedesktop layout next to the binary
/// (`<prefix>/share/icons/hicolor/<size>/apps/<name>.png`), so that is used
/// instead: the right logo, though not always the exact image the Dock shows.
///
/// Plain file-system lookups, no IPC; called on an icon-cache miss only.
enum ExecutableIcon {
    /// Sizes tried after the scalable SVG, largest first.
    static let pngSizes = [1024, 512, 256, 192, 128, 96, 64, 48]

    /// Where an icon for `executable` could be, best first. Symlinks are
    /// resolved (`/opt/homebrew/bin/mpv` → `…/Cellar/mpv/<v>/bin/mpv`), and
    /// the prefix is the directory above the binary's.
    static func candidates(executable: URL) -> [URL] {
        let real = executable.resolvingSymlinksInPath()
        let name = real.lastPathComponent
        guard !name.isEmpty else { return [] }
        var prefixes = [real.deletingLastPathComponent().deletingLastPathComponent()]
        let linked = executable.deletingLastPathComponent().deletingLastPathComponent()
        if linked.standardizedFileURL != prefixes[0].standardizedFileURL { prefixes.append(linked) }

        var urls: [URL] = []
        for prefix in prefixes {
            let hicolor = prefix.appending(path: "share/icons/hicolor")
            urls.append(hicolor.appending(path: "scalable/apps/\(name).svg"))
            for size in pngSizes {
                urls.append(hicolor.appending(path: "\(size)x\(size)/apps/\(name).png"))
            }
            urls.append(prefix.appending(path: "share/pixmaps/\(name).svg"))
            urls.append(prefix.appending(path: "share/pixmaps/\(name).png"))
        }
        return urls
    }

    /// The first loadable candidate, inset to the macOS icon grid (the shape
    /// is 824/1024 of the canvas) so it sits at the size of other apps' icons.
    static func icon(executable: URL) -> NSImage? {
        let fm = FileManager.default
        for url in candidates(executable: executable) where fm.fileExists(atPath: url.path) {
            guard let image = NSImage(contentsOf: url), image.isValid else { continue }
            return inset(image)
        }
        return nil
    }

    /// For a running app: the freedesktop icon if it is a bare executable
    /// (no bundle id) that ships one, else `app.icon`.
    static func icon(for app: NSRunningApplication) -> NSImage? {
        if app.bundleIdentifier == nil, let exe = app.executableURL,
           let icon = icon(executable: exe) {
            return icon
        }
        return app.icon
    }

    private static func inset(_ image: NSImage) -> NSImage {
        let side: CGFloat = 1024
        let shape: CGFloat = 824
        return NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            let origin = (side - shape) / 2
            image.draw(in: NSRect(x: origin, y: origin, width: shape, height: shape),
                       from: .zero, operation: .sourceOver, fraction: 1)
            return true
        }
    }
}
