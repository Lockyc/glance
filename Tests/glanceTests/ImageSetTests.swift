import AppKit
@testable import glance
import GlanceCore
import XCTest

/// A window on an explicit file list: never scanned or relisted.
final class ImageSetTests: XCTestCase {
    private var dir: URL!
    private var delegate: AppDelegate!

    override func setUpWithError() throws {
        _ = NSApplication.shared
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("glance-set-\(UUID().uuidString)").resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for name in ["a.png", "b.png", "c.png"] { writeTestPNG(to: dir.appendingPathComponent(name)) }
        delegate = AppDelegate(roots: SubfolderRoots(defaults: UserDefaults(suiteName: "glance-tests-\(UUID().uuidString)")!))
        delegate.ordersWindowsFront = false
    }

    override func tearDown() { delegate.controllers.forEach { $0.close() } }

    private func url(_ name: String) -> URL { dir.appendingPathComponent(name) }

    private func spin(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: seconds))
    }

    func testSetWindowShowsOnlyTheListedFilesAndNeverRescans() throws {
        let files = [url("c.png"), url("a.png")]
        let model = FolderModel(folder: dir, files: files, current: nil, scope: .fixed)
        let cache = FileManager.default.temporaryDirectory.appendingPathComponent("glance-thumbs-\(UUID().uuidString)")
        let controller = BrowserWindowController(model: model, thumbnails: ThumbnailService(cacheDirectory: cache), startInGrid: false)
        defer { controller.close() }

        spin(0.5)
        XCTAssertEqual(model.files, files)
        writeTestPNG(to: url("d.png"))
        spin(1)
        XCTAssertEqual(model.files, files)

        let right = String(UnicodeScalar(NSRightArrowFunctionKey)!)
        controller.window?.firstResponder?.keyDown(with: NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
            characters: right, charactersIgnoringModifiers: right, isARepeat: false, keyCode: 124)!)
        XCTAssertEqual(model.current, url("a.png"))

        XCTAssertFalse(controller.isRoot)
        let item = NSMenuItem(title: "", action: #selector(BrowserWindowController.toggleSubfolders(_:)), keyEquivalent: "")
        XCTAssertFalse(controller.validateMenuItem(item))
        XCTAssertEqual(item.toolTip, "A set or comparison shows only its own files")

        // The Subfolders menu says why, never advice a set can't follow.
        let menu = NSMenu()
        SubfoldersMenu().populate(menu, for: controller)
        XCTAssertEqual(menu.items.map(\.title), ["A set or comparison has no subfolders"])
    }

    func testASetEnlargesASmallImageToFit() throws {
        writeTestPNG(to: url("small.png"), width: 100, height: 100)
        let model = FolderModel(folder: dir, files: [url("small.png")], current: nil, scope: .fixed)
        let cache = FileManager.default.temporaryDirectory.appendingPathComponent("glance-thumbs-\(UUID().uuidString)")
        let controller = BrowserWindowController(model: model, thumbnails: ThumbnailService(cacheDirectory: cache), startInGrid: false)
        defer { controller.close() }
        let viewer = try XCTUnwrap(controller.window?.contentView?.subviews.compactMap { $0 as? ViewerView }.first)
        let deadline = Date().addingTimeInterval(3)
        while viewer.viewport == nil, Date() < deadline { spin(0.02) }
        let viewport = try XCTUnwrap(viewer.viewport)
        XCTAssertTrue(viewport.isFit)
        XCTAssertGreaterThan(viewport.scale, 1)
    }

    func testMenuItemDisabledOutsideComparisons() {
        let model = FolderModel(folder: dir, files: [url("a.png")], current: nil, scope: .fixed)
        let cache = FileManager.default.temporaryDirectory.appendingPathComponent("glance-thumbs-\(UUID().uuidString)")
        let controller = BrowserWindowController(model: model, thumbnails: ThumbnailService(cacheDirectory: cache), startInGrid: false)
        defer { controller.close() }
        XCTAssertNil(controller.context)
        let item = NSMenuItem(title: "", action: #selector(BrowserWindowController.toggleComparisonContext(_:)), keyEquivalent: "")
        XCTAssertFalse(controller.validateMenuItem(item))
        XCTAssertEqual(item.toolTip, "Only a comparison has context")
    }

    func testAnEmptySetReadsAsEmptyNotLoading() {
        let model = FolderModel(folder: dir, files: [], current: nil, scope: .fixed)
        let cache = FileManager.default.temporaryDirectory.appendingPathComponent("glance-thumbs-\(UUID().uuidString)")
        let controller = BrowserWindowController(model: model, thumbnails: ThumbnailService(cacheDirectory: cache), startInGrid: false)
        defer { controller.close() }

        func labels(in view: NSView) -> [String] {
            view.subviews.flatMap { sub in (sub as? NSTextField).map { [$0.stringValue] } ?? labels(in: sub) }
        }
        XCTAssertTrue(labels(in: controller.window!.contentView!).contains { $0.hasPrefix("No images") })
    }

    func testOpenSetAlwaysMakesANewWindowAndFolderOpensSkipIt() {
        delegate.openSet([url("a.png")])
        delegate.openSet([url("a.png")])
        XCTAssertEqual(delegate.controllers.count, 2)
        delegate.openURL(dir)
        XCTAssertEqual(delegate.controllers.count, 3)
    }

    private func open(_ request: LaunchRequest) { delegate.application(NSApplication.shared, open: [request.url]) }

    func testSetURLOpensANewFixedWindowOnExactlyThoseFiles() {
        let files = [url("c.png"), url("a.png")]
        open(.set(files))
        XCTAssertEqual(delegate.controllers.count, 1)
        XCTAssertEqual(delegate.controllers[0].model.scope, .fixed)
        XCTAssertEqual(delegate.controllers[0].model.files, files)
        open(.set(files))
        XCTAssertEqual(delegate.controllers.count, 2)
    }

    func testComparisonURLOpensANewWindowInTheComparisonGrid() {
        let request = LaunchRequest.comparison([Variant(label: "a", files: [url("a.png")]),
                                                Variant(label: "b", files: [url("b.png")])])
        open(request)
        open(request)
        XCTAssertEqual(delegate.controllers.count, 2)
        XCTAssertTrue(delegate.controllers.allSatisfy { $0.showingGrid && $0.model.scope == .fixed })
        XCTAssertEqual(delegate.controllers[0].model.files, [url("a.png"), url("b.png")])
    }

    func testFolderURLOpensAFolderWindowAndASecondOpenReusesIt() {
        open(.folder(dir))
        XCTAssertEqual(delegate.controllers.count, 1)
        XCTAssertNotEqual(delegate.controllers[0].model.scope, .fixed)
        open(.folder(dir))
        XCTAssertEqual(delegate.controllers.count, 1)
    }

    func testMalformedURLOpensNothingAndSaysSo() {
        var alerts: [String] = []
        delegate.presentAlert = { alerts.append($0.messageText) }
        delegate.application(NSApplication.shared, open: [URL(string: "glance://open?r=garbage")!,
                                                          URL(string: "glance://open?id=0000000000000000")!])
        XCTAssertTrue(delegate.controllers.isEmpty)
        XCTAssertEqual(alerts, ["This glance link can't be read", "This glance link can't be read"])
    }
}
