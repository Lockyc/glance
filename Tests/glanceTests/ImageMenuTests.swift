import AppKit
@testable import glance
import GlanceCore
import XCTest

/// The image commands — Browse Folder, Show in Finder, Edit in Excerpt — in the File menu and the right-click menu.
final class ImageMenuTests: XCTestCase {
    override func setUp() { _ = NSApplication.shared }

    private func folder(_ names: [String]) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("glance-menu-\(UUID().uuidString)").resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for name in names { writeTestPNG(to: dir.appendingPathComponent(name)) }
        return dir
    }

    private var thumbnails: ThumbnailService {
        ThumbnailService(cacheDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("glance-thumbs-\(UUID().uuidString)"))
    }

    private func controller(_ names: [String]) throws -> BrowserWindowController {
        let dir = try folder(names)
        let model = try FolderModel.load(folder: dir, current: dir.appendingPathComponent(names[1]))
        return BrowserWindowController(model: model, thumbnails: thumbnails, startInGrid: false)
    }

    /// `before/table.png` and `after/table.png`, compared side by side, as `glance --variant` opens them.
    private func comparison() throws -> (BrowserWindowController, URL, URL) {
        let before = try folder(["table.png"]).appendingPathComponent("table.png")
        let after = try folder(["table.png"]).appendingPathComponent("table.png")
        let comparison = Comparison(variants: [Variant(label: "before", files: [before]), Variant(label: "after", files: [after])])
        let model = FolderModel(folder: before.deletingLastPathComponent(), files: comparison.files.map(FolderModel.canonical),
                                current: nil, scope: .fixed)
        let controller = BrowserWindowController(model: model, thumbnails: thumbnails, startInGrid: true, comparison: comparison)
        controller.window?.layoutIfNeeded()
        return (controller, before, after)
    }

    private func item(_ action: Selector, in menu: NSMenu) -> NSMenuItem { menu.items.first { $0.action == action }! }

    private var fileMenu: NSMenu { MainMenu.make(updater: nil).items.compactMap(\.submenu).first { $0.title == "File" }! }

    private func rightClick(_ view: NSView, at point: NSPoint) -> NSEvent {
        NSEvent.mouseEvent(with: .rightMouseDown, location: view.convert(point, to: nil), modifierFlags: [], timestamp: 0,
                           windowNumber: view.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    func testTheFileMenuAndTheRightClickMenuCarryTheSameCommands() {
        let actions = [#selector(BrowserWindowController.browseFolder(_:)), #selector(BrowserWindowController.showInFinder(_:)),
                       #selector(BrowserWindowController.editInExcerpt(_:))]
        let copies = [#selector(BrowserWindowController.copy(_:)), #selector(BrowserWindowController.copyAll(_:))]
        XCTAssertEqual(MainMenu.contextMenu().items.compactMap(\.action), actions + copies)
        let file = fileMenu
        XCTAssertEqual(item(actions[0], in: file).keyEquivalent, String(UnicodeScalar(NSUpArrowFunctionKey)!))
        XCTAssertEqual(item(actions[1], in: file).keyEquivalent, "r")
        XCTAssertEqual(item(actions[2], in: file).keyEquivalent, "e")
        let click = NSEvent.mouseEvent(with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                       context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        XCTAssertEqual(ViewerView().menu(for: click)?.items.compactMap(\.action), actions + copies)
    }

    func testShowInFinderRevealsTheImageInView() throws {
        let controller = try controller(["a.png", "b.png", "c.png"])
        var revealed: [URL] = []
        controller.finder = { revealed = $0 }
        XCTAssertTrue(controller.validateMenuItem(item(#selector(BrowserWindowController.showInFinder(_:)), in: fileMenu)))
        controller.showInFinder(nil)
        XCTAssertEqual(revealed.map(\.lastPathComponent), ["b.png"])
    }

    func testShowInFinderRevealsTheGridSelection() throws {
        let controller = try controller(["a.png", "b.png", "c.png"])
        var revealed: [URL] = []
        controller.finder = { revealed = $0 }
        controller.showGrid()
        let grid = try XCTUnwrap(controller.window?.firstResponder as? GridCollectionView)
        grid.selectionIndexPaths = [IndexPath(item: 2, section: 0), IndexPath(item: 0, section: 0)]
        controller.showInFinder(nil)
        XCTAssertEqual(revealed.map(\.lastPathComponent), ["a.png", "c.png"])
    }

    func testAnEmptyGridSelectionDisablesShowInFinderWithItsReason() throws {
        let controller = try controller(["a.png", "b.png"])
        controller.finder = { _ in XCTFail("refused") }
        controller.showGrid()
        let grid = try XCTUnwrap(controller.window?.firstResponder as? GridCollectionView)
        grid.selectionIndexPaths = []
        let item = item(#selector(BrowserWindowController.showInFinder(_:)), in: fileMenu)
        XCTAssertFalse(controller.validateMenuItem(item))
        XCTAssertEqual(item.toolTip, "No image selected")
        controller.showInFinder(nil)
    }

    func testRightClickingATileOutsideTheSelectionSelectsJustIt() throws {
        let controller = try controller(["a.png", "b.png", "c.png"])
        controller.showGrid()
        controller.window?.layoutIfNeeded()
        let grid = try XCTUnwrap(controller.window?.firstResponder as? GridCollectionView)
        grid.selectionIndexPaths = [IndexPath(item: 0, section: 0), IndexPath(item: 1, section: 0)]
        let third = try XCTUnwrap(grid.layoutAttributesForItem(at: IndexPath(item: 2, section: 0))).frame
        XCTAssertNotNil(grid.menu(for: rightClick(grid, at: NSPoint(x: third.midX, y: third.midY))))
        XCTAssertEqual(grid.selectionIndexPaths, [IndexPath(item: 2, section: 0)])

        grid.selectionIndexPaths = [IndexPath(item: 0, section: 0), IndexPath(item: 2, section: 0)]
        _ = grid.menu(for: rightClick(grid, at: NSPoint(x: third.midX, y: third.midY)))
        XCTAssertEqual(grid.selectionIndexPaths, [IndexPath(item: 0, section: 0), IndexPath(item: 2, section: 0)])
    }

    func testAComparisonBrowsesTheRightClickedImagesFolder() throws {
        let (controller, before, after) = try comparison()
        var browsed: [URL] = []
        controller.browse = { browsed.append($0) }
        let grid = try XCTUnwrap(controller.window?.firstResponder as? ComparisonGridView)
        let cell = grid.cellViews[1].frame
        let menu = try XCTUnwrap(grid.menu(for: rightClick(grid, at: NSPoint(x: cell.midX, y: cell.midY))))

        let browse = item(#selector(BrowserWindowController.browseFolder(_:)), in: menu)
        XCTAssertTrue(controller.validateMenuItem(browse))
        XCTAssertEqual(browse.title, "Browse “\(after.deletingLastPathComponent().lastPathComponent)”")
        controller.browseFolder(nil)
        XCTAssertEqual(browsed, [after])
        _ = before
    }

    func testAnOrdinaryWindowAlreadyBrowsesItsFolder() throws {
        let controller = try controller(["a.png", "b.png"])
        controller.browse = { _ in XCTFail("refused") }
        let item = item(#selector(BrowserWindowController.browseFolder(_:)), in: fileMenu)
        XCTAssertFalse(controller.validateMenuItem(item))
        XCTAssertEqual(item.toolTip, "Already browsing “\(controller.model.folder.lastPathComponent)”")
        controller.browseFolder(nil)
    }

    private var editMenu: NSMenu { MainMenu.make(updater: nil).items.compactMap(\.submenu).first { $0.title == "Edit" }! }

    private func testPasteboard() -> NSPasteboard { NSPasteboard(name: .init("glance-test-\(UUID().uuidString)")) }

    func testCopyPutsTheImageInViewOnThePasteboardAsFileAndPicture() throws {
        let controller = try controller(["a.png", "b.png", "c.png"])
        let pasteboard = testPasteboard()
        controller.pasteboard = pasteboard
        let copy = item(#selector(BrowserWindowController.copy(_:)), in: editMenu)
        XCTAssertEqual(copy.keyEquivalent, "c")
        XCTAssertTrue(controller.validateMenuItem(copy))
        controller.copy(nil)
        let items = try XCTUnwrap(pasteboard.pasteboardItems)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].string(forType: .fileURL).flatMap(URL.init(string:))?.lastPathComponent, "b.png")
        XCTAssertEqual(items[0].data(forType: .png), try Data(contentsOf: try XCTUnwrap(controller.model.current)))
    }

    func testCopyingAnEvictedImageLeavesItsBytesInTheCloud() throws {
        let controller = try controller(["a.png", "b.png", "c.png"])
        let pasteboard = testPasteboard()
        controller.pasteboard = pasteboard
        controller.cloud = EvictedCloud()
        controller.copy(nil)
        let items = try XCTUnwrap(pasteboard.pasteboardItems)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].string(forType: .fileURL).flatMap(URL.init(string:))?.lastPathComponent, "b.png")
        XCTAssertNil(items[0].data(forType: .png))
    }

    func testCopyPutsTheGridSelectionOnThePasteboardAsFiles() throws {
        let controller = try controller(["a.png", "b.png", "c.png"])
        let pasteboard = testPasteboard()
        controller.pasteboard = pasteboard
        controller.showGrid()
        let grid = try XCTUnwrap(controller.window?.firstResponder as? GridCollectionView)
        grid.selectionIndexPaths = [IndexPath(item: 2, section: 0), IndexPath(item: 0, section: 0)]
        controller.copy(nil)
        let items = try XCTUnwrap(pasteboard.pasteboardItems)
        XCTAssertEqual(items.compactMap { $0.string(forType: .fileURL).flatMap(URL.init(string:))?.lastPathComponent }, ["a.png", "c.png"])
        XCTAssertNil(items[0].data(forType: .png))
    }

    func testCopyAllPutsEveryFileInAComparisonOnThePasteboardOnce() throws {
        let (controller, before, after) = try comparison()
        let pasteboard = testPasteboard()
        controller.pasteboard = pasteboard
        let copyAll = item(#selector(BrowserWindowController.copyAll(_:)), in: editMenu)
        XCTAssertEqual(copyAll.keyEquivalent, "C")
        XCTAssertTrue(controller.validateMenuItem(copyAll))
        controller.copyAll(nil)
        let items = try XCTUnwrap(pasteboard.pasteboardItems)
        XCTAssertEqual(items.compactMap { $0.string(forType: .fileURL).flatMap(URL.init(string:)) }, [before, after])
        XCTAssertNil(items[0].data(forType: .png))
    }

    func testCopyAllInAFolderWindowCopiesEveryImageInIt() throws {
        let controller = try controller(["a.png", "b.png", "c.png"])
        let pasteboard = testPasteboard()
        controller.pasteboard = pasteboard
        controller.copyAll(nil)
        let items = try XCTUnwrap(pasteboard.pasteboardItems)
        XCTAssertEqual(items.compactMap { $0.string(forType: .fileURL).flatMap(URL.init(string:))?.lastPathComponent },
                       ["a.png", "b.png", "c.png"])
    }

    func testDraggingAComparisonsTitleIconCarriesEveryFile() throws {
        let (controller, before, after) = try comparison()
        let items = try XCTUnwrap(controller.titleIconDragItems(at: .zero))
        XCTAssertEqual(items.compactMap { ($0.item as? NSPasteboardItem)?.string(forType: .fileURL).flatMap(URL.init(string:)) },
                       [before, after])
    }

    func testDraggingAFolderWindowsTitleIconKeepsTheStandardDrag() throws {
        XCTAssertNil(try controller(["a.png", "b.png"]).titleIconDragItems(at: .zero))
    }

    func testAnEmptyGridSelectionDisablesCopyWithItsReason() throws {
        let controller = try controller(["a.png", "b.png"])
        controller.showGrid()
        (controller.window?.firstResponder as? GridCollectionView)?.selectionIndexPaths = []
        let copy = item(#selector(BrowserWindowController.copy(_:)), in: editMenu)
        XCTAssertFalse(controller.validateMenuItem(copy))
        XCTAssertEqual(copy.toolTip, "No image selected")
    }
}

/// Every file evicted: reading one would download it.
private struct EvictedCloud: CloudThumbnailing {
    func isEvicted(_ url: URL) -> Bool { true }
    func thumbnail(_ url: URL, maxPixelSize: Int, completion: @escaping (CGImage?) -> Void) -> () -> Void {
        completion(nil)
        return {}
    }
}
