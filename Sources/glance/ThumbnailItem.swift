import AppKit
import GlanceCore

/// A square image area with the filename under it. The filename shows from the start, so a
/// tile looks the same shape while loading (TV static), loaded, or failed.
final class ThumbnailItem: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("ThumbnailItem")
    static let captionHeight: CGFloat = 20

    private let slot = ThumbnailSlot()
    private let caption = NSTextField(labelWithString: "")
    var isLoading: Bool { slot.isLoading }
    var image: CGImage? { slot.image }

    override func loadView() {
        let root = NSView()
        root.wantsLayer = true
        root.layer?.addSublayer(slot.layer)
        caption.font = .systemFont(ofSize: 11)
        caption.textColor = .secondaryLabelColor
        caption.alignment = .center
        caption.lineBreakMode = .byTruncatingMiddle
        root.addSubview(caption)
        view = root
    }

    /// The square image area, in the item view's coordinates (origin bottom-left).
    var imageRect: CGRect {
        let side = view.bounds.width
        return CGRect(x: 0, y: view.bounds.height - side, width: side, height: side)
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        slot.layout(imageRect)
        caption.frame = NSRect(x: 0, y: 0, width: view.bounds.width, height: Self.captionHeight - 4)
    }

    override var isSelected: Bool {
        didSet { slot.isSelected = isSelected }
    }

    func configure(url: URL, pixelSize: Int, service: ThumbnailService) {
        caption.stringValue = url.lastPathComponent
        view.toolTip = url.lastPathComponent
        slot.point(at: url)
        slot.load(pixelSize: pixelSize, service: service)
    }

    /// Asks again for the tile's file (`ThumbnailSlot.load`).
    func refresh(pixelSize: Int, service: ThumbnailService) {
        slot.load(pixelSize: pixelSize, service: service)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        slot.clear()
    }
}
