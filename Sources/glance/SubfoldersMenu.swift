import AppKit

/// View → Subfolders: the frontmost browser window's root's top-level folders, checked when
/// included, whatever window (Settings, say) is key. Stays in the menu when that window is not a
/// root, with one disabled line saying how to turn it on.
final class SubfoldersMenu: NSObject, NSMenuDelegate {
    static let shared = SubfoldersMenu()

    func menuNeedsUpdate(_ menu: NSMenu) {
        populate(menu, for: Self.frontBrowser(in: NSApp.orderedWindows))
    }

    /// The first browser window in `windows`, front to back.
    static func frontBrowser(in windows: [NSWindow]) -> BrowserWindowController? {
        windows.lazy.compactMap { $0.windowController as? BrowserWindowController }.first
    }

    /// Each item targets `controller`, so toggling and validating reach it rather than the key window's chain.
    func populate(_ menu: NSMenu, for controller: BrowserWindowController?) {
        menu.removeAllItems()
        guard let controller, controller.isRoot else {
            menu.addItem(disabled(controller?.isFixedScope == true
                ? "A set or comparison has no subfolders"
                : "Turn on Include Subfolders to choose folders"))
            return
        }
        let names = controller.subfolders()
        if names.isEmpty { menu.addItem(disabled("No subfolders")) }
        for name in names {
            let item = NSMenuItem(title: name, action: #selector(BrowserWindowController.toggleExcludedSubfolder(_:)), keyEquivalent: "")
            item.representedObject = name
            item.target = controller
            menu.addItem(item)
        }
    }

    private func disabled(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }
}
