import AppKit
import GlanceCore
import UniformTypeIdentifiers

/// What Copy and a drag out of the viewer hand other apps: each file, as Finder's Copy does, and
/// for a lone image in a common format its bytes too, so it pastes as a picture where files don't.
/// An iCloud-evicted file goes as its file only: reading its bytes would download it on the main thread.
enum ImagePasteboard {
    private static let dataTypes: [UTType] = [.png, .jpeg, .tiff, .gif, .heic]

    static func item(for url: URL, withData: Bool, cloud: any CloudThumbnailing = QuickLookCloudThumbnails()) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        item.setString(url.absoluteString, forType: .fileURL)
        if withData, let type = UTType(filenameExtension: url.pathExtension), dataTypes.contains(where: type.conforms(to:)),
           !cloud.isEvicted(url), let data = try? Data(contentsOf: url) {
            item.setData(data, forType: NSPasteboard.PasteboardType(type.identifier))
        }
        return item
    }

    /// One item per file, with bytes only for a lone image.
    static func items(for urls: [URL], cloud: any CloudThumbnailing) -> [NSPasteboardItem] {
        urls.map { item(for: $0, withData: urls.count == 1, cloud: cloud) }
    }

    static func write(_ urls: [URL], to pasteboard: NSPasteboard, cloud: any CloudThumbnailing) {
        pasteboard.clearContents()
        pasteboard.writeObjects(items(for: urls, cloud: cloud))
    }
}
