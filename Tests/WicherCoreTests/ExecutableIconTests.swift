import XCTest
@testable import WicherCore

final class ExecutableIconTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appending(path: "ExecutableIconTests-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func touch(_ path: String) throws -> URL {
        let url = root.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: url.path, contents: Data())
        return url
    }

    func testCandidatesFollowSymlinkToKegPrefix() throws {
        let exe = try touch("Cellar/mpv/1.0/bin/mpv")
        try FileManager.default.createDirectory(at: root.appending(path: "bin"), withIntermediateDirectories: true)
        let link = root.appending(path: "bin/mpv")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: exe)

        let paths = ExecutableIcon.candidates(executable: link).map(\.path)
        let keg = root.appending(path: "Cellar/mpv/1.0").resolvingSymlinksInPath().path
        XCTAssertEqual(paths.first, keg + "/share/icons/hicolor/scalable/apps/mpv.svg")
        XCTAssertTrue(paths.contains(keg + "/share/icons/hicolor/128x128/apps/mpv.png"))
        XCTAssertLessThan(paths.firstIndex(of: keg + "/share/icons/hicolor/512x512/apps/mpv.png")!,
                          paths.firstIndex(of: keg + "/share/icons/hicolor/128x128/apps/mpv.png")!)
        // The symlink's own prefix is tried after the keg's.
        XCTAssertTrue(paths.contains(root.path + "/share/icons/hicolor/scalable/apps/mpv.svg"))
    }

    func testLoadsPNGAndInsetsToIconGrid() throws {
        let exe = try touch("prefix/bin/tool")
        let png = root.appending(path: "prefix/share/icons/hicolor/64x64/apps/tool.png")
        try FileManager.default.createDirectory(at: png.deletingLastPathComponent(), withIntermediateDirectories: true)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 64, pixelsHigh: 64, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        try rep.representation(using: .png, properties: [:])!.write(to: png)

        let icon = ExecutableIcon.icon(executable: exe)
        XCTAssertEqual(icon?.size, NSSize(width: 1024, height: 1024))
    }

    func testNoIconFiles() throws {
        XCTAssertNil(ExecutableIcon.icon(executable: try touch("p/bin/nothing")))
    }
}
