import AppKit
import GlanceCore

/// One comparison cell: the image aspect-fitted in the whole cell, TV static until its first
/// thumbnail arrives, or a muted fill when the variant has no file for this shot, so every cell
/// keeps the same size.
final class ComparisonCellView: NSView {
    private let slot = ThumbnailSlot()
    private var requestedPixels = 0
    var isLoading: Bool { slot.isLoading }
    var url: URL? { slot.url }
    var image: CGImage? { slot.image }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(slot.layer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// The image area, in this view's coordinates.
    var imageRect: CGRect { bounds }

    override func layout() {
        super.layout()
        slot.layout(imageRect)
    }

    var isSelected = false {
        didSet { slot.isSelected = isSelected }
    }

    /// Re-requests only for a different file or a larger size, so a resize never re-decodes downward.
    func configure(url: URL?, pixelSize: Int, service: ThumbnailService) {
        guard url != slot.url || pixelSize > requestedPixels else { return }
        slot.point(at: url)
        requestedPixels = pixelSize
        toolTip = url?.lastPathComponent
        slot.layer.backgroundColor = NSColor(white: 1, alpha: url == nil ? 0.03 : 0.06).cgColor
        slot.load(pixelSize: pixelSize, service: service)
    }

    /// Asks again for the cell's file (`ThumbnailSlot.load`).
    func refresh(service: ThumbnailService) {
        guard requestedPixels > 0 else { return }
        slot.load(pixelSize: requestedPixels, service: service)
    }
}
